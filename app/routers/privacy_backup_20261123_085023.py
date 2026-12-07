import json

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import select, delete
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models import AnalysisPreference, MessageAnalysis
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

    # Turning analysis off also deletes this user's stored insights.
    if not data.analysis_enabled:
        await db.execute(
            delete(MessageAnalysis).where(
                MessageAnalysis.user_id == current_user.id
            )
        )

    await db.commit()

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
