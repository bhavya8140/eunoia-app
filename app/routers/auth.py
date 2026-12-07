import os
import re
import secrets
import asyncio
from pathlib import Path

from dotenv import load_dotenv
from google.oauth2 import id_token
from google.auth.transport import requests as google_requests
from datetime import datetime, timezone, timedelta

from fastapi import APIRouter, Depends, HTTPException, status, Query
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from sqlalchemy import select, or_
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models import User, RefreshSession, AnalysisPreference
from app.schemas import (
    RegisterRequest,
    LoginRequest,
    GoogleAuthRequest,
    UserResponse,
    TokenResponse,
    RefreshRequest,
)
from app.security import (
    hash_password,
    verify_password,
    create_access_token,
    decode_access_token,
    create_refresh_token,
    decode_refresh_token,
    hash_refresh_token,
)

load_dotenv(Path(__file__).resolve().parents[2] / ".env")
GOOGLE_CLIENT_ID = os.getenv("GOOGLE_CLIENT_ID", "").strip()

router = APIRouter(prefix="/auth", tags=["Authentication"])
bearer_scheme = HTTPBearer(auto_error=False)


def _utc_datetime(value):
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc)


async def _issue_token_pair(user: User, db: AsyncSession):
    access_token = create_access_token(user.id)
    refresh_token = create_refresh_token(user.id)

    refresh_session = RefreshSession(
        user_id=user.id,
        token_hash=hash_refresh_token(refresh_token),
        expires_at=datetime.now(timezone.utc) + timedelta(days=30),
    )

    db.add(refresh_session)
    await db.commit()

    return TokenResponse(
        access_token=access_token,
        refresh_token=refresh_token,
    )


@router.post(
    "/register",
    response_model=UserResponse,
    status_code=status.HTTP_201_CREATED
)
async def register(
    data: RegisterRequest,
    db: AsyncSession = Depends(get_db)
):
    email = str(data.email).lower().strip()
    username = data.username.strip()

    existing = await db.execute(
        select(User).where(
            or_(
                User.email == email,
                User.username == username
            )
        )
    )

    if existing.scalar_one_or_none():
        raise HTTPException(
            status_code=409,
            detail="Email or username is already registered"
        )

    user = User(
        email=email,
        username=username,
        display_name=data.display_name.strip(),
        hashed_password=hash_password(data.password)
    )

    db.add(user)

    try:
        await db.flush()
        db.add(
            AnalysisPreference(
                user_id=user.id,
                analysis_enabled=False,
                retention_days=30,
            )
        )
        await db.commit()
        await db.refresh(user)
    except IntegrityError:
        await db.rollback()
        raise HTTPException(
            status_code=409,
            detail="Email or username is already registered"
        )

    return user


@router.post("/login", response_model=TokenResponse)
async def login(
    data: LoginRequest,
    db: AsyncSession = Depends(get_db)
):
    identifier = data.username_or_email.strip().lower()

    result = await db.execute(
        select(User).where(
            or_(
                User.email == identifier,
                User.username == identifier
            )
        )
    )
    user = result.scalar_one_or_none()

    if (
        user is None
        or not user.is_active
        or not verify_password(data.password, user.hashed_password)
    ):
        raise HTTPException(
            status_code=401,
            detail="Incorrect username/email or password",
            headers={"WWW-Authenticate": "Bearer"}
        )

    return await _issue_token_pair(user, db)




async def _generate_google_username(email: str, db: AsyncSession) -> str:
    base = re.sub(r"[^a-z0-9_]", "_", email.split("@")[0].lower()).strip("_")
    base = (base if len(base) >= 3 else "user_" + base)[:45] or "user"
    username = base
    suffix = 1
    while True:
        result = await db.execute(select(User).where(User.username == username))
        if result.scalar_one_or_none() is None:
            return username
        tail = f"_{suffix}"
        username = base[:50 - len(tail)] + tail
        suffix += 1


@router.post("/google", response_model=TokenResponse)
async def google_login(data: GoogleAuthRequest, db: AsyncSession = Depends(get_db)):
    if not GOOGLE_CLIENT_ID:
        raise HTTPException(status_code=503, detail="Google authentication is not configured")
    try:
        claims = await asyncio.to_thread(
            id_token.verify_oauth2_token,
            data.id_token,
            google_requests.Request(),
            GOOGLE_CLIENT_ID,
        )
    except Exception:
        raise HTTPException(status_code=401, detail="Invalid or expired Google ID token")

    google_sub = claims.get("sub")
    email = (claims.get("email") or "").lower().strip()
    if not google_sub or not email or claims.get("email_verified") is not True:
        raise HTTPException(status_code=401, detail="Google account email is not verified")

    result = await db.execute(select(User).where(User.google_sub == google_sub))
    user = result.scalar_one_or_none()

    if user is None:
        result = await db.execute(select(User).where(User.email == email))
        user = result.scalar_one_or_none()
        if user is not None:
            if user.google_sub and user.google_sub != google_sub:
                raise HTTPException(status_code=409, detail="This Eunoia account is linked to another Google account")
            user.google_sub = google_sub

    if user is None:
        username = await _generate_google_username(email, db)
        user = User(
            email=email,
            username=username,
            display_name=(claims.get("name") or email.split("@")[0]).strip()[:100],
            google_sub=google_sub,
            hashed_password=hash_password(secrets.token_urlsafe(48)),
        )
        db.add(user)
        await db.flush()
        db.add(AnalysisPreference(user_id=user.id, analysis_enabled=False, retention_days=30))

    if not user.is_active:
        raise HTTPException(status_code=403, detail="This Eunoia account is inactive")

    try:
        return await _issue_token_pair(user, db)
    except IntegrityError:
        await db.rollback()
        raise HTTPException(status_code=409, detail="Unable to link this Google account. Please try again.")


