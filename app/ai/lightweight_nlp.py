"""Lightweight, privacy-preserving NLP fallback for constrained deployments.

This rule-based analyzer is intentionally labelled as a fallback. It uses
phrase-aware lexical signals and calibrated scores so obvious insults,
profanity and threats are not reduced to near-zero tension values.
"""
import re

_WORD_RE = re.compile(r"[a-z']+")
PHRASE_PATTERNS = {
    "insult": (r"\bshut\s+up\b", r"\bpiece\s+of\s+shit\b", r"\bson\s+of\s+a\s+bitch\b"),
    "threat": (r"\bi(?:'| a)m\s+going\s+to\s+(?:hurt|kill|beat)\s+you\b",),
}

EMOTION_TERMS = {
    "anger": {"angry", "furious", "rage", "raging", "mad", "pissed", "hate", "hateful", "enraged", "fucking", "fuck", "shit", "wtf"},
    "annoyance": {"annoyed", "irritated", "frustrated", "fed", "upset", "sick", "infuriating", "annoying", "irritating"},
    "disapproval": {"wrong", "unacceptable", "ridiculous", "disagree", "disrespectful", "disgusting", "idiotic", "stupid"},
    "disgust": {"disgusting", "gross", "repulsive", "awful", "vile"},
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
    "idiot", "idiots", "stupid", "stupidity", "dumb", "dumbass", "dumbasses",
    "useless", "pathetic", "moron", "morons", "loser", "losers", "fool",
    "fools", "incompetent", "worthless", "lazy", "jerk", "clown", "trash",
    "brainless", "imbecile", "bastard", "bitch", "asshole", "assholes",
    "fuckwit", "prick", "scumbag", "disgrace",
}
THREAT_TERMS = {
    "kill", "hurt", "attack", "destroy", "beat", "threaten", "murder",
    "harm", "punch", "stab", "shoot",
}
OBSCENE_TERMS = {
    "fuck", "fucking", "fucked", "fucker", "fuckers", "shit", "shitty",
    "bullshit", "bitch", "bitches", "asshole", "assholes", "bastard",
    "damn", "dammit", "crap", "wtf", "stfu",
}
IDENTITY_ATTACK_TERMS = {
    "racist", "sexist", "homophobic", "xenophobic",
}
ANGER_TERMS = {
    "angry", "furious", "rage", "raging", "mad", "pissed", "hate",
    "hateful", "enraged", "annoying", "infuriating", "frustrated",
    "irritated", "fucking", "fuck", "shit", "wtf",
}
NEGATORS = {"not", "never", "no", "isnt", "aren't", "wasnt", "wasn't", "dont", "don't", "hardly"}
INTENSIFIERS = {"very", "extremely", "really", "so", "absolutely", "completely", "fucking"}
TARGET_PRONOUNS = {"you", "your", "ur"}


def _matches(tokens, terms):
    return [i for i, token in enumerate(tokens) if token in terms]


def _negated(tokens, index):
    return any(token in NEGATORS for token in tokens[max(0, index - 3):index])


def _signal_score(tokens, terms, base=0.58, repeat=0.10, maximum=0.94):
    positions = [i for i in _matches(tokens, terms) if not _negated(tokens, i)]
    if not positions:
        return 0.0
    score = base + repeat * min(len(positions) - 1, 2)
    if any(i > 0 and tokens[i - 1] in INTENSIFIERS for i in positions):
        score += 0.10
    return round(min(score, maximum), 4)


def _directed_at_person(tokens, positions):
    return any(
        any(token in TARGET_PRONOUNS for token in tokens[max(0, i - 3):min(len(tokens), i + 3)])
        for i in positions
    )


class LightweightNLPAnalyzer:
    def analyze(self, text):
        if not isinstance(text, str) or not text.strip():
            raise ValueError("Message cannot be empty.")
        if len(text) > 10000:
            raise ValueError("Message is too long.")

        normalized = text.lower()
        tokens = _WORD_RE.findall(normalized)

        emotion_scores = {
            label: _signal_score(tokens, terms, base=0.54, repeat=0.08, maximum=0.88)
            for label, terms in EMOTION_TERMS.items()
        }

        insult_positions = [i for i in _matches(tokens, INSULT_TERMS) if not _negated(tokens, i)]
        threat_positions = [i for i in _matches(tokens, THREAT_TERMS) if not _negated(tokens, i)]
        obscene_positions = [i for i in _matches(tokens, OBSCENE_TERMS) if not _negated(tokens, i)]
        identity_positions = [i for i in _matches(tokens, IDENTITY_ATTACK_TERMS) if not _negated(tokens, i)]

        insult = _signal_score(tokens, INSULT_TERMS, base=0.68, repeat=0.10, maximum=0.94)
        if any(re.search(pattern, normalized) for pattern in PHRASE_PATTERNS["insult"]):
            insult = max(insult, 0.76)
        if insult_positions and _directed_at_person(tokens, insult_positions):
            insult = min(0.98, insult + 0.12)

        threat = _signal_score(tokens, THREAT_TERMS, base=0.82, repeat=0.08, maximum=0.98)
        if any(re.search(pattern, normalized) for pattern in PHRASE_PATTERNS["threat"]):
            threat = max(threat, 0.96)

        obscene = _signal_score(tokens, OBSCENE_TERMS, base=0.48, repeat=0.12, maximum=0.90)
        if obscene_positions and _directed_at_person(tokens, obscene_positions):
            obscene = min(0.94, obscene + 0.14)

        identity_attack = _signal_score(tokens, IDENTITY_ATTACK_TERMS, base=0.86, repeat=0.06, maximum=0.98)
        toxicity = max(insult, threat, obscene, identity_attack)

        anger = _signal_score(tokens, ANGER_TERMS, base=0.58, repeat=0.08, maximum=0.90)
        emotion_scores["anger"] = max(emotion_scores.get("anger", 0.0), anger)
        emotion_scores["annoyance"] = max(
            emotion_scores.get("annoyance", 0.0),
            _signal_score(tokens, {"annoying", "infuriating", "frustrated", "irritated"}, base=0.58),
        )
        emotion_scores["disapproval"] = max(
            emotion_scores.get("disapproval", 0.0),
            _signal_score(tokens, INSULT_TERMS, base=0.54),
        )

        toxicity_scores = {
            "toxicity": toxicity,
            "toxic": toxicity,
            "severe_toxicity": max(threat, identity_attack) * 0.90,
            "insult": insult,
            "threat": threat,
            "identity_attack": identity_attack,
            "obscene": obscene,
            "sexual_explicit": 0.0,
        }

        top_emotions = sorted(emotion_scores.items(), key=lambda item: item[1], reverse=True)[:5]
        top_toxicity = sorted(toxicity_scores.items(), key=lambda item: item[1], reverse=True)[:5]
        return {
            "emotion_scores": emotion_scores,
            "toxicity_scores": toxicity_scores,
            "top_emotions": [{"label": label, "score": round(score, 4)} for label, score in top_emotions],
            "top_toxicity": [{"label": label, "score": round(score, 4)} for label, score in top_toxicity],
            "toxicity": round(toxicity, 4),
            "models": {
                "emotion": "eunoia-lightweight-lexicon-v2",
                "toxicity": "eunoia-lightweight-lexicon-v2",
                "mode": "rule_based_fallback",
            },
        }


_analyzer = LightweightNLPAnalyzer()


def get_analyzer():
    return _analyzer


def analyze_text(text):
    return _analyzer.analyze(text)
