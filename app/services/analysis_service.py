import json
import logging
import os
from datetime import datetime, timedelta, timezone
from fastapi.concurrency import run_in_threadpool
from sqlalchemy import select, delete, func, desc
from app.database import AsyncSessionLocal
from app.models import AnalysisPreference, Message, MessageAnalysis
from app.ai.tension import estimate_tension
from app.ai.conversation_intelligence import analyze_conversation
from app.ai.deescalation import generate_private_suggestion

logger = logging.getLogger(__name__)

def _run_nlp(message_content: str):
    # Import the heavyweight ML stack only when explicitly enabled.
    from app.ai.nlp import get_analyzer
    return get_analyzer().analyze(message_content)

async def analyze_message(message_id: str, conversation_id: str, user_id: str, message_content: str):
    async with AsyncSessionLocal() as db:
        try:
            message_result = await db.execute(select(Message).where(Message.id == message_id, Message.conversation_id == conversation_id, Message.sender_id == user_id))
            if message_result.scalar_one_or_none() is None:
                return {"status": "skipped", "reason": "message_not_found"}
            preference_result = await db.execute(select(AnalysisPreference).where(AnalysisPreference.user_id == user_id))
            preference = preference_result.scalar_one_or_none()
            if preference is None or not preference.analysis_enabled:
                return {"status": "skipped", "reason": "analysis_disabled"}
            # The hosted API runs on a 512 MiB instance. Loading two local
            # transformer models in this process can OOM-kill the API and break
            # unrelated features such as DMs. Keep local NLP off unless the
            # deployment is provisioned for it explicitly.
            if os.getenv("EUNOIA_LOCAL_NLP_ENABLED", "false").strip().lower() not in {"1", "true", "yes"}:
                return {"status": "skipped", "reason": "local_nlp_unavailable_on_current_host"}
            now = datetime.now(timezone.utc)
            await db.execute(delete(MessageAnalysis).where(MessageAnalysis.user_id == user_id, MessageAnalysis.expires_at <= now))
            existing_result = await db.execute(select(MessageAnalysis).where(MessageAnalysis.message_id == message_id, MessageAnalysis.user_id == user_id))
            if existing_result.scalar_one_or_none() is not None:
                await db.commit()
                return {"status": "skipped", "reason": "already_analyzed"}
            history_result = await db.execute(select(MessageAnalysis).where(MessageAnalysis.conversation_id == conversation_id, MessageAnalysis.user_id == user_id).order_by(desc(MessageAnalysis.created_at)).limit(6))
            history_records = list(reversed(history_result.scalars().all()))
            history_scores = [record.tension_score for record in history_records]
            previous_tension = history_scores[-1] if history_scores else 0
            recent_count_result = await db.execute(select(func.count(Message.id)).where(Message.conversation_id == conversation_id, Message.created_at >= now - timedelta(minutes=10)))
            recent_message_count = recent_count_result.scalar_one() or 0
            result = await run_in_threadpool(_run_nlp, message_content)
            base_tension = estimate_tension(emotion_scores=result["emotion_scores"], toxicity_scores=result["toxicity_scores"], previous_tension=previous_tension, recent_message_count=recent_message_count)
            context = analyze_conversation(current_score=base_tension["tension_score"], history=history_scores, message_text=message_content)
            intervention = generate_private_suggestion(tension_score=base_tension["tension_score"], tension_level=base_tension["tension_level"], conversation_context=context, emotion_scores=result["emotion_scores"])
            complete_tension = {**base_tension, "conversation_context": context, "private_intervention": intervention}
            latest_result = await db.execute(select(AnalysisPreference).where(AnalysisPreference.user_id == user_id))
            latest = latest_result.scalar_one_or_none()
            if latest is None or not latest.analysis_enabled:
                await db.rollback()
                return {"status": "skipped", "reason": "analysis_disabled"}
            retention_days = max(1, min(int(latest.retention_days), 365))
            db.add(MessageAnalysis(message_id=message_id, conversation_id=conversation_id, user_id=user_id, emotion_data=json.dumps(result["emotion_scores"]), toxicity_data=json.dumps(result["toxicity_scores"]), tension_data=json.dumps(complete_tension), tension_score=base_tension["tension_score"], tension_level=base_tension["tension_level"], expires_at=now + timedelta(days=retention_days)))
            await db.commit()
            return {"status": "analyzed", "tension_score": base_tension["tension_score"], "tension_level": base_tension["tension_level"], "conversation_trend": context["trend"], "suggestion_available": intervention["suggestion_available"]}
        except Exception:
            await db.rollback()
            logger.exception("Background conversation analysis failed")
            return {"status": "failed", "reason": "analysis_error"}
