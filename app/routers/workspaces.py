
from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import delete, func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models import (
    User,
    Workspace,
    WorkspaceMember,
    Channel,
    Conversation,
    ConversationMember,
    Message,
    MessageAnalysis,
)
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
    # The workspace creator is always treated as its owner.
    result = await db.execute(
        select(Workspace).where(Workspace.id == workspace_id)
    )
    workspace = result.scalar_one_or_none()

    if workspace is None:
        raise HTTPException(status_code=404, detail="Workspace not found")

    if workspace.created_by == user_id:
        return await get_membership(db, workspace_id, user_id)

    membership = await get_membership(db, workspace_id, user_id)

    if membership is None or membership.role.lower() not in ("owner", "admin"):
        raise HTTPException(
            status_code=403,
            detail="Workspace admin access required"
        )

    return membership


async def require_owner(db, workspace_id, user_id):
    result = await db.execute(
        select(Workspace).where(Workspace.id == workspace_id)
    )
    workspace = result.scalar_one_or_none()

    if workspace is None:
        raise HTTPException(status_code=404, detail="Workspace not found")

    if workspace.created_by == user_id:
        return await get_membership(db, workspace_id, user_id)

    membership = await get_membership(db, workspace_id, user_id)

    if membership is None or membership.role.lower() != "owner":
        raise HTTPException(
            status_code=403,
            detail="Only the workspace Owner can add members"
        )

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
        "role": "owner",
        "member_count": 1
    }


@router.get("")
async def list_workspaces(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    member_count = (
        select(func.count(WorkspaceMember.id))
        .where(WorkspaceMember.workspace_id == Workspace.id)
        .correlate(Workspace)
        .scalar_subquery()
    )

    result = await db.execute(
        select(Workspace, WorkspaceMember.role, member_count)
        .join(WorkspaceMember, Workspace.id == WorkspaceMember.workspace_id)
        .where(WorkspaceMember.user_id == current_user.id)
        .order_by(Workspace.created_at.desc())
    )

    return [
        {
            "id": workspace.id,
            "name": workspace.name,
            "description": workspace.description,
            "role": (
                "owner"
                if workspace.created_by == current_user.id
                else role
            ),
            "member_count": count
        }
        for workspace, role, count in result.all()
    ]


@router.post("/{workspace_id}/leave")
async def leave_workspace(
    workspace_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    result = await db.execute(
        select(Workspace).where(Workspace.id == workspace_id)
    )
    workspace = result.scalar_one_or_none()

    if workspace is None:
        raise HTTPException(status_code=404, detail="Workspace not found")

    membership = await get_membership(db, workspace_id, current_user.id)

    if membership is None:
        raise HTTPException(
            status_code=403,
            detail="You are not a member of this workspace"
        )

    is_owner = (
        workspace.created_by == current_user.id
        or membership.role.lower() == "owner"
    )

    if is_owner:
        result = await db.execute(
            select(WorkspaceMember)
            .where(
                WorkspaceMember.workspace_id == workspace_id,
                WorkspaceMember.user_id != current_user.id
            )
            .order_by(WorkspaceMember.joined_at.asc())
        )
        remaining_members = result.scalars().all()

        if remaining_members:
            new_owner = remaining_members[0]
            new_owner.role = "owner"
            workspace.created_by = new_owner.user_id
        # If the owner is the final member, allow the exit. The workspace
        # remains orphaned but can still be deleted by its original creator.

    conversation_ids = (
        select(Conversation.id)
        .where(Conversation.workspace_id == workspace_id)
    )

    await db.execute(
        delete(ConversationMember).where(
            ConversationMember.user_id == current_user.id,
            ConversationMember.conversation_id.in_(conversation_ids)
        )
    )

    await db.execute(
        delete(WorkspaceMember).where(
            WorkspaceMember.workspace_id == workspace_id,
            WorkspaceMember.user_id == current_user.id
        )
    )

    await db.commit()

    return {
        "success": True,
        "workspace_id": workspace_id,
        "message": "You have left the workspace."
    }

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
        is_private=False,
        created_by=current_user.id
    )
    db.add(channel)

    try:
        await db.flush()

        conversation = Conversation(
            workspace_id=workspace_id,
            channel_id=channel.id,
            conversation_type="channel",
            title=channel.name,
            created_by=current_user.id
        )
        db.add(conversation)
        await db.flush()

        db.add(ConversationMember(
            conversation_id=conversation.id,
            user_id=current_user.id
        ))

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
        "is_private": False
    }



