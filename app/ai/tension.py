"""Calibrated conversational tension scoring from bounded NLP signals."""


NEGATIVE_EMOTIONS = {
    "anger", "annoyance", "disapproval", "disgust",
    "sadness", "nervousness", "fear", "disappointment",
}

ESCALATION_EMOTIONS = {
    "anger", "annoyance", "disapproval", "disgust",
}


def _unit_score(value):
    try:
        return max(0.0, min(1.0, float(value)))
    except (TypeError, ValueError):
        return 0.0


def estimate_tension(
    emotion_scores,
    toxicity_scores,
    previous_tension=0,
    recent_message_count=0,
):
    """
    Estimate conversational tension on a 0–100 scale.

    Direct toxicity receives the strongest weight. Negative emotion and
    escalation emotion refine the estimate without allowing message volume
    or unrelated earlier tension to inflate a neutral message.
    """
    if not isinstance(emotion_scores, dict):
        raise ValueError("emotion_scores must be a dictionary.")
    if not isinstance(toxicity_scores, dict):
        raise ValueError("toxicity_scores must be a dictionary.")

    negative_emotion = max(
        (_unit_score(emotion_scores.get(label, 0.0)) for label in NEGATIVE_EMOTIONS),
        default=0.0,
    )
    anger_signal = max(
        (_unit_score(emotion_scores.get(label, 0.0)) for label in ESCALATION_EMOTIONS),
        default=0.0,
    )
    toxicity = max(
        (_unit_score(value) for value in toxicity_scores.values()),
        default=0.0,
    )

    # Prioritize harmful language while retaining emotional and anger cues.
    base_score = (
        0.55 * toxicity
        + 0.30 * negative_emotion
        + 0.15 * anger_signal
    )

    # Conversation history can refine an already meaningful signal, but it
    # cannot turn a neutral message into a high-tension one on its own.
    context_adjustment = 0.0
    if base_score >= 0.15 and previous_tension >= 70:
        context_adjustment += 0.05
    if base_score >= 0.15 and recent_message_count >= 8:
        context_adjustment += 0.02

    final_score = min(
        100,
        max(0, round((base_score + context_adjustment) * 100)),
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
            "insult": round(_unit_score(toxicity_scores.get("insult", 0.0)), 4),
            "threat": round(_unit_score(toxicity_scores.get("threat", 0.0)), 4),
            "identity_attack": round(_unit_score(toxicity_scores.get("identity_attack", 0.0)), 4),
            "obscene": round(_unit_score(toxicity_scores.get("obscene", 0.0)), 4),
            "previous_tension": previous_tension,
            "recent_message_count": recent_message_count,
        },
    }
