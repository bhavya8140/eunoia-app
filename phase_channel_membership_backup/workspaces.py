from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models import User, Workspace, WorkspaceMember, Channel, Conversation
from app.routers.auth import get_current_user
from app.workspace_schemas import WorkspaceCreate, MemberAdd, ChannelCreate

router = APIRouter(prefix="/workspaces", tags=["Workspaces"])

async def get_membership(db, workspace_id, user_id):
    result = await db.execute(
        select(WorkspaceMember).where(
            WorkspaceMember.workspace_id == workspace_id,
            WorkspaceMember.user_id == user_id
        )
    )
    return result.scalar_one_or_none()

async def require_admin(db, workspace_id, user_id):
    membership = await get_membership(db, workspace_id, user_id)
    if membership is None or membership.role not in ("owner", "admin"):
        raise HTTPException(status_code=403, detail="Workspace admin access required")
    return membership

@router.post("", status_code=status.HTTP_201_CREATED)
async def create_workspace(
    data: WorkspaceCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    workspace = Workspace(
        name=data.name.strip(),
        description=data.description,
        created_by=current_user.id
    )
    db.add(workspace)
    await db.flush()

    db.add(WorkspaceMember(
        workspace_id=workspace.id,
        user_id=current_user.id,
        role="owner"
    ))

    await db.commit()
    await db.refresh(workspace)

    return {
        "id": workspace.id,
        "name": workspace.name,
        "description": workspace.description,
        "created_by": workspace.created_by,
        "role": "owner"
    }

@router.get("")
async def list_workspaces(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    result = await db.execute(
        select(Workspace, WorkspaceMember.role)
        .join(WorkspaceMember, Workspace.id == WorkspaceMember.workspace_id)
        .where(WorkspaceMember.user_id == current_user.id)
        .order_by(Workspace.created_at.desc())
    )

    return [
        {
            "id": workspace.id,
            "name": workspace.name,
            "description": workspace.description,
            "role": role
        }
        for workspace, role in result.all()
    ]

@router.post("/{workspace_id}/members", status_code=status.HTTP_201_CREATED)
async def add_workspace_member(
    workspace_id: str,
    data: MemberAdd,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    await require_admin(db, workspace_id, current_user.id)

    result = await db.execute(
        select(Workspace).where(Workspace.id == workspace_id)
    )
    if result.scalar_one_or_none() is None:
        raise HTTPException(status_code=404, detail="Workspace not found")

    result = await db.execute(
        select(User).where(User.username == data.username.strip())
    )
    new_user = result.scalar_one_or_none()

    if new_user is None or not new_user.is_active:
        raise HTTPException(status_code=404, detail="User not found")

    existing = await get_membership(db, workspace_id, new_user.id)
    if existing:
        raise HTTPException(status_code=409, detail="User is already a workspace member")

    membership = WorkspaceMember(
        workspace_id=workspace_id,
        user_id=new_user.id,
        role="member"
    )
    db.add(membership)
    await db.commit()

    return {
        "workspace_id": workspace_id,
        "user_id": new_user.id,
        "username": new_user.username,
        "role": "member"
    }

@router.get("/{workspace_id}/members")
async def list_workspace_members(
    workspace_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    if not await get_membership(db, workspace_id, current_user.id):
        raise HTTPException(status_code=403, detail="Workspace membership required")

    result = await db.execute(
        select(User, WorkspaceMember.role)
        .join(WorkspaceMember, User.id == WorkspaceMember.user_id)
        .where(WorkspaceMember.workspace_id == workspace_id)
        .order_by(User.username)
    )

    return [
        {
            "id": user.id,
            "username": user.username,
            "display_name": user.display_name,
            "role": role
        }
        for user, role in result.all()
    ]

@router.post("/{workspace_id}/channels", status_code=status.HTTP_201_CREATED)
async def create_channel(
    workspace_id: str,
    data: ChannelCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    await require_admin(db, workspace_id, current_user.id)

    channel = Channel(
        workspace_id=workspace_id,
        name=data.name.strip().lower(),
        description=data.description,
        is_private=data.is_private,
        created_by=current_user.id
    )
    db.add(channel)

    try:
        await db.flush()

        # Each channel has a linked conversation for message storage.
        conversation = Conversation(
            workspace_id=workspace_id,
            channel_id=channel.id,
            conversation_type="channel",
            title=channel.name,
            created_by=current_user.id
        )
        db.add(conversation)
        await db.commit()
        await db.refresh(channel)
    except Exception:
        await db.rollback()
        raise

    return {
        "id": channel.id,
        "workspace_id": channel.workspace_id,
        "name": channel.name,
        "description": channel.description,
        "is_private": channel.is_private
    }

@router.get("/{workspace_id}/channels")
async def list_channels(
    workspace_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    membership = await get_membership(db, workspace_id, current_user.id)
    if membership is None:
        raise HTTPException(status_code=403, detail="Workspace membership required")

    query = select(Channel).where(Channel.workspace_id == workspace_id)

    if membership.role not in ("owner", "admin"):
        query = query.where(
            (Channel.is_private == False) |
            (Channel.created_by == current_user.id)
        )

    result = await db.execute(query.order_by(Channel.name))
    channels = result.scalars().all()

    return [
        {
            "id": channel.id,
            "workspace_id": channel.workspace_id,
            "name": channel.name,
            "description": channel.description,
            "is_private": channel.is_private
        }
        for channel in channels
    ]
