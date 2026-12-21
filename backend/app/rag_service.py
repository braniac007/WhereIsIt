from datetime import datetime, timezone
import os
from pathlib import Path
import re
import time
from typing import Literal, Optional
import uuid

import chromadb
from dotenv import load_dotenv
from google import genai
from google.genai import errors as genai_errors
from google.genai import types
from pydantic import BaseModel

from app.schemas import SourceMemory

_ENV_PATH = Path(__file__).resolve().parent.parent / ".env"
load_dotenv(dotenv_path=_ENV_PATH)

EMBEDDING_MODEL = "gemini-embedding-001"
GENERATION_MODEL = "gemini-3.5-flash-lite"
CHROMA_PATH = "./chroma_db"
COLLECTION_NAME = "personal_memories"

_client: Optional[genai.Client] = None

chroma_client = chromadb.PersistentClient(path=CHROMA_PATH)
collection = chroma_client.get_or_create_collection(
    name=COLLECTION_NAME,
    metadata={"hnsw:space": "cosine"},
)


# Reject scripts outside English (Latin) and Hindi (Devanagari)
_UNSUPPORTED_SCRIPT_RE = re.compile(
    r"[\u0600-\u06ff"   # Arabic / Urdu / Persian
    r"\u0400-\u04ff"    # Cyrillic
    r"\u0e00-\u0e7f"    # Thai
    r"\u3000-\u303f"    # CJK punctuation
    r"\u3040-\u309f"    # Hiragana (Japanese)
    r"\u30a0-\u30ff"    # Katakana (Japanese)
    r"\u31f0-\u31ff"    # Katakana Phonetic Extensions
    r"\u3400-\u4dbf"    # CJK Extension A
    r"\u4e00-\u9fff"    # CJK Unified Ideographs (Chinese/Japanese)
    r"\uac00-\ud7af"    # Hangul (Korean)
    r"\uff65-\uff9f]"   # Halfwidth Katakana
)


def _contains_unsupported_script(text: str) -> bool:
    return bool(_UNSUPPORTED_SCRIPT_RE.search(text))


def _generate_with_retry(**kwargs):
    delays = (0.6, 1.5)
    last_exc: Optional[Exception] = None
    for attempt in range(len(delays) + 1):
        try:
            return _get_client().models.generate_content(**kwargs)
        except genai_errors.ServerError as exc:
            last_exc = exc
            if attempt >= len(delays):
                raise
            time.sleep(delays[attempt])
    raise last_exc  # pragma: no cover


class _IntentClassification(BaseModel):
    intent: Literal["save", "query"]


class _TranscriptionResult(BaseModel):
    transcript: str
    intent: Literal["save", "query"]


def _get_client() -> genai.Client:
    """Lazily initialize the Gemini client so imports succeed before .env is set."""
    global _client
    if _client is None:
        api_key = os.getenv("GEMINI_API_KEY")
        if not api_key:
            raise ValueError(
                "GEMINI_API_KEY is not set. Add it to backend/.env or the environment."
            )
        _client = genai.Client(api_key=api_key)
    return _client


def get_embedding(text: str) -> list[float]:
    response = _get_client().models.embed_content(
        model=EMBEDDING_MODEL,
        contents=text,
    )
    if not response.embeddings or not response.embeddings[0].values:
        raise RuntimeError("Gemini returned an empty embedding.")
    return list(response.embeddings[0].values)


def transcribe_audio(
    audio_bytes: bytes, mime_type: str = "audio/webm"
) -> tuple[str, Literal["save", "query"]]:
    if not audio_bytes:
        raise ValueError("Audio file is empty.")

    base_mime_type = (mime_type or "audio/webm").split(";", 1)[0].strip() or "audio/webm"

    response = _generate_with_retry(
        model=GENERATION_MODEL,
        contents=[
            types.Part.from_bytes(data=audio_bytes, mime_type=base_mime_type),
            (
                "This app ONLY supports two languages: English and Hindi. "
                "NEVER output Japanese, Chinese, Korean, Arabic, Urdu, or any other language or script. "
                "Strict script rule:\n"
                "- If the speaker is speaking Hindi (even if they mix in a few English nouns like 'suitcase', 'bed', 'password', 'shelf', 'table', 'PIN'), "
                "transcribe the sentence in DEVANAGARI script (Hindi), NEVER in Romanized Hinglish. "
                "Keep numbers as digits (e.g., 4821, 10 AM).\n"
                "- If the speaker is speaking English, transcribe in English (Latin script).\n"
                "If the audio is silent, noise, or not intelligible English or Hindi speech, set transcript to an empty string "
                "and intent to 'query'. "
                "Otherwise classify intent:\n"
                "- 'query' for questions or lookup requests (e.g., 'where is...', 'what is...', 'when is...', 'tell me...', "
                "'कहाँ है', 'कहाँ रखा है', 'क्या है', 'कब है', 'बताओ', 'बताइए').\n"
                "- 'save' for statements, facts, reminders, or notes to remember (e.g., 'I kept X in Y', 'remember X', "
                "'मैंने X Y में रखा है', 'याद रखो')."
            ),
        ],
        config=types.GenerateContentConfig(
            response_mime_type="application/json",
            response_schema=_TranscriptionResult,
            temperature=0.0,
        ),
    )

    parsed = response.parsed
    if isinstance(parsed, _TranscriptionResult):
        transcript = parsed.transcript.strip()
        intent = parsed.intent
    elif isinstance(parsed, dict):
        transcript = str(parsed.get("transcript", "")).strip()
        intent = parsed.get("intent", "save")
        if intent not in ("save", "query"):
            intent = "save"
    elif not response.text:
        return "", "query"
    else:
        result = _TranscriptionResult.model_validate_json(response.text)
        transcript = result.transcript.strip()
        intent = result.intent

    # Guard against audio hallucinations into unsupported scripts (e.g. Japanese/CJK/Korean/Arabic)
    if not transcript or _contains_unsupported_script(transcript):
        return "", "query"

    return transcript, intent


