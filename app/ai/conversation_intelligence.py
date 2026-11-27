from statistics import mean


def analyze_conversation(current_score: int, history: list, message_text: str):
    """
    Analyse the current tension score against this user's recent
    opted-in analysis history. Message text is inspected in memory only.
    It is never stored by this function.
    """
    scores = [
        max(0, min(100, int(item)))
        for item in history
        if isinstance(item, (int, float))
    ][-6:]

    current_score = max(0, min(100, int(current_score)))

    if not scores:
        trend = "insufficient_history"
        change = 0
    else:
        previous_average = mean(scores[-3:])
        change = round(current_score - previous_average)

        if change >= 10:
            trend = "rising"
        elif change <= -10:
            trend = "falling"
        else:
            trend = "stable"

    text = (message_text or "").lower()

    repair_phrases = [
        "i'm sorry", "i am sorry", "my mistake",
        "i understand", "let me clarify",
        "you are right", "you're right",
        "let's resolve", "lets resolve",
        "can we start again", "i didn't mean",
        "i did not mean", "thank you for explaining",
        "i appreciate", "let's work this out"
    ]

    repair_detected = any(phrase in text for phrase in repair_phrases)

    repeated_high = (
        len(scores) >= 2
        and sum(score >= 60 for score in scores[-3:]) >= 2
    )

    escalation = (
        (trend == "rising" and current_score >= 40)
        or (repeated_high and current_score >= 60)
    )

    if repair_detected:
        explanation = "A possible attempt to clarify, apologise, or resolve the disagreement was detected."
    elif escalation:
        explanation = "Recent tension signals suggest that the conversation may be escalating."
    elif trend == "falling":
        explanation = "Recent tension signals are decreasing."
    elif trend == "stable":
        explanation = "Recent tension signals are relatively stable."
    else:
        explanation = "There is not enough recent history to establish a conversation trend."

    return {
        "trend": trend,
        "trend_change": change,
        "repair_attempt_detected": repair_detected,
        "possible_escalation": escalation,
        "history_messages_used": len(scores),
        "explanation": explanation
    }
