"""Lightweight, privacy-preserving lexical analysis for constrained deployments.

This is an explicitly labelled rule-based fallback, not a replacement for
the pretrained RoBERTa classifiers. It keeps inference in-process, requires
no model downloads, and never sends message text to an external provider.
"""
import re

_WORD_RE = re.compile(r"[a-z']+")

EMOTION_TERMS = {
    "anger": {"angry", "furious", "rage", "mad", "pissed", "hate", "outraged"},
    "annoyance": {"annoyed", "irritated", "frustrated", "fed", "upset", "sick"},
    "disapproval": {"wrong", "unacceptable", "ridiculous", "disagree", "disrespectful"},
    "disgust": {"disgusting", "gross", "repulsive", "awful"},
    "sadness": {"sad", "hurt", "cry", "lonely", "miserable", "heartbroken"},
    "nervousness": {"nervous", "anxious", "worried", "uncertain", "overwhelmed"},
    "fear": {"scared", "afraid", "terrified", "fearful", "unsafe"},
    "disappointment": {"disappointed", "letdown", "failed", "failure"},
    "joy": {"happy", "glad", "excited", "wonderful", "great", "love"},
    "gratitude": {"thanks", "thankful", "grateful", "appreciate"},
    "approval": {"agree", "good", "well", "fair", "reasonable"},
    "relief": {"relieved", "better", "sorted", "resolved"},
}

INSULT_TERMS = {
    "idiot", "stupid", "dumb", "useless", "pathetic", "moron",
    "loser", "fool", "incompetent", "worthless", "lazy"
}
THREAT_TERMS = {
    "kill", "hurt", "attack", "destroy", "beat", "threaten",
    "murder", "harm"
}
OBSCENE_TERMS = {
    "fuck", "fucking", "shit", "bitch", "asshole", "bastard", "damn"
}
IDENTITY_ATTACK_TERMS = {
    "racist", "sexist", "homophobic", "xenophobic"
}
NEGATORS = {"not", "never", "no", "isnt", "aren't", "wasnt", "wasn't", "dont", "don't", "hardly"}
INTENSIFIERS = {"very", "extremely", "really", "so", "absolutely", "completely"}


def _matches(tokens, terms):
    return [i for i, token in enumerate(tokens) if token in terms]


def _negated(tokens, index):
    return any(token in NEGATORS for token in tokens[max(0, index - 3):index])


def _signal_score(tokens, terms):
    positions = [i for i in _matches(tokens, terms) if not _negated(tokens, i)]
    if not positions:
        return 0.0
    score = 0.28 + 0.20 * min(len(positions) - 1, 2)
    if any(i > 0 and tokens[i - 1] in INTENSIFIERS for i in positions):
        score += 0.12
    return round(min(score, 0.88), 4)


class LightweightNLPAnalyzer:
    def analyze(self, text):
        if not isinstance(text, str) or not text.strip():
            raise ValueError("Message cannot be empty.")
        if len(text) > 10000:
            raise ValueError("Message is too long.")

        tokens = _WORD_RE.findall(text.lower())
        if not tokens:
            tokens = []

        emotion_scores = {
            label: _signal_score(tokens, terms)
            for label, terms in EMOTION_TERMS.items()
        }
        toxicity = _signal_score(tokens, {"toxic", "abusive", "harass", "threatening"})
        insult = _signal_score(tokens, INSULT_TERMS)
        threat = _signal_score(tokens, THREAT_TERMS)
        obscene = _signal_score(tokens, OBSCENE_TERMS)
        identity_attack = _signal_score(tokens, IDENTITY_ATTACK_TERMS)
        toxicity_scores = {
            "toxicity": max(toxicity, insult, threat, obscene, identity_attack),
            "toxic": max(toxicity, insult, threat, obscene, identity_attack),
            "severe_toxicity": max(threat, identity_attack) * 0.85,
            "insult": insult,
            "threat": threat,
            "identity_attack": identity_attack,
            "obscene": obscene,
            "sexual_explicit": 0.0,
        }
        top_emotions = sorted(emotion_scores.items(), key=lambda item: item[1], reverse=True)[:5]
        top_toxicity = sorted(toxicity_scores.items(), key=lambda item: item[1], reverse=True)[:5]
        toxicity_value = max(toxicity_scores.values(), default=0.0)
        return {
            "emotion_scores": emotion_scores,
            "toxicity_scores": toxicity_scores,
            "top_emotions": [{"label": label, "score": round(score, 4)} for label, score in top_emotions],
            "top_toxicity": [{"label": label, "score": round(score, 4)} for label, score in top_toxicity],
            "toxicity": round(toxicity_value, 4),
            "models": {
                "emotion": "eunoia-lightweight-lexicon-v1",
                "toxicity": "eunoia-lightweight-lexicon-v1",
                "mode": "rule_based_fallback",
            },
        }


_analyzer = LightweightNLPAnalyzer()


def get_analyzer():
    return _analyzer


def analyze_text(text):
    return _analyzer.analyze(text)