async def require_channel_manager(db, workspace_id, channel_id, user_id):
    # Verify workspace.
    result = await db.execute(
        select(Workspace).where(Workspace.id == workspace_id)
    )
    workspace = result.scalar_one_or_none()

    if workspace is None:
        raise HTTPException(status_code=404, detail="Workspace not found")

    # Verify channel belongs to this workspace.
    result = await db.execute(
        select(Channel).where(
            Channel.id == channel_id,
            Channel.workspace_id == workspace_id
        )
    )
    channel = result.scalar_one_or_none()

    if channel is None:
        raise HTTPException(status_code=404, detail="Channel not found")

    # Workspace creator can manage every channel.
    if workspace.created_by == user_id:
        return channel

    # Channel creator can manage their own channel.
    if channel.created_by == user_id:
        return channel

    # Also allow users with workspace owner role.
    membership = await get_membership(db, workspace_id, user_id)

    if membership is not None and membership.role.lower() == "owner":
        return channel

    raise HTTPException(
        status_code=403,
        detail="Only the workspace owner or channel owner can manage members"
    )



@router.post(
    "/{workspace_id}/channels/{channel_id}/members",
    status_code=status.HTTP_201_CREATED
)
async def add_channel_member(
    workspace_id: str,
    channel_id: str,
    data: MemberAdd,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    await require_channel_manager(
        db, workspace_id, channel_id, current_user.id
    )

    result = await db.execute(
        select(Channel).where(
            Channel.id == channel_id,
            Channel.workspace_id == workspace_id
        )
    )
    channel = result.scalar_one_or_none()

    if channel is None:
        raise HTTPException(status_code=404, detail="Channel not found")

    result = await db.execute(
        select(Conversation).where(
            Conversation.channel_id == channel_id
        )
    )
    conversation = result.scalar_one_or_none()

    if conversation is None:
        raise HTTPException(
            status_code=404,
            detail="Channel conversation not found"
        )

    # Channel invitations are email-only. Normalize whitespace and casing,
    # then require an exact match to the registered account email.
    invite_email = data.email.strip().casefold()
    if not invite_email or "@" not in invite_email:
        raise HTTPException(status_code=422, detail="Enter the email address registered to the Eunoia account.")

    result = await db.execute(
        select(User).where(func.lower(User.email) == invite_email)
    )
    new_user = result.scalar_one_or_none()

    if new_user is None or not new_user.is_active:
        raise HTTPException(
            status_code=404,
            detail="No active Eunoia account is registered with that email. Ask the person to confirm the email they used to create their Eunoia account."
        )

    result = await db.execute(
        select(ConversationMember).where(
            ConversationMember.conversation_id == conversation.id,
            ConversationMember.user_id == new_user.id
        )
    )

    if result.scalar_one_or_none():
        raise HTTPException(
            status_code=409,
            detail="This member is already added to the channel."
        )

    # Ensure the workspace appears in the invited user's workspace list.
    workspace_membership = await get_membership(
        db, workspace_id, new_user.id
    )

    if workspace_membership is None:
        db.add(WorkspaceMember(
            workspace_id=workspace_id,
            user_id=new_user.id,
            role="member"
        ))

    # Add the user only to this selected channel.
    db.add(ConversationMember(
        conversation_id=conversation.id,
        user_id=new_user.id
    ))

    await db.commit()

    return {
        "workspace_id": workspace_id,
        "channel_id": channel_id,
        "conversation_id": conversation.id,
        "user_id": new_user.id,
        "username": new_user.username,
        "role": "member"
    }



@router.get("/{workspace_id}/channels/{channel_id}/members")
async def list_channel_members(
    workspace_id: str,
    channel_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    result = await db.execute(
        select(Channel).where(Channel.id == channel_id, Channel.workspace_id == workspace_id)
    )
    if result.scalar_one_or_none() is None:
        raise HTTPException(status_code=404, detail="Channel not found")

    result = await db.execute(
        select(Conversation).where(Conversation.channel_id == channel_id)
    )
    conversation = result.scalar_one_or_none()
    if conversation is None:
        raise HTTPException(status_code=404, detail="Channel conversation not found")

    is_member = await db.execute(select(ConversationMember.id).where(
        ConversationMember.conversation_id == conversation.id,
        ConversationMember.user_id == current_user.id
    ))
    if is_member.scalar_one_or_none() is None:
        raise HTTPException(status_code=403, detail="Channel membership required")

    result = await db.execute(
        select(User, ConversationMember.joined_at)
        .join(ConversationMember, ConversationMember.user_id == User.id)
        .where(ConversationMember.conversation_id == conversation.id)
        .order_by(User.username)
    )
    return [{"id": user.id, "username": user.username,
             "display_name": user.display_name,
             "joined_at": joined_at.isoformat() if joined_at else None}
            for user, joined_at in result.all()]


@router.delete("/{workspace_id}/channels/{channel_id}/members/{member_user_id}")
async def remove_channel_member(
    workspace_id: str,
    channel_id: str,
    member_user_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    await require_channel_manager(
        db, workspace_id, channel_id, current_user.id
    )

    result = await db.execute(
        select(Channel).where(
            Channel.id == channel_id,
            Channel.workspace_id == workspace_id
        )
    )
    channel = result.scalar_one_or_none()

    if channel is None:
        raise HTTPException(status_code=404, detail="Channel not found")

    result = await db.execute(
        select(Conversation).where(
            Conversation.channel_id == channel_id
        )
    )
    conversation = result.scalar_one_or_none()

    if conversation is None:
        raise HTTPException(status_code=404, detail="Channel conversation not found")

    result = await db.execute(
        select(ConversationMember).where(
            ConversationMember.conversation_id == conversation.id,
            ConversationMember.user_id == member_user_id
        )
    )
    membership = result.scalar_one_or_none()

    if membership is None:
        raise HTTPException(status_code=404, detail="Member is not in this channel")

    # Find remaining channel members before removing the target.
    result = await db.execute(
        select(ConversationMember)
        .where(
            ConversationMember.conversation_id == conversation.id,
            ConversationMember.user_id != member_user_id
        )
        .order_by(ConversationMember.joined_at.asc())
    )
    remaining_members = result.scalars().all()

    # Transfer channel ownership if its creator is removed.
    if channel.created_by == member_user_id and remaining_members:
        channel.created_by = remaining_members[0].user_id

    await db.delete(membership)

    # Remove workspace membership only if no other channel memberships remain.
    remaining = await db.execute(
        select(func.count(ConversationMember.id))
        .join(Conversation, Conversation.id == ConversationMember.conversation_id)
        .where(
            Conversation.workspace_id == workspace_id,
            ConversationMember.user_id == member_user_id
        )
    )

    if int(remaining.scalar_one() or 0) == 0:
        await db.execute(
            delete(WorkspaceMember).where(
                WorkspaceMember.workspace_id == workspace_id,
                WorkspaceMember.user_id == member_user_id
            )
        )

    await db.commit()

    return {
        "success": True,
        "workspace_id": workspace_id,
        "channel_id": channel_id,
        "user_id": member_user_id
    }

@router.delete("/{workspace_id}/channels/{channel_id}")
async def delete_channel(
    workspace_id: str,
    channel_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    # Only channel managers can permanently delete a channel.
    await require_channel_manager(db, workspace_id, channel_id, current_user.id)

    result = await db.execute(
        select(Channel).where(
            Channel.id == channel_id,
            Channel.workspace_id == workspace_id
        )
    )
    channel = result.scalar_one_or_none()
    if channel is None:
        raise HTTPException(status_code=404, detail="Channel not found")

    result = await db.execute(
        select(Conversation).where(Conversation.channel_id == channel_id)
    )
    conversation = result.scalar_one_or_none()
    if conversation is not None:
        await db.execute(delete(MessageAnalysis).where(
            MessageAnalysis.conversation_id == conversation.id
        ))
        await db.execute(delete(Message).where(
            Message.conversation_id == conversation.id
        ))
        await db.execute(delete(ConversationMember).where(
            ConversationMember.conversation_id == conversation.id
        ))
        await db.delete(conversation)

    await db.delete(channel)
    await db.commit()
    return {"success": True, "channel_id": channel_id, "message": "Channel deleted"}


@router.post("/{workspace_id}/channels/{channel_id}/leave")
async def leave_channel(
    workspace_id: str,
    channel_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    # Verify that the channel belongs to this workspace.
    result = await db.execute(
        select(Channel).where(
            Channel.id == channel_id,
            Channel.workspace_id == workspace_id
        )
    )
    channel = result.scalar_one_or_none()

    if channel is None:
        raise HTTPException(status_code=404, detail="Channel not found")

    # Find the channel conversation.
    result = await db.execute(
        select(Conversation).where(
            Conversation.channel_id == channel_id
        )
    )
    conversation = result.scalar_one_or_none()

    if conversation is None:
        raise HTTPException(
            status_code=404,
            detail="Channel conversation not found"
        )

    # Confirm that the current user is a channel member.
    result = await db.execute(
        select(ConversationMember).where(
            ConversationMember.conversation_id == conversation.id,
            ConversationMember.user_id == current_user.id
        )
    )
    membership = result.scalar_one_or_none()

    if membership is None:
        raise HTTPException(
            status_code=403,
            detail="You are not a member of this channel"
        )

    # Find remaining members before removing the current user.
    result = await db.execute(
        select(ConversationMember)
        .where(
            ConversationMember.conversation_id == conversation.id,
            ConversationMember.user_id != current_user.id
        )
        .order_by(ConversationMember.joined_at.asc())
    )
    remaining_members = result.scalars().all()

    # Transfer channel ownership if its creator is leaving.
    if channel.created_by == current_user.id and remaining_members:
        channel.created_by = remaining_members[0].user_id

    # Remove only the channel membership.
    # Keep the channel, workspace membership, and message history.
    await db.delete(membership)
    await db.commit()

    return {
        "success": True,
        "workspace_id": workspace_id,
        "channel_id": channel_id,
        "message": "You have left the channel."
    }


@router.delete("/{workspace_id}")
async def delete_workspace(
    workspace_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    result = await db.execute(select(Workspace).where(Workspace.id == workspace_id))
    workspace = result.scalar_one_or_none()
    if workspace is None:
        raise HTTPException(status_code=404, detail="Group not found")
    if workspace.created_by != current_user.id:
        membership = await get_membership(db, workspace_id, current_user.id)
        if membership is None or membership.role.lower() != "owner":
            raise HTTPException(status_code=403, detail="Only the group owner can delete it")

    # Explicit child cleanup keeps this reliable with SQLite even when FK cascade
    # enforcement was not enabled when the database connection was created.
    conv_ids = select(Conversation.id).where(Conversation.workspace_id == workspace_id)
    await db.execute(delete(MessageAnalysis).where(MessageAnalysis.conversation_id.in_(conv_ids)))
    await db.execute(delete(Message).where(Message.conversation_id.in_(conv_ids)))
    await db.execute(delete(ConversationMember).where(ConversationMember.conversation_id.in_(conv_ids)))
    await db.execute(delete(Conversation).where(Conversation.workspace_id == workspace_id))
    await db.execute(delete(Channel).where(Channel.workspace_id == workspace_id))
    await db.execute(delete(WorkspaceMember).where(WorkspaceMember.workspace_id == workspace_id))
    await db.delete(workspace)
    await db.commit()
    return {"success": True, "workspace_id": workspace_id, "message": "Group deleted"}


@router.get("/{workspace_id}/channels")
async def list_channels(
    workspace_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    membership = await get_membership(
        db, workspace_id, current_user.id
    )

    if membership is None:
        raise HTTPException(
            status_code=403,
            detail="Workspace membership required"
        )

    result = await db.execute(
        select(Channel)
        .join(Conversation, Conversation.channel_id == Channel.id)
        .join(
            ConversationMember,
            ConversationMember.conversation_id == Conversation.id
        )
        .where(
            Channel.workspace_id == workspace_id,
            ConversationMember.user_id == current_user.id
        )
        .order_by(Channel.name)
    )

    channels = result.scalars().all()

    return [
        {
            "id": channel.id,
            "workspace_id": channel.workspace_id,
            "name": channel.name,
            "description": channel.description,
            "is_private": False
        }
        for channel in channels
    ]
