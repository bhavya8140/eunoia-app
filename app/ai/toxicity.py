
import torch
from transformers import AutoTokenizer, AutoModelForSequenceClassification

MODEL_ID = "unitary/unbiased-toxic-roberta"

class ToxicityDetector:

    def __init__(self, threshold=0.50):
        self.threshold = threshold
        self.device = torch.device(
            "cuda" if torch.cuda.is_available() else "cpu"
        )

        print("Loading toxicity tokenizer...")
        self.tokenizer = AutoTokenizer.from_pretrained(MODEL_ID)

        print("Loading toxicity classification model...")
        self.model = AutoModelForSequenceClassification.from_pretrained(
            MODEL_ID
        ).to(self.device)

        self.model.eval()

        self.labels = self.model.config.id2label

        print("Toxicity model loaded successfully.")

    def analyze(self, text):

        if not isinstance(text, str) or not text.strip():
            raise ValueError("Message cannot be empty.")

        inputs = self.tokenizer(
            text,
            return_tensors="pt",
            truncation=True,
            max_length=512
        )

        inputs = {
            key: value.to(self.device)
            for key, value in inputs.items()
        }

        with torch.no_grad():
            outputs = self.model(**inputs)
            probabilities = torch.sigmoid(outputs.logits)[0]

        scores = {
            self.labels.get(i, str(i)): round(
                float(probabilities[i].item()), 4
            )
            for i in range(len(probabilities))
        }

        highest_score = max(scores.values(), default=0.0)

        return {
            "scores": scores,
            "toxicity_score": highest_score,
            "is_toxic": highest_score >= self.threshold,
            "flagged_categories": [
                label for label, score in scores.items()
                if score >= self.threshold
            ]
        }


_detector = None

def get_toxicity_detector():

    global _detector

    if _detector is None:
        _detector = ToxicityDetector()

    return _detector
