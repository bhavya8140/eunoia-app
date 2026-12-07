from app.ai.conversation_intelligence import analyze_conversation
from app.ai.deescalation import generate_private_suggestion


def test_rising_tension():
    result = analyze_conversation(
        current_score=75,
        history=[30, 40, 55],
        message_text="I disagree with this decision."
    )
    assert result["trend"] == "rising"
    assert result["possible_escalation"] is True


def test_falling_tension():
    result = analyze_conversation(
        current_score=25,
        history=[75, 65, 55],
        message_text="Let's discuss this calmly."
    )
    assert result["trend"] == "falling"


def test_repair_detection():
    result = analyze_conversation(
        current_score=65,
        history=[50, 60],
        message_text="I'm sorry, let me clarify."
    )
    assert result["repair_attempt_detected"] is True


def test_no_history():
    result = analyze_conversation(
        current_score=30,
        history=[],
        message_text="Hello."
    )
    assert result["trend"] == "insufficient_history"


def test_private_suggestion():
    context = {
        "possible_escalation": True,
        "repair_attempt_detected": False,
        "trend": "rising"
    }

    result = generate_private_suggestion(
        tension_score=75,
        tension_level="high",
        conversation_context=context,
        emotion_scores={"anger": 0.8}
    )

    assert result["suggestion_available"] is True
    assert result["visibility"] == "private"
    assert result["requires_approval_to_share"] is True


def test_no_suggestion_for_low_tension():
    result = generate_private_suggestion(
        tension_score=15,
        tension_level="low",
        conversation_context={
            "possible_escalation": False,
            "repair_attempt_detected": False
        },
        emotion_scores={"joy": 0.8}
    )

    assert result["suggestion_available"] is False


def test_recent_conflict_changes_context_for_dismissive_reply():
    result = analyze_conversation(
        current_score=22,
        history=[18, 20],
        message_text="Whatever, I already told you.",
        history_messages=[
            {"sender_id": "a", "content": "You are being completely useless."},
            {"sender_id": "b", "content": "I am trying to explain the issue."},
        ],
    )
    assert result["contextual_adjustment"] > 0
    assert result["recent_conflict_messages"] == 1


def test_repair_after_recent_conflict_reduces_contextual_tension():
    result = analyze_conversation(
        current_score=55,
        history=[48, 55],
        message_text="I'm sorry, I understand your concern.",
        history_messages=[
            {"sender_id": "a", "content": "You never listen to me."},
        ],
    )
    assert result["repair_attempt_detected"] is True
    assert result["contextual_adjustment"] < 0


def test_neutral_message_is_not_escalated_by_unrelated_context():
    result = analyze_conversation(
        current_score=5,
        history=[],
        message_text="The meeting starts at ten.",
        history_messages=[
            {"sender_id": "a", "content": "You are an idiot."},
        ],
    )
    assert result["contextual_adjustment"] == 0


def test_conflict_reply_uses_recent_context():
    result = analyze_conversation(
        current_score=30,
        history=[20, 25],
        message_text="You never listen to what I am saying.",
        history_messages=[
            {"sender_id": "a", "content": "You are being useless."},
            {"sender_id": "b", "content": "I am trying to explain the issue."},
        ],
    )
    assert result["contextual_adjustment"] > 0
    assert "conflict_reply_after_conflict" in result["contextual_signals"]
