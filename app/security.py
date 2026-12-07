import secrets
import os
from pathlib import Path
import hashlib
import hmac
from datetime import datetime, timedelta, timezone
from jose import jwt, JWTError

_local_secret_path = Path(__file__).resolve().parent.parent / ".secret_key"
SECRET_KEY = os.getenv("EUNOIA_SECRET_KEY")
if not SECRET_KEY:
    if os.getenv("RENDER") or os.getenv("ENVIRONMENT") == "production":
        raise RuntimeError("EUNOIA_SECRET_KEY must be configured in production.")
    if not _local_secret_path.exists():
        raise RuntimeError("Local .secret_key file is missing.")
    SECRET_KEY = _local_secret_path.read_text(encoding="utf-8").strip()
if len(SECRET_KEY) < 32:
    raise RuntimeError("JWT secret must contain at least 32 characters.")

ALGORITHM = "HS256"
ACCESS_TOKEN_MINUTES = 30
REFRESH_TOKEN_DAYS = 30

def hash_password(password: str) -> str:
    salt = os.urandom(16)
    hashed = hashlib.scrypt(password.encode("utf-8"), salt=salt, n=2**14, r=8, p=1, dklen=32)
    return f"scrypt${salt.hex()}${hashed.hex()}"

def verify_password(password: str, stored_hash: str) -> bool:
    try:
        algorithm, salt_hex, hash_hex = stored_hash.split("$")
        if algorithm != "scrypt":
            return False
        actual = hashlib.scrypt(password.encode("utf-8"), salt=bytes.fromhex(salt_hex), n=2**14, r=8, p=1, dklen=32)
        return hmac.compare_digest(actual, bytes.fromhex(hash_hex))
    except (ValueError, TypeError):
        return False

def create_access_token(user_id: str) -> str:
    now = datetime.now(timezone.utc)
    return jwt.encode({"sub": user_id, "type": "access", "iat": now, "exp": now + timedelta(minutes=ACCESS_TOKEN_MINUTES)}, SECRET_KEY, algorithm=ALGORITHM)

def decode_access_token(token: str):
    try:
        payload = jwt.decode(token, SECRET_KEY, algorithms=[ALGORITHM])
        return payload.get("sub") if payload.get("type", "access") == "access" else None
    except JWTError:
        return None

def create_refresh_token(user_id: str) -> str:
    now = datetime.now(timezone.utc)
    return jwt.encode({"sub": user_id, "type": "refresh", "jti": secrets.token_urlsafe(32), "iat": now, "exp": now + timedelta(days=REFRESH_TOKEN_DAYS)}, SECRET_KEY, algorithm=ALGORITHM)

def decode_refresh_token(token: str):
    try:
        payload = jwt.decode(token, SECRET_KEY, algorithms=[ALGORITHM])
        return payload.get("sub") if payload.get("type") == "refresh" else None
    except JWTError:
        return None

def hash_refresh_token(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()
