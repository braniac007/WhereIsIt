import os
from typing import Literal, Optional

from fastapi import FastAPI, File, Form, HTTPException, Response, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from google.genai import errors as genai_errors

from app import tts_service
from app.rag_service import (
    classify_intent,
    collection,
    query_memories,
    save_memory,
    transcribe_audio,
)
from app.schemas import (
    MemoryItem,
    TranscribeResponse,
    TtsRequest,
    VoiceCommandRequest,
    VoiceCommandResponse,
)

MAX_AUDIO_BYTES = 20 * 1024 * 1024  # 20 MB limit for inline audio transcription
_DEFAULT_ORIGINS = "http://localhost:5173,http://localhost:8080"
ALLOWED_ORIGINS = [
    origin.strip()
    for origin in os.getenv("ALLOWED_ORIGINS", _DEFAULT_ORIGINS).split(",")
    if origin.strip()
]

app = FastAPI(title="WhereIsIt API")

app.add_middleware(
    CORSMiddleware,
    allow_origins=ALLOWED_ORIGINS,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


def _is_api_key_error(exc: Exception) -> bool:
    msg = str(exc).lower()
    return (
        "api_key_invalid" in msg
        or "api key not valid" in msg
        or "invalid api key" in msg
        or "unauthenticated" in msg
        or getattr(exc, "code", None) in (401, 403)
    )


def _run_voice_command(
    text: str,
    mode: Literal["auto", "save", "query"],
    include_transcript: bool = False,
    detected_intent: Optional[Literal["save", "query"]] = None,
) -> VoiceCommandResponse:
    if mode == "auto":
        intent = detected_intent if detected_intent in ("save", "query") else classify_intent(text)
    else:
        intent = mode
    transcript = text if include_transcript else None

    if intent == "save":
        memory_id, reply = save_memory(text)
        return VoiceCommandResponse(
            action="saved",
            reply=reply,
            sources=[],
            memory_id=memory_id,
            transcript=transcript,
        )

    reply, sources = query_memories(text)
    return VoiceCommandResponse(
        action="answered",
        reply=reply,
        sources=sources,
        memory_id=None,
        transcript=transcript,
    )


def _raise_gemini_http_error(exc: Exception) -> None:
    if isinstance(exc, ValueError):
        raise HTTPException(status_code=500, detail=str(exc)) from exc
    if isinstance(exc, genai_errors.APIError):
        if _is_api_key_error(exc):
            raise HTTPException(
                status_code=500,
                detail="Invalid or unauthorized Gemini API key. Check GEMINI_API_KEY in backend/.env.",
            ) from exc
        raise HTTPException(
            status_code=500,
            detail=f"Gemini API error: {exc}",
        ) from exc
    raise HTTPException(
        status_code=500,
        detail="Failed to process voice command.",
    ) from exc


@app.get("/api/health")
def health_check() -> dict[str, str]:
    return {"status": "ok"}


@app.post("/api/voice-command", response_model=VoiceCommandResponse)
def voice_command(payload: VoiceCommandRequest) -> VoiceCommandResponse:
    text = payload.text.strip()
    if not text:
        raise HTTPException(status_code=400, detail="Transcript cannot be empty.")

    try:
        return _run_voice_command(text, payload.mode)
    except Exception as exc:
        _raise_gemini_http_error(exc)


@app.post("/api/transcribe", response_model=TranscribeResponse)
async def transcribe_only(audio: UploadFile = File(...)) -> TranscribeResponse:
    audio_bytes = await audio.read()
    if not audio_bytes:
        raise HTTPException(status_code=400, detail="Audio file is empty.")
    if len(audio_bytes) > MAX_AUDIO_BYTES:
        raise HTTPException(
            status_code=400,
            detail="Audio recording is too large (max 20 MB).",
        )

    mime_type = audio.content_type or "audio/webm"

    try:
        transcript, _ = transcribe_audio(audio_bytes, mime_type=mime_type)
        if not transcript:
            raise HTTPException(
                status_code=400,
                detail="Could not detect clear English or Hindi speech in the recording.",
            )
        return TranscribeResponse(transcript=transcript)
    except HTTPException:
        raise
    except Exception as exc:
        _raise_gemini_http_error(exc)


@app.post("/api/transcribe-and-run", response_model=VoiceCommandResponse)
async def transcribe_and_run(
    audio: UploadFile = File(...),
    mode: Literal["auto", "save", "query"] = Form("auto"),
) -> VoiceCommandResponse:
    audio_bytes = await audio.read()
    if not audio_bytes:
        raise HTTPException(status_code=400, detail="Audio file is empty.")
    if len(audio_bytes) > MAX_AUDIO_BYTES:
        raise HTTPException(
            status_code=400,
            detail="Audio recording is too large (max 20 MB).",
        )

    mime_type = audio.content_type or "audio/webm"

    try:
        transcript, detected_intent = transcribe_audio(
            audio_bytes, mime_type=mime_type
        )
        if not transcript:
            raise HTTPException(
                status_code=400,
                detail="Could not detect clear English or Hindi speech in the recording.",
            )
        return _run_voice_command(
            transcript,
            mode,
            include_transcript=True,
            detected_intent=detected_intent,
        )
    except HTTPException:
        raise
    except Exception as exc:
        _raise_gemini_http_error(exc)


@app.get("/api/memories", response_model=list[MemoryItem])
def list_memories() -> list[MemoryItem]:
    try:
        results = collection.get(include=["documents", "metadatas"])
        ids = results.get("ids") or []
        documents = results.get("documents") or []
        metadatas = results.get("metadatas") or []

        items: list[MemoryItem] = []
        for memory_id, doc, metadata in zip(ids, documents, metadatas):
            meta = metadata or {}
            note_text = doc if doc is not None else str(meta.get("text", ""))
            created_at = str(meta.get("created_at", ""))
            items.append(
                MemoryItem(
                    id=memory_id,
                    text=note_text,
                    created_at=created_at,
                )
            )

        items.sort(key=lambda item: item.created_at, reverse=True)
        return items
    except Exception as exc:
        raise HTTPException(
            status_code=500,
            detail="Failed to retrieve saved memories.",
        ) from exc


@app.delete("/api/memories/{memory_id}")
def delete_memory(memory_id: str) -> dict[str, bool]:
    try:
        existing = collection.get(ids=[memory_id])
        if not existing.get("ids"):
            raise HTTPException(status_code=404, detail="Memory not found.")
        collection.delete(ids=[memory_id])
        return {"deleted": True}
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(
            status_code=500,
            detail="Failed to delete memory.",
        ) from exc


@app.post("/api/tts")
async def synthesize_tts(payload: TtsRequest) -> Response:
    try:
        audio_bytes = await tts_service.synthesize_speech(
            text=payload.text,
            language=payload.language,
        )
        return Response(content=audio_bytes, media_type="audio/mpeg")
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except Exception as exc:
        raise HTTPException(status_code=500, detail=f"Voice synthesis failed: {exc}") from exc
