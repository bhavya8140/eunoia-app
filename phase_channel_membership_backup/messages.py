import asyncio
from fastapi import APIRouter, Depends, HTTPException, WebSocket, WebSocketDisconnect
from sqlalchemy import select, desc
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db, AsyncSessionLocal
from app.services.analysis_service import analyze_message
from app.models import (
    User, Conversation, ConversationMember, WorkspaceMember,
    Channel, Message
)
from app.routers.auth import get_current_user
from app.security import decode_access_token
from app.message_schemas import DirectConversationCreate, MessageCreate

router = APIRouter(tags=["Conversations and Messages"])

# Retain background tasks until they finish.
_analysis_tasks = set()


def _schedule_private_analysis(message_id, conversation_id, user_id, content):
    task = asyncio.create_task(
        analyze_message(
            message_id=message_id,
            conversation_id=conversation_id,
            user_id=user_id,
            message_content=content,
        )
    )
    _analysis_tasks.add(task)
    task.add_done_callback(_analysis_tasks.discard)




async def can_access_conversation(db, conversation, user_id):
    if conversation.conversation_type == "channel":
        if not conversation.workspace_id:
            return False

        membership = await db.execute(
            select(WorkspaceMember).where(
                WorkspaceMember.workspace_id == conversation.workspace_id,
                WorkspaceMember.user_id == user_id
            )
        )
        member = membership.scalar_one_or_none()
        if member is None:
            return False

        if conversation.channel_id:
            channel_result = await db.execute(
                select(Channel).where(Channel.id == conversation.channel_id)
            )
            channel = channel_result.scalar_one_or_none()
            if channel is None:
                return False
            if channel.is_private and member.role not in ("owner", "admin"):
                return channel.created_by == user_id

        return True

    result = await db.execute(
        select(ConversationMember).where(
            ConversationMember.conversation_id == conversation.id,
            ConversationMember.user_id == user_id
        )
    )
    return result.scalar_one_or_none() is not None

