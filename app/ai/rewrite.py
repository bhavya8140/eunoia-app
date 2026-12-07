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
        "Preserve every substantive point, fact, question, request, deadline, "
        "boundary, and the original emotional intent. Do not summarize, omit "
        "concerns, invent facts, promises, apologies, or commitments, or make "
        "the message submissive. Keep the result close to the original length. "
        "If the draft is already calm, make only minimal edits. Return only "
        "the rewritten message."
    )

    response = _get_client().chat.completions.create(
        model=MODEL_NAME,
        messages=[
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": "Rewrite this draft:\n" + text},
        ],
        temperature=0.3,
        max_completion_tokens=600,
    )

    result = response.choices[0].message.content
    if not result or not result.strip():
        raise RuntimeError("The rewriting service returned an empty result.")

    rewritten = result.strip().strip('"')
    # Never replace a meaningful draft with an aggressively shortened summary.
    minimum_length = max(12, int(len(text) * 0.60))
    if len(text) >= 40 and len(rewritten) < minimum_length:
        retry = _get_client().chat.completions.create(
            model=MODEL_NAME,
            messages=[
                {
                    "role": "system",
                    "content": (
                        "Rewrite the draft in the requested tone. Preserve all "
                        "meaningful details, requests, facts, and boundaries. "
                        "Do not summarize or shorten it substantially. Return "
                        "only the rewritten message."
                    ),
                },
                {
                    "role": "user",
                    "content": f"Tone: {tone}. Keep all substantive detail:\n{text}",
                },
            ],
            temperature=0.2,
            max_completion_tokens=600,
        )
        retry_text = retry.choices[0].message.content
        if retry_text and len(retry_text.strip()) >= minimum_length:
            rewritten = retry_text.strip().strip('"')
        else:
            rewritten = text
    return rewritten
