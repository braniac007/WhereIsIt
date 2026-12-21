from typing import Literal, Optional

from pydantic import BaseModel, Field


class VoiceCommandRequest(BaseModel):
    text: str
    mode: Literal["auto", "save", "query"] = "auto"


class SourceMemory(BaseModel):
    id: str
    text: str
    created_at: str
    score: float


class VoiceCommandResponse(BaseModel):
    action: Literal["saved", "answered"]
    reply: str
    sources: list[SourceMemory] = Field(default_factory=list)
    memory_id: Optional[str] = None
    transcript: Optional[str] = None


class MemoryItem(BaseModel):
    id: str
    text: str
    created_at: str


class TtsRequest(BaseModel):
    text: str
    language: Optional[Literal["en", "hi"]] = None


class TranscribeResponse(BaseModel):
    transcript: str
