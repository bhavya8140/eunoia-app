import json

from fastapi import APIRouter, Depends, HTTPException
from fastapi.concurrency import run_in_threadpool
from pydantic import BaseModel, Field
from sqlalchemy import select, desc
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models import AnalysisPreference, Conversation, ConversationMember, MessageAnalysis
from app.routers.auth import get_current_user
from app.ai.rewrite import rewrite_message

router = APIRouter(prefix="/intelligence", tags=["Conversation Intelligence"])


async def require_analysis_enabled(db: AsyncSession, user_id: str):
    result = await db.execute(
        select(AnalysisPreference).where(
            AnalysisPreference.user_id == user_id
        )
    )
    preference = result.scalar_one_or_none()

    if preference is None or not preference.analysis_enabled:
        raise HTTPException(
            status_code=403,
            detail="AI features are disabled in your privacy settings.",
        )

    return preference


@router.get("/conversations/{conversation_id}/history")
async def get_intelligence_history(
    conversation_id: str,
    limit: int = 20,
    db: AsyncSession = Depends(get_db),
    current_user=Depends(get_current_user),
):
    await require_analysis_enabled(db, current_user.id)
    limit = max(1, min(limit, 50))

    conversation_result = await db.execute(
        select(Conversation).where(Conversation.id == conversation_id)
    )
    if conversation_result.scalar_one_or_none() is None:
        raise HTTPException(status_code=404, detail="Conversation not found")

    member_result = await db.execute(
        select(ConversationMember.user_id).where(
            ConversationMember.conversation_id == conversation_id
        )
    )
    member_ids = set(member_result.scalars().all())
    if current_user.id not in member_ids:
        raise HTTPException(status_code=403, detail="Conversation access denied")

    enabled_result = await db.execute(
        select(AnalysisPreference.user_id).where(
            AnalysisPreference.user_id.in_(member_ids),
            AnalysisPreference.analysis_enabled.is_(True),
        )
    )
    enabled_member_ids = set(enabled_result.scalars().all())
    if enabled_member_ids != member_ids:
        return {
            "conversation_id": conversation_id,
            "sharing_status": "awaiting_member_consent",
            "member_count": len(member_ids),
            "enabled_member_count": len(enabled_member_ids),
            "records": [],
        }

    result = await db.execute(
        select(MessageAnalysis)
        .where(
            MessageAnalysis.conversation_id == conversation_id,
            MessageAnalysis.tension_data.contains('"analysis_scope": "shared_conversation"'),
        )
        .order_by(desc(MessageAnalysis.created_at))
        .limit(limit)
    )
    records = result.scalars().all()

    return {
        "conversation_id": conversation_id,
        "sharing_status": "shared",
        "member_count": len(member_ids),
        "records": [
            {
                "message_id": record.message_id,
                "tension_score": record.tension_score,
                "tension_level": record.tension_level,
                "analysis": {
                    key: value
                    for key, value in json.loads(record.tension_data).items()
                    if key != "private_intervention"
                },
                "created_at": record.created_at,
            }
            for record in records
        ],
    }


@router.get("/messages/{message_id}/suggestion")
async def get_private_suggestion(
    message_id: str,
    db: AsyncSession = Depends(get_db),
    current_user=Depends(get_current_user),
):
    await require_analysis_enabled(db, current_user.id)

    result = await db.execute(
        select(MessageAnalysis).where(
            MessageAnalysis.message_id == message_id,
            MessageAnalysis.user_id == current_user.id,
        )
    )
    record = result.scalar_one_or_none()

    if record is None:
        raise HTTPException(status_code=404, detail="Analysis not found")

    analysis = json.loads(record.tension_data)
    intervention = analysis.get("private_intervention")

    if intervention is None:
        raise HTTPException(
            status_code=404,
            detail="No intervention suggestion is available",
        )

    return {
        "message_id": message_id,
        "intervention": intervention,
        "visibility": "private",
    }


class RewriteRequest(BaseModel):
    text: str = Field(min_length=1, max_length=2000)
    tone: str = Field(default="calm", pattern="^(calm|professional|empathetic)$")


@router.post("/rewrite")
async def rewrite_private_draft(
    request: RewriteRequest,
    db: AsyncSession = Depends(get_db),
    current_user=Depends(get_current_user),
):
    await require_analysis_enabled(db, current_user.id)

    try:
        rewritten_text = await run_in_threadpool(
            rewrite_message,
            request.text,
            request.tone,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))
    except Exception:
        raise HTTPException(
            status_code=503,
            detail="The local rewriting model is unavailable. Please try again.",
        )

    return {
        "rewritten_text": rewritten_text,
        "tone": request.tone,
        "visibility": "private",
        "sent_to_conversation": False,
    }
