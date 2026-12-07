from app.ai.lightweight_nlp import LightweightNLPAnalyzer
from app.ai.tension import estimate_tension


analyzer = LightweightNLPAnalyzer()


def _score(message):
    result = analyzer.analyze(message)
    return estimate_tension(
        emotion_scores=result["emotion_scores"],
        toxicity_scores=result["toxicity_scores"],
    )["tension_score"]


def test_direct_personal_insult_produces_high_tension():
    assert _score("You are a fucking idiot") >= 60


def test_direct_profanity_is_not_scored_as_zero():
    assert _score("Fuck you") >= 50


def test_repeated_abusive_language_increases_tension():
    assert _score("You stupid idiot, you useless moron") >= 70


def test_plain_neutral_message_stays_low():
    assert _score("Can we discuss the meeting agenda?") <= 5


def test_negated_insult_is_not_treated_as_an_attack():
    result = analyzer.analyze("You are not stupid")
    assert result["toxicity_scores"]["insult"] == 0


def test_direct_insult_reaches_high_tension():
    assert _score("You are a fucking idiot") >= 70


def test_repeated_abuse_reaches_high_tension():
    assert _score("You stupid idiot, you useless moron") >= 70


def test_neutral_message_is_not_inflated_by_old_tension_or_volume():
    result = analyzer.analyze("The meeting starts at ten.")
    score = estimate_tension(
        emotion_scores=result["emotion_scores"],
        toxicity_scores=result["toxicity_scores"],
        previous_tension=95,
        recent_message_count=20,
    )["tension_score"]
    assert score <= 5
