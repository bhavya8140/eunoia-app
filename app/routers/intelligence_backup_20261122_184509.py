import json

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import select, desc
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models import MessageAnalysis
from app.routers.auth import get_current_user

router = APIRouter(prefix="/intelligence", tags=["Conversation Intelligence"])


@router.get("/conversations/{conversation_id}/history")
async def get_intelligence_history(
    conversation_id: str,
    limit: int = 20,
    db: AsyncSession = Depends(get_db),
    current_user=Depends(get_current_user),
):
    limit = max(1, min(limit, 50))

    result = await db.execute(
        select(MessageAnalysis)
        .where(
            MessageAnalysis.conversation_id == conversation_id,
            MessageAnalysis.user_id == current_user.id,
        )
        .order_by(desc(MessageAnalysis.created_at))
        .limit(limit)
    )

    records = result.scalars().all()

    return {
        "conversation_id": conversation_id,
        "records": [
            {
                "message_id": record.message_id,
                "tension_score": record.tension_score,
                "tension_level": record.tension_level,
                "analysis": json.loads(record.tension_data),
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
