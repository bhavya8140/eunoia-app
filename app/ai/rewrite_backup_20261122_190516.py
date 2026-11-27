import os

# Eunoia uses PyTorch; prevent incompatible TensorFlow/Flax imports.
os.environ["USE_TF"] = "0"
os.environ["USE_FLAX"] = "0"

import torch
from transformers import AutoTokenizer, AutoModelForSeq2SeqLM

MODEL_NAME = "google/flan-t5-small"

_tokenizer = None
_model = None


def _load_model():
    global _tokenizer, _model

    if _tokenizer is None or _model is None:
        _tokenizer = AutoTokenizer.from_pretrained(MODEL_NAME)
        _model = AutoModelForSeq2SeqLM.from_pretrained(MODEL_NAME)
        _model.to("cpu")
        _model.eval()

    return _tokenizer, _model


def rewrite_message(text: str, tone: str = "calm") -> str:
    text = text.strip()

    if not text:
        raise ValueError("Draft cannot be empty.")

    if len(text) > 2000:
        raise ValueError("Draft must not exceed 2000 characters.")

    allowed_tones = {
        "calm": "calm and respectful",
        "professional": "professional and clear",
        "empathetic": "empathetic and considerate",
    }

    tone_description = allowed_tones.get(tone, allowed_tones["calm"])

    prompt = (
        "Rewrite the following message in a "
        + tone_description
        + " way. Preserve the original meaning, facts, concerns, "
        "boundaries, and emotional intent. Do not add new facts. "
        "Do not remove important concerns. Return only the rewritten "
        "message.\n\nMessage: "
        + text
    )

    tokenizer, model = _load_model()

    inputs = tokenizer(
        prompt,
        return_tensors="pt",
        truncation=True,
        max_length=512,
    )

    with torch.inference_mode():
        output = model.generate(
            **inputs,
            max_new_tokens=128,
            num_beams=4,
            do_sample=False,
            early_stopping=True,
        )

    result = tokenizer.decode(output[0], skip_special_tokens=True).strip()

    if not result:
        raise RuntimeError("The rewriting model returned an empty result.")

    return result
