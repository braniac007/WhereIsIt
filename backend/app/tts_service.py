from collections import OrderedDict
from typing import Optional

import edge_tts

ENGLISH_VOICE = "en-GB-RyanNeural"
HINDI_VOICE = "hi-IN-MadhurNeural"
_MAX_CACHE_ENTRIES = 64

_audio_cache: OrderedDict[tuple[str, str], bytes] = OrderedDict()


def _pick_voice(text: str, language: Optional[str]) -> str:
    if language == "hi" or (
        language is None and any("\u0900" <= ch <= "\u097f" for ch in text)
    ):
        return HINDI_VOICE
    return ENGLISH_VOICE


async def synthesize_speech(text: str, language: Optional[str] = None) -> bytes:
    cleaned = text.strip()
    if not cleaned:
        raise ValueError("Text cannot be empty.")

    voice = _pick_voice(cleaned, language)
    key = (voice, cleaned)

    cached = _audio_cache.get(key)
    if cached is not None:
        _audio_cache.move_to_end(key)
        return cached

    communicate = edge_tts.Communicate(cleaned, voice=voice, rate="+0%")
    chunks: list[bytes] = []
    async for chunk in communicate.stream():
        if chunk.get("type") == "audio":
            data = chunk.get("data")
            if data:
                chunks.append(data)

    audio_bytes = b"".join(chunks)
    if not audio_bytes:
        raise RuntimeError("TTS service returned empty audio.")

    _audio_cache[key] = audio_bytes
    _audio_cache.move_to_end(key)
    while len(_audio_cache) > _MAX_CACHE_ENTRIES:
        _audio_cache.popitem(last=False)

    return audio_bytes
