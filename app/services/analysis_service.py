import json
import logging
from datetime import datetime, timedelta, timezone
from fastapi.concurrency import run_in_threadpool
from sqlalchemy import select, delete, func, desc
from app.database import AsyncSessionLocal
from app.models import AnalysisPreference, ConversationMember, Message, MessageAnalysis
from app.ai.tension import estimate_tension
from app.ai.conversation_intelligence import analyze_conversation
from app.ai.deescalation import generate_private_suggestion

logger = logging.getLogger(__name__)


def _run_nlp(message_content: str):
    # Lightweight, in-process analysis avoids loading large transformer
    # weights into the 512 MiB API container and does not transmit messages.
    from app.ai.lightweight_nlp import get_analyzer
    return get_analyzer().analyze(message_content)


async def analyze_message(message_id: str, conversation_id: str, user_id: str, message_content: str):
    async with AsyncSessionLocal() as db:
        try:
            message_result = await db.execute(
                select(Message).where(
                    Message.id == message_id,
                    Message.conversation_id == conversation_id,
                    Message.sender_id == user_id,
                )
            )
            message = message_result.scalar_one_or_none()
            if message is None:
                return {"status": "skipped", "reason": "message_not_found"}

            preference_result = await db.execute(
                select(AnalysisPreference).where(AnalysisPreference.user_id == user_id)
            )
            preference = preference_result.scalar_one_or_none()
            if preference is None or not preference.analysis_enabled:
                return {"status": "skipped", "reason": "analysis_disabled"}

            member_result = await db.execute(
                select(ConversationMember.user_id).where(
                    ConversationMember.conversation_id == conversation_id
                )
            )
            member_ids = set(member_result.scalars().all())
            if not member_ids or user_id not in member_ids:
                return {"status": "skipped", "reason": "conversation_membership_missing"}

            enabled_result = await db.execute(
                select(AnalysisPreference.user_id).where(
                    AnalysisPreference.user_id.in_(member_ids),
                    AnalysisPreference.analysis_enabled.is_(True),
                )
            )
            enabled_member_ids = set(enabled_result.scalars().all())
            if enabled_member_ids != member_ids:
                return {
                    "status": "skipped",
                    "reason": "shared_analysis_requires_all_members_opt_in",
                }

            now = datetime.now(timezone.utc)
            await db.execute(delete(MessageAnalysis).where(MessageAnalysis.expires_at <= now))

            existing_result = await db.execute(
                select(MessageAnalysis).where(MessageAnalysis.message_id == message_id)
            )
            existing = existing_result.scalar_one_or_none()
            if existing is not None:
                existing_data = json.loads(existing.tension_data or "{}")
                if existing_data.get("analysis_scope") == "shared_conversation":
                    await db.commit()
                    return {"status": "skipped", "reason": "already_analyzed"}
                await db.delete(existing)
                await db.flush()

            history_result = await db.execute(
                select(MessageAnalysis)
                .join(Message, Message.id == MessageAnalysis.message_id)
                .where(
                    MessageAnalysis.conversation_id == conversation_id,
                    MessageAnalysis.tension_data.contains('"analysis_scope": "shared_conversation"'),
                    Message.created_at < message.created_at,
                )
                .order_by(desc(Message.created_at), desc(Message.id))
                .limit(6)
            )
            history_records = list(reversed(history_result.scalars().all()))
            history_scores = [record.tension_score for record in history_records]
            previous_tension = history_scores[-1] if history_scores else 0

            recent_count_result = await db.execute(
                select(func.count(Message.id)).where(
                    Message.conversation_id == conversation_id,
                    Message.created_at >= message.created_at - timedelta(minutes=10),
                    Message.created_at <= message.created_at,
                )
            )
            recent_message_count = recent_count_result.scalar_one() or 0

            # Read preceding messages for contextual inference. Their text is
            # inspected in memory only and is never stored in MessageAnalysis.
            context_messages_result = await db.execute(
                select(Message.sender_id, Message.content)
                .where(
                    Message.conversation_id == conversation_id,
                    Message.created_at < message.created_at,
                )
                .order_by(desc(Message.created_at), desc(Message.id))
                .limit(8)
            )
            context_messages = [
                {"sender_id": sender_id, "content": content}
                for sender_id, content in reversed(context_messages_result.all())
            ]

            result = await run_in_threadpool(_run_nlp, message_content)
            base_tension = estimate_tension(
                emotion_scores=result["emotion_scores"],
                toxicity_scores=result["toxicity_scores"],
                previous_tension=previous_tension,
                recent_message_count=recent_message_count,
            )
            context = analyze_conversation(
                current_score=base_tension["tension_score"],
                history=history_scores,
                message_text=message_content,
                history_messages=context_messages,
            )
            contextual_adjustment = int(context.get("contextual_adjustment", 0))
            final_score = max(0, min(100, base_tension["tension_score"] + contextual_adjustment))
            final_level = "high" if final_score >= 70 else "moderate" if final_score >= 40 else "low"
            if final_score != base_tension["tension_score"]:
                context = analyze_conversation(
                    current_score=final_score,
                    history=history_scores,
                    message_text=message_content,
                    history_messages=context_messages,
                )
            base_tension["tension_score"] = final_score
            base_tension["tension_level"] = final_level
            base_tension["contextual_adjustment"] = contextual_adjustment
            intervention = generate_private_suggestion(
                tension_score=final_score,
                tension_level=final_level,
                conversation_context=context,
                emotion_scores=result["emotion_scores"],
            )
            complete_tension = {
                **base_tension,
                "conversation_context": context,
                "private_intervention": intervention,
                "analysis_mode": result.get("models", {}).get("mode", "unknown"),
                "analysis_scope": "shared_conversation",
            }
            latest_members_result = await db.execute(
                select(AnalysisPreference).where(AnalysisPreference.user_id.in_(member_ids))
            )
            latest_preferences = latest_members_result.scalars().all()
            if (
                {item.user_id for item in latest_preferences} != member_ids
                or any(not item.analysis_enabled for item in latest_preferences)
            ):
                await db.rollback()
                return {
                    "status": "skipped",
                    "reason": "shared_analysis_requires_all_members_opt_in",
                }
            retention_days = min(
                max(1, min(int(item.retention_days), 365))
                for item in latest_preferences
            )
            db.add(MessageAnalysis(message_id=message_id, conversation_id=conversation_id, user_id=user_id, emotion_data=json.dumps(result["emotion_scores"]), toxicity_data=json.dumps(result["toxicity_scores"]), tension_data=json.dumps(complete_tension), tension_score=base_tension["tension_score"], tension_level=base_tension["tension_level"], expires_at=now + timedelta(days=retention_days)))
            await db.commit()
            return {"status": "analyzed", "tension_score": base_tension["tension_score"], "tension_level": base_tension["tension_level"], "conversation_trend": context["trend"], "suggestion_available": intervention["suggestion_available"]}
        except Exception:
            await db.rollback()
            logger.exception("Background conversation analysis failed")
            return {"status": "failed", "reason": "analysis_error"}
