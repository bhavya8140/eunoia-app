from statistics import mean
import re

REPAIR_PHRASES = (
    "i'm sorry", "i am sorry", "my mistake", "i understand",
    "let me clarify", "you are right", "you're right",
    "let's resolve", "lets resolve", "can we start again",
    "i didn't mean", "i did not mean", "thank you for explaining",
    "i appreciate", "let's work this out", "i hear you",
)
CONFLICT_PATTERNS = (
    r"\b(?:idiot|stupid|moron|useless|pathetic|worthless|asshole|bitch)\b",
    r"\b(?:shut up|fuck you|piece of shit)\b",
    r"\b(?:hate you|can't stand you|cannot stand you)\b",
    r"\b(?:you always|you never|you still|again you)\b",
)
DISMISSIVE_PATTERNS = (
    r"\bwhatever\b", r"\bfine then\b", r"\bas i already said\b",
    r"\bi already told you\b", r"\bhow many times\b",
    r"\bthat's not what i said\b", r"\bthat is not what i said\b",
    r"\byou are not listening\b", r"\byou're not listening\b",
)


def _content(item):
    if isinstance(item, str):
        return item
    if isinstance(item, dict):
        return str(item.get("content") or "")
    return ""


def _matches(patterns, text):
    return any(re.search(pattern, text, flags=re.IGNORECASE) for pattern in patterns)


def analyze_conversation(
    current_score: int,
    history: list,
    message_text: str,
    history_messages: list | None = None,
):
    """Use recent private scores and preceding messages for contextual inference.

    Supplied message text is inspected in memory only; callers must not persist it
    in analysis records.
    """
    scores = [
        max(0, min(100, int(item)))
        for item in history
        if isinstance(item, (int, float))
    ][-6:]
    current_score = max(0, min(100, int(current_score)))

    if not scores:
        trend, change = "insufficient_history", 0
    else:
        change = round(current_score - mean(scores[-3:]))
        trend = "rising" if change >= 10 else "falling" if change <= -10 else "stable"

    text = (message_text or "").lower()
    recent_texts = [_content(item).lower() for item in (history_messages or [])[-8:]]
    repair_detected = any(phrase in text for phrase in REPAIR_PHRASES)

    recent_conflict_count = sum(
        1 for previous in recent_texts if _matches(CONFLICT_PATTERNS, previous)
    )
    current_conflict = _matches(CONFLICT_PATTERNS, text)
    current_dismissive = _matches(DISMISSIVE_PATTERNS, text)

    # Bounded context adjustment: context can refine an ambiguous reply but
    # cannot turn an unrelated neutral message into a high-tension message.
    contextual_adjustment = 0
    contextual_signals = []
    if recent_conflict_count >= 2 and (current_conflict or current_dismissive):
        contextual_adjustment += 8
        contextual_signals.append("repeated_recent_conflict")
    elif recent_conflict_count >= 1 and current_conflict:
        contextual_adjustment += 5
        contextual_signals.append("conflict_reply_after_conflict")
    elif recent_conflict_count >= 1 and current_dismissive:
        contextual_adjustment += 5
        contextual_signals.append("dismissive_reply_after_conflict")

    if repair_detected and recent_conflict_count:
        contextual_adjustment -= 6
        contextual_signals.append("repair_after_conflict")
    contextual_adjustment = max(-8, min(10, contextual_adjustment))

    repeated_high = (
        len(scores) >= 2 and sum(score >= 60 for score in scores[-3:]) >= 2
    )
    escalation = (
        (trend == "rising" and current_score >= 40)
        or (repeated_high and current_score >= 60)
        or (recent_conflict_count >= 2 and (current_conflict or current_dismissive))
    )

    if repair_detected:
        explanation = "A possible attempt to clarify, apologise, or resolve the disagreement was detected."
    elif recent_conflict_count and current_dismissive:
        explanation = "The latest reply follows recent conflict and contains dismissive or frustrated wording."
    elif recent_conflict_count >= 2 and current_conflict:
        explanation = "Several recent messages contain conflict signals, and the current message continues that pattern."
    elif escalation:
        explanation = "Recent tension signals suggest that the conversation may be escalating."
    elif trend == "falling":
        explanation = "Recent tension signals are decreasing."
    elif trend == "stable":
        explanation = "Recent tension signals are relatively stable."
    elif recent_conflict_count:
        explanation = "Recent messages contain conflict signals; the current message is assessed in that context."
    else:
        explanation = "There is not enough recent history to establish a conversation trend."

    return {
        "trend": trend,
        "trend_change": change,
        "repair_attempt_detected": repair_detected,
        "possible_escalation": escalation,
        "history_messages_used": len(scores),
        "recent_context_messages_used": len(recent_texts),
        "recent_conflict_messages": recent_conflict_count,
        "contextual_adjustment": contextual_adjustment,
        "contextual_signals": contextual_signals,
        "explanation": explanation,
    }
