
# Eunoia: use PyTorch; prevent unnecessary TensorFlow import
import os
os.environ["USE_TF"] = "0"
os.environ["USE_FLAX"] = "0"

import os
import torch
from transformers import AutoTokenizer, AutoModelForSequenceClassification

EMOTION_MODEL_ID = "SamLowe/roberta-base-go_emotions"
TOXICITY_MODEL_ID = "unitary/unbiased-toxic-roberta"


class NLPAnalyzer:

    def __init__(self):
        self.device = torch.device(
            "cuda" if torch.cuda.is_available() else "cpu"
        )

        if self.device.type == "cpu":
            torch.set_num_threads(
                max(1, min(4, os.cpu_count() or 1))
            )

        print("Loading emotion model...")
        self.emotion_tokenizer = AutoTokenizer.from_pretrained(
            EMOTION_MODEL_ID
        )
        self.emotion_model = AutoModelForSequenceClassification.from_pretrained(
            EMOTION_MODEL_ID,
            use_safetensors=True
        ).to(self.device).eval()

        print("Loading toxicity model...")
        self.toxicity_tokenizer = AutoTokenizer.from_pretrained(
            TOXICITY_MODEL_ID
        )
        self.toxicity_model = AutoModelForSequenceClassification.from_pretrained(
            TOXICITY_MODEL_ID,
            use_safetensors=True
        ).to(self.device).eval()

        print("Both models loaded.")
        print("Inference device:", self.device)

    def _predict(self, text, tokenizer, model):

        inputs = tokenizer(
            text,
            return_tensors="pt",
            truncation=True,
            max_length=256
        )

        inputs = {
            key: value.to(self.device)
            for key, value in inputs.items()
        }

        with torch.inference_mode():
            logits = model(**inputs).logits[0]

        # Both selected models are multi-label classifiers.
        probabilities = torch.sigmoid(logits)

        labels = model.config.id2label

        return {
            str(labels.get(i, i)).lower(): float(probabilities[i].item())
            for i in range(len(probabilities))
        }

    def analyze(self, text):

        if not isinstance(text, str) or not text.strip():
            raise ValueError("Message cannot be empty.")

        if len(text) > 10000:
            raise ValueError("Message is too long.")

        emotion_scores = self._predict(
            text,
            self.emotion_tokenizer,
            self.emotion_model
        )

        toxicity_scores = self._predict(
            text,
            self.toxicity_tokenizer,
            self.toxicity_model
        )

        top_emotions = sorted(
            emotion_scores.items(),
            key=lambda x: x[1],
            reverse=True
        )[:5]

        top_toxicity = sorted(
            toxicity_scores.items(),
            key=lambda x: x[1],
            reverse=True
        )[:5]

        toxicity_labels = {
            "toxicity",
            "toxic",
            "severe_toxicity",
            "insult",
            "threat",
            "identity_attack",
            "obscene",
            "sexual_explicit"
        }

        toxicity_value = max(
            (
                score
                for label, score in toxicity_scores.items()
                if label in toxicity_labels
            ),
            default=0.0
        )

        return {
            "emotion_scores": emotion_scores,
            "toxicity_scores": toxicity_scores,
            "top_emotions": [
                {"label": label, "score": round(score, 4)}
                for label, score in top_emotions
            ],
            "top_toxicity": [
                {"label": label, "score": round(score, 4)}
                for label, score in top_toxicity
            ],
            "toxicity": round(toxicity_value, 4),
            "models": {
                "emotion": EMOTION_MODEL_ID,
                "toxicity": TOXICITY_MODEL_ID
            }
        }


_analyzer = None


def get_analyzer():
    global _analyzer

    if _analyzer is None:
        _analyzer = NLPAnalyzer()

    return _analyzer


def analyze_text(text):
    return get_analyzer().analyze(text)
