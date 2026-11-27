import os
from pathlib import Path

from dotenv import load_dotenv
from groq import Groq

_BACKEND_DIR = Path(__file__).resolve().parents[2]
load_dotenv(_BACKEND_DIR / ".env")

MODEL_NAME = os.getenv("GROQ_MODEL", "openai/gpt-oss-20b")
_client = None


def _get_client():
    global _client

    api_key = os.getenv("GROQ_API_KEY")
    if not api_key:
        raise RuntimeError("Groq API configuration is missing.")

    if _client is None:
        _client = Groq(api_key=api_key, timeout=30.0, max_retries=1)

    return _client


def rewrite_message(text: str, tone: str = "calm") -> str:
    text = text.strip()

    if not text:
        raise ValueError("Draft cannot be empty.")

    if len(text) > 2000:
        raise ValueError("Draft must not exceed 2000 characters.")

    allowed_tones = {
        "calm": "calm, respectful and constructive",
        "professional": "professional, clear and concise",
        "empathetic": "empathetic, considerate and understanding",
    }

    if tone not in allowed_tones:
        raise ValueError("Unsupported rewrite tone.")

    system_prompt = (
        "You are Eunoia, a private communication-writing assistant. "
        f"Rewrite the user's draft in a {allowed_tones[tone]} tone. "
        "Preserve the original meaning, facts, concerns, boundaries, "
        "and emotional intent. Do not invent facts, promises, apologies, "
        "or commitments. Do not erase legitimate frustration or make the "
        "message submissive. Keep the result natural and close to the "
        "original length. Return only the rewritten message."
    )

    response = _get_client().chat.completions.create(
        model=MODEL_NAME,
        messages=[
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": "Rewrite this draft:\n" + text},
        ],
        temperature=0.3,
        max_completion_tokens=350,
    )

    result = response.choices[0].message.content
    if not result or not result.strip():
        raise RuntimeError("The rewriting service returned an empty result.")

    return result.strip()
