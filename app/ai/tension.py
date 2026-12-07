NEGATIVE_EMOTIONS = {
    "anger", "annoyance", "disapproval", "disgust",
    "sadness", "nervousness", "fear", "disappointment"
}

ESCALATION_EMOTIONS = {
    "anger", "annoyance", "disapproval", "disgust"
}


def estimate_tension(
    emotion_scores,
    toxicity_scores,
    previous_tension=0,
    recent_message_count=0
):
    """
    Estimate conversational tension from pretrained NLP model outputs
    and the user's recent conversation history.

    Returns a score from 0 to 100.
    """

    if not isinstance(emotion_scores, dict):
        raise ValueError("emotion_scores must be a dictionary.")

    if not isinstance(toxicity_scores, dict):
        raise ValueError("toxicity_scores must be a dictionary.")

    negative_emotion = max(
        (float(emotion_scores.get(label, 0.0))
         for label in NEGATIVE_EMOTIONS),
        default=0.0
    )

    anger_signal = max(
        (float(emotion_scores.get(label, 0.0))
         for label in ESCALATION_EMOTIONS),
        default=0.0
    )

    toxicity = max(
        (float(value) for value in toxicity_scores.values()),
        default=0.0
    )

    # Weighted combination of model signals.
    base_score = (
        0.45 * toxicity +
        0.35 * negative_emotion +
        0.20 * anger_signal
    )

    # Recent escalation contributes a limited contextual adjustment.
    context_adjustment = 0.0

    if previous_tension >= 60:
        context_adjustment += 0.10

    if recent_message_count >= 5:
        context_adjustment += 0.05

    final_score = min(
        100,
        max(0, round((base_score + context_adjustment) * 100))
    )

    if final_score >= 70:
        level = "high"
    elif final_score >= 40:
        level = "moderate"
    else:
        level = "low"

    return {
        "tension_score": final_score,
        "tension_level": level,
        "signals": {
            "toxicity": round(toxicity, 4),
            "negative_emotion": round(negative_emotion, 4),
            "anger_signal": round(anger_signal, 4),
            "previous_tension": previous_tension,
            "recent_message_count": recent_message_count
        }
    }
