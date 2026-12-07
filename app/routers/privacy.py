import json

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import select, delete
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models import AnalysisPreference, ConversationMember, MessageAnalysis
from app.routers.auth import get_current_user

router = APIRouter(prefix="/privacy", tags=["Privacy"])


class AnalysisPreferenceUpdate(BaseModel):
    analysis_enabled: bool
    retention_days: int = Field(default=30, ge=1, le=365)


@router.get("/preferences")
async def get_preferences(
    db: AsyncSession = Depends(get_db),
    current_user=Depends(get_current_user),
):
    result = await db.execute(
        select(AnalysisPreference).where(
            AnalysisPreference.user_id == current_user.id
        )
    )
    preference = result.scalar_one_or_none()

    if preference is None:
        return {
            "analysis_enabled": False,
            "retention_days": 30,
        }

    return {
        "analysis_enabled": preference.analysis_enabled,
        "retention_days": preference.retention_days,
    }


@router.put("/preferences")
async def update_preferences(
    data: AnalysisPreferenceUpdate,
    db: AsyncSession = Depends(get_db),
    current_user=Depends(get_current_user),
):
    result = await db.execute(
        select(AnalysisPreference).where(
            AnalysisPreference.user_id == current_user.id
        )
    )
    preference = result.scalar_one_or_none()

    if preference is None:
        preference = AnalysisPreference(
            user_id=current_user.id,
            analysis_enabled=data.analysis_enabled,
            retention_days=data.retention_days,
        )
        db.add(preference)
    else:
        preference.analysis_enabled = data.analysis_enabled
        preference.retention_days = data.retention_days

    # Turning AI off stops future analysis but preserves existing
    # insights so they are available when the user enables AI again.
    await db.commit()

    # All connected members must refresh their shared panel when consent
    # changes. Otherwise one participant can keep seeing stale "waiting"
    # state while another already sees shared insights.
    member_conversations = await db.execute(
        select(ConversationMember.conversation_id).where(
            ConversationMember.user_id == current_user.id
        )
    )
    conversation_ids = set(member_conversations.scalars().all())
    if conversation_ids:
        from app.routers.messages import manager
        for conversation_id in conversation_ids:
            await manager.broadcast(
                conversation_id,
                {
                    "type": "analysis_ready",
                    "visibility": "shared",
                    "reason": "privacy_preference_changed",
                    "user_id": current_user.id,
                },
            )

    return {
        "message": "Privacy preferences updated",
        "analysis_enabled": preference.analysis_enabled,
        "retention_days": preference.retention_days,
    }


@router.get("/insights/{message_id}")
async def get_message_insights(
    message_id: str,
    db: AsyncSession = Depends(get_db),
    current_user=Depends(get_current_user),
):
    preference_result = await db.execute(
        select(AnalysisPreference).where(
            AnalysisPreference.user_id == current_user.id
        )
    )
    preference = preference_result.scalar_one_or_none()

    if preference is None or not preference.analysis_enabled:
        raise HTTPException(
            status_code=403,
            detail="AI analysis is disabled in your privacy settings.",
        )

    result = await db.execute(
        select(MessageAnalysis).where(
            MessageAnalysis.message_id == message_id,
            MessageAnalysis.user_id == current_user.id,
        )
    )
    analysis = result.scalar_one_or_none()

    if analysis is None:
        raise HTTPException(
            status_code=404,
            detail="No analysis found for this message",
        )

    return {
        "message_id": analysis.message_id,
        "emotion_scores": json.loads(analysis.emotion_data),
        "toxicity_scores": json.loads(analysis.toxicity_data),
        "tension": json.loads(analysis.tension_data),
        "created_at": analysis.created_at,
        "expires_at": analysis.expires_at,
    }


@router.delete("/insights/{message_id}")
async def delete_message_insights(
    message_id: str,
    db: AsyncSession = Depends(get_db),
    current_user=Depends(get_current_user),
):
    result = await db.execute(
        delete(MessageAnalysis).where(
            MessageAnalysis.message_id == message_id,
            MessageAnalysis.user_id == current_user.id,
        )
    )
    await db.commit()

    if result.rowcount == 0:
        raise HTTPException(status_code=404, detail="Analysis not found")

    return {"message": "Analysis deleted"}