@router.post("/refresh", response_model=TokenResponse)
async def refresh_tokens(
    data: RefreshRequest,
    db: AsyncSession = Depends(get_db)
):
    user_id = decode_refresh_token(data.refresh_token)

    if not user_id:
        raise HTTPException(
            status_code=401,
            detail="Invalid or expired refresh token"
        )

    token_hash = hash_refresh_token(data.refresh_token)

    result = await db.execute(
        select(RefreshSession).where(
            RefreshSession.token_hash == token_hash,
            RefreshSession.user_id == user_id
        )
    )
    session = result.scalar_one_or_none()

    if session is None or session.revoked_at is not None:
        raise HTTPException(
            status_code=401,
            detail="Refresh session is invalid or has been revoked"
        )

    now = datetime.now(timezone.utc)

    if _utc_datetime(session.expires_at) <= now:
        session.revoked_at = now
        await db.commit()
        raise HTTPException(
            status_code=401,
            detail="Refresh session has expired. Please log in again."
        )

    user_result = await db.execute(
        select(User).where(User.id == user_id)
    )
    user = user_result.scalar_one_or_none()

    if user is None or not user.is_active:
        session.revoked_at = now
        await db.commit()
        raise HTTPException(
            status_code=401,
            detail="User not found or inactive"
        )

    # Rotate the refresh token: the old token cannot be reused.
    session.revoked_at = now

    access_token = create_access_token(user.id)
    new_refresh_token = create_refresh_token(user.id)

    db.add(
        RefreshSession(
            user_id=user.id,
            token_hash=hash_refresh_token(new_refresh_token),
            expires_at=now + timedelta(days=30),
        )
    )

    await db.commit()

    return TokenResponse(
        access_token=access_token,
        refresh_token=new_refresh_token,
    )


@router.post("/logout")
async def logout(
    data: RefreshRequest,
    db: AsyncSession = Depends(get_db)
):
    user_id = decode_refresh_token(data.refresh_token)

    if user_id:
        token_hash = hash_refresh_token(data.refresh_token)

        result = await db.execute(
            select(RefreshSession).where(
                RefreshSession.token_hash == token_hash,
                RefreshSession.user_id == user_id
            )
        )
        session = result.scalar_one_or_none()

        if session is not None and session.revoked_at is None:
            session.revoked_at = datetime.now(timezone.utc)
            await db.commit()

    # Safe to call even if the client token is already expired or invalid.
    return {"message": "Logged out"}


async def get_current_user(
    credentials: HTTPAuthorizationCredentials = Depends(bearer_scheme),
    db: AsyncSession = Depends(get_db)
):
    if credentials is None:
        raise HTTPException(
            status_code=401,
            detail="Authentication required",
            headers={"WWW-Authenticate": "Bearer"}
        )

    user_id = decode_access_token(credentials.credentials)

    if not user_id:
        raise HTTPException(
            status_code=401,
            detail="Invalid or expired access token",
            headers={"WWW-Authenticate": "Bearer"}
        )

    result = await db.execute(
        select(User).where(User.id == user_id)
    )
    user = result.scalar_one_or_none()

    if user is None or not user.is_active:
        raise HTTPException(
            status_code=401,
            detail="User not found or inactive"
        )

    return user


@router.get("/me", response_model=UserResponse)
async def get_me(
    current_user: User = Depends(get_current_user)
):
    return current_user


@router.get("/users/search")
async def search_users(
    q: str = Query(default="", max_length=50),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    search_term = q.strip()

    if len(search_term) < 2:
        return []

    result = await db.execute(
        select(User)
        .where(
            User.id != current_user.id,
            User.is_active == True,
            or_(
                User.username.ilike(f"%{search_term}%"),
                User.display_name.ilike(f"%{search_term}%")
            )
        )
        .order_by(User.username.asc())
        .limit(20)
    )

    users = result.scalars().all()

    return [
        {
            "id": user.id,
            "username": user.username,
            "display_name": user.display_name
        }
        for user in users
    ]
