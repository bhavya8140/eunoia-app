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


async def _run_private_analysis(message_id, conversation_id, user_id, content):
    result = await analyze_message(
        message_id=message_id,
        conversation_id=conversation_id,
        user_id=user_id,
        message_content=content,
    )

    # Send a notification only to the account whose analysis was generated.
    if result.get("status") == "analyzed":
        await manager.send_to_user(
            conversation_id,
            user_id,
            {
                "type": "analysis_ready",
                "user_id": user_id,
                "message_id": message_id,
            },
        )


def _schedule_private_analysis(message_id, conversation_id, user_id, content):
    task = asyncio.create_task(
        _run_private_analysis(
            message_id, conversation_id, user_id, content
        )
    )
    _analysis_tasks.add(task)
    task.add_done_callback(_analysis_tasks.discard)




async def can_access_conversation(db, conversation, user_id):
    if conversation.conversation_type == "channel":
        if not conversation.channel_id:
            return False

        result = await db.execute(
            select(ConversationMember).where(
                ConversationMember.conversation_id == conversation.id,
                ConversationMember.user_id == user_id
            )
        )
        return result.scalar_one_or_none() is not None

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
        self.user_connections = {}

    async def connect(self, conversation_id, websocket, user_id=None):
        await websocket.accept()
        self.connections.setdefault(conversation_id, []).append(websocket)

        if user_id is not None:
            key = (conversation_id, user_id)
            self.user_connections.setdefault(key, []).append(websocket)

    def disconnect(self, conversation_id, websocket):
        sockets = self.connections.get(conversation_id, [])
        if websocket in sockets:
            sockets.remove(websocket)
        if not sockets:
            self.connections.pop(conversation_id, None)

        # Remove this socket from all private-user connection lists.
        for key in list(self.user_connections):
            if key[0] == conversation_id:
                user_sockets = self.user_connections[key]
                if websocket in user_sockets:
                    user_sockets.remove(websocket)
                if not user_sockets:
                    self.user_connections.pop(key, None)

    async def send_to_user(self, conversation_id, user_id, payload):
        key = (conversation_id, user_id)

        for websocket in list(self.user_connections.get(key, [])):
            try:
                await websocket.send_json(payload)
            except Exception:
                self.disconnect(conversation_id, websocket)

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

    await manager.connect(conversation_id, websocket, user_id)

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