@router.post("/conversations/direct", status_code=201)
async def create_direct_conversation(
    data: DirectConversationCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    result = await db.execute(
        select(User).where(User.username == data.username.strip())
    )
    other_user = result.scalar_one_or_none()

    if other_user is None or not other_user.is_active:
        raise HTTPException(status_code=404, detail="User not found")

    if other_user.id == current_user.id:
        raise HTTPException(status_code=400, detail="Cannot start a conversation with yourself")

    conversation = Conversation(
        conversation_type="direct",
        created_by=current_user.id
    )
    db.add(conversation)
    await db.flush()

    db.add_all([
        ConversationMember(
            conversation_id=conversation.id,
            user_id=current_user.id
        ),
        ConversationMember(
            conversation_id=conversation.id,
            user_id=other_user.id
        )
    ])

    await db.commit()

    return {
        "id": conversation.id,
        "conversation_type": "direct",
        "members": [current_user.username, other_user.username]
    }

@router.get("/conversations")
async def list_conversations(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    direct_result = await db.execute(
        select(Conversation)
        .join(
            ConversationMember,
            Conversation.id == ConversationMember.conversation_id
        )
        .where(
            ConversationMember.user_id == current_user.id,
            Conversation.conversation_type == "direct"
        )
        .order_by(Conversation.created_at.desc())
    )
    direct = direct_result.scalars().all()

    workspace_result = await db.execute(
        select(Conversation)
        .join(
            WorkspaceMember,
            Conversation.workspace_id == WorkspaceMember.workspace_id
        )
        .where(
            WorkspaceMember.user_id == current_user.id,
            Conversation.conversation_type == "channel"
        )
        .order_by(Conversation.created_at.desc())
    )
    channels = workspace_result.scalars().all()

    visible = []
    for conversation in direct + channels:
        if await can_access_conversation(db, conversation, current_user.id):
            visible.append({
                "id": conversation.id,
                "conversation_type": conversation.conversation_type,
                "title": conversation.title,
                "workspace_id": conversation.workspace_id,
                "channel_id": conversation.channel_id,
                "created_at": conversation.created_at.isoformat()
            })

    return visible

@router.post("/conversations/{conversation_id}/messages", status_code=201)
async def send_message(
    conversation_id: str,
    data: MessageCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    result = await db.execute(
        select(Conversation).where(Conversation.id == conversation_id)
    )
    conversation = result.scalar_one_or_none()

    if conversation is None:
        raise HTTPException(status_code=404, detail="Conversation not found")

    if not await can_access_conversation(db, conversation, current_user.id):
        raise HTTPException(status_code=403, detail="Conversation access denied")

    message = Message(
        conversation_id=conversation_id,
        sender_id=current_user.id,
        content=data.content.strip(),
        message_type="text"
    )
    db.add(message)
    await db.commit()
    await db.refresh(message)

    _schedule_private_analysis(
        message.id,
        conversation_id,
        current_user.id,
        message.content,
    )

    payload = {
        "id": message.id,
        "conversation_id": message.conversation_id,
        "sender_id": message.sender_id,
        "content": message.content,
        "message_type": message.message_type,
        "created_at": message.created_at.isoformat()
    }

    await manager.broadcast(conversation_id, payload)
    return payload

@router.get("/conversations/{conversation_id}/messages")
async def get_messages(
    conversation_id: str,
    limit: int = 50,
    before_id: str | None = None,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    limit = max(1, min(limit, 100))

    result = await db.execute(
        select(Conversation).where(Conversation.id == conversation_id)
    )
    conversation = result.scalar_one_or_none()

    if conversation is None:
        raise HTTPException(status_code=404, detail="Conversation not found")

    if not await can_access_conversation(db, conversation, current_user.id):
        raise HTTPException(status_code=403, detail="Conversation access denied")

    query = select(Message).where(Message.conversation_id == conversation_id)

    if before_id:
        cursor_result = await db.execute(
            select(Message).where(
                Message.id == before_id,
                Message.conversation_id == conversation_id
            )
        )
        cursor = cursor_result.scalar_one_or_none()
        if cursor is None:
            raise HTTPException(status_code=400, detail="Invalid message cursor")
        query = query.where(Message.created_at < cursor.created_at)

    result = await db.execute(
        query.order_by(desc(Message.created_at), desc(Message.id)).limit(limit)
    )
    messages = list(reversed(result.scalars().all()))

    return [
        {
            "id": message.id,
            "conversation_id": message.conversation_id,
            "sender_id": message.sender_id,
            "content": message.content,
            "message_type": message.message_type,
            "created_at": message.created_at.isoformat()
        }
        for message in messages
    ]

class ConnectionManager:
    def __init__(self):
        self.connections = {}

    async def connect(self, conversation_id, websocket):
        await websocket.accept()
        self.connections.setdefault(conversation_id, []).append(websocket)

    def disconnect(self, conversation_id, websocket):
        sockets = self.connections.get(conversation_id, [])
        if websocket in sockets:
            sockets.remove(websocket)
        if not sockets:
            self.connections.pop(conversation_id, None)

    async def broadcast(self, conversation_id, payload):
        for websocket in list(self.connections.get(conversation_id, [])):
            try:
                await websocket.send_json(payload)
            except Exception:
                self.disconnect(conversation_id, websocket)

manager = ConnectionManager()

@router.websocket("/ws/conversations/{conversation_id}")
async def conversation_socket(websocket: WebSocket, conversation_id: str):
    token = websocket.query_params.get("token")
    user_id = decode_access_token(token) if token else None

    if not user_id:
        await websocket.close(code=4401)
        return

    async with AsyncSessionLocal() as db:
        result = await db.execute(
            select(User).where(User.id == user_id, User.is_active == True)
        )
        user = result.scalar_one_or_none()

        conversation_result = await db.execute(
            select(Conversation).where(Conversation.id == conversation_id)
        )
        conversation = conversation_result.scalar_one_or_none()

        if (
            user is None
            or conversation is None
            or not await can_access_conversation(db, conversation, user_id)
        ):
            await websocket.close(code=4403)
            return

    await manager.connect(conversation_id, websocket)

    try:
        while True:
            content = (await websocket.receive_text()).strip()

            if not content:
                continue

            if len(content) > 10000:
                await websocket.send_json({
                    "error": "Message exceeds 10000 characters"
                })
                continue

            async with AsyncSessionLocal() as db:
                result = await db.execute(
                    select(Conversation).where(
                        Conversation.id == conversation_id
                    )
                )
                conversation = result.scalar_one_or_none()

                if (
                    conversation is None
                    or not await can_access_conversation(db, conversation, user_id)
                ):
                    await websocket.close(code=4403)
                    break

                message = Message(
                    conversation_id=conversation_id,
                    sender_id=user_id,
                    content=content,
                    message_type="text"
                )
                db.add(message)
                await db.commit()
                await db.refresh(message)

                _schedule_private_analysis(
                    message.id,
                    conversation_id,
                    user_id,
                    message.content,
                )

                payload = {
                    "id": message.id,
                    "conversation_id": message.conversation_id,
                    "sender_id": message.sender_id,
                    "content": message.content,
                    "message_type": message.message_type,
                    "created_at": message.created_at.isoformat()
                }

            await manager.broadcast(conversation_id, payload)

    except WebSocketDisconnect:
        pass
    finally:
        manager.disconnect(conversation_id, websocket)
