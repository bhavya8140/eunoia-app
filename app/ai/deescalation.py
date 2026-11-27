def generate_private_suggestion(
    tension_score: int,
    tension_level: str,
    conversation_context: dict,
    emotion_scores: dict
):
    """Generate an optional private de-escalation suggestion."""

    if conversation_context.get("repair_attempt_detected"):
        return {
            "suggestion_available": False,
            "suggestion": None,
            "reason": "A possible repair attempt was detected.",
            "visibility": "private",
            "requires_approval_to_share": True
        }

    emotions = emotion_scores or {}

    anger = max(
        float(emotions.get("anger", 0)),
        float(emotions.get("annoyance", 0)),
        float(emotions.get("disapproval", 0))
    )

    sadness = max(
        float(emotions.get("sadness", 0)),
        float(emotions.get("disappointment", 0))
    )

    fear = max(
        float(emotions.get("fear", 0)),
        float(emotions.get("nervousness", 0))
    )

    strong_emotion = max(anger, sadness, fear) >= 0.45

    if (
        tension_score < 40
        and not conversation_context.get("possible_escalation")
        and not strong_emotion
    ):
        return {
            "suggestion_available": False,
            "suggestion": None,
            "reason": "No intervention is currently suggested.",
            "visibility": "private",
            "requires_approval_to_share": True
        }

    if conversation_context.get("possible_escalation"):
        suggestion = (
            "The conversation may be becoming more tense. "
            "Consider pausing briefly, acknowledging the other person's "
            "concern, and addressing one issue at a time."
        )
        reason = "Increasing or repeatedly high tension signals."

    elif anger >= 0.45:
        suggestion = (
            "Your message may sound more confrontational than intended. "
            "Consider explaining the specific issue and what outcome "
            "you would like, without making personal judgments."
        )
        reason = "Strong anger-related emotion signals."

    elif sadness >= 0.45:
        suggestion = (
            "Consider explaining how the situation affected you "
            "and what support or change would help."
        )
        reason = "Strong sadness-related emotion signals."

    elif fear >= 0.45:
        suggestion = (
            "Consider asking for clarification and expressing "
            "what is making you uncomfortable."
        )
        reason = "Strong fear or nervousness signals."

    else:
        suggestion = (
            "Consider acknowledging the other person's perspective "
            "and asking a calm, specific question to clarify the issue."
        )
        reason = "Moderate or high tension estimate."

    return {
        "suggestion_available": True,
        "suggestion": suggestion,
        "reason": reason,
        "visibility": "private",
        "requires_approval_to_share": True
    }