def classify_intent(text: str) -> Literal["save", "query"]:
    response = _generate_with_retry(
        model=GENERATION_MODEL,
        contents=text,
        config=types.GenerateContentConfig(
            system_instruction=(
                "Classify the user's command intent. The command is ONLY in English, Hindi (Devanagari), or Hinglish (Romanized Hindi). "
                "Return 'query' for ANY question, rising-intonation lookup, or request to recall/tell information "
                "(e.g., 'where is...', 'what is...', 'when is...', 'who is...', 'tell me...', "
                "'kahan hai', 'kya hai', 'kab hai', 'batao', 'bataiye', 'कहाँ है', 'कहाँ रखा है', 'क्या है', 'कब है', 'बताओ'). "
                "Return 'save' for statements, facts, locations, reminders, or notes to remember "
                "(e.g., 'I kept X in Y', 'my password is...', 'remember...', 'maine X Y mein rakha hai', 'मैंने X Y में रखा है')."
            ),
            response_mime_type="application/json",
            response_schema=_IntentClassification,
            temperature=0.0,
        ),
    )
    parsed = response.parsed
    if isinstance(parsed, _IntentClassification):
        return parsed.intent
    if isinstance(parsed, dict) and parsed.get("intent") in ("save", "query"):
        return parsed["intent"]
    if not response.text:
        raise RuntimeError("Gemini returned an empty intent classification.")
    return _IntentClassification.model_validate_json(response.text).intent


def save_memory(text: str) -> tuple[str, str]:
    memory_id = str(uuid.uuid4())
    created_at = datetime.now(timezone.utc).isoformat()
    embedding = get_embedding(text)

    collection.add(
        ids=[memory_id],
        embeddings=[embedding],
        documents=[text],
        metadatas=[{"text": text, "created_at": created_at}],
    )

    is_hindi = any("\u0900" <= ch <= "\u097f" for ch in text)
    confirmation_reply = (
        "ठीक है, मैंने इसे आपकी मेमोरी में सेव कर लिया है।"
        if is_hindi
        else "Got it, I've saved that to your memory."
    )
    return memory_id, confirmation_reply


def query_memories(question: str, top_k: int = 5) -> tuple[str, list[SourceMemory]]:
    total = collection.count()
    if total == 0:
        return "You don't have any saved memories yet.", []

    n_results = min(max(top_k, 1), total)
    question_embedding = get_embedding(question)

    results = collection.query(
        query_embeddings=[question_embedding],
        n_results=n_results,
        include=["documents", "metadatas", "distances"],
    )

    ids = (results.get("ids") or [[]])[0]
    documents = (results.get("documents") or [[]])[0]
    metadatas = (results.get("metadatas") or [[]])[0]
    distances = (results.get("distances") or [[]])[0]

    sources: list[SourceMemory] = []
    for memory_id, doc, metadata, distance in zip(ids, documents, metadatas, distances):
        meta = metadata or {}
        note_text = doc if doc is not None else str(meta.get("text", ""))
        created_at = str(meta.get("created_at", ""))
        score = round(max(0.0, 1.0 - float(distance)), 4)
        sources.append(
            SourceMemory(
                id=memory_id,
                text=note_text,
                created_at=created_at,
                score=score,
            )
        )

    notes_block = "\n".join(
        f"- [{source.created_at}] {source.text}" for source in sources
    )
    prompt = f"Saved notes:\n{notes_block}\n\nQuestion: {question}"

    response = _generate_with_retry(
        model=GENERATION_MODEL,
        contents=prompt,
        config=types.GenerateContentConfig(
            system_instruction=(
                "Answer concisely in 1-3 natural sentences suitable for reading aloud via Text-to-Speech. "
                "This app ONLY supports English and Hindi. NEVER reply in Romanized Hinglish, Japanese, Chinese, Korean, Arabic, or any other language or script. "
                "Notes may be in English, Hindi (Devanagari), or Romanized Hinglish—understand them across languages. "
                "Strict reply language rule (based on the user's Question, NOT the saved notes): "
                "- If the Question is in Hindi (Devanagari OR Romanized Hindi/Hinglish), ALWAYS reply in pure, natural Hindi using DEVANAGARI script. "
                "- If the Question is in English, ALWAYS reply in English (Latin script), even when the matching note is in Hindi or Hinglish. "
                "Use only the provided notes. "
                "If newer notes contradict older ones, prefer the newer timestamp. "
                "If the notes don't contain the answer, say so clearly in the Question's language."
            ),
            temperature=0.2,
        ),
    )

    reply = (response.text or "").strip()
    if not reply or _contains_unsupported_script(reply):
        is_hindi = any("\u0900" <= ch <= "\u097f" for ch in question)
        reply = (
            "माफ़ कीजिए, मुझे आपके सेव किए गए नोट्स में इसका सही जवाब नहीं मिला।"
            if is_hindi
            else "I couldn't find a clear answer in your saved notes."
        )

    return reply, sources
