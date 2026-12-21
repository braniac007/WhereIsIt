# WhereIsIt — Never Forget Where You Kept Anything at Home

> A voice-first personal memory app in **English & Hindi**. Tell **WhereIsIt** where you put something today, and just ask when you need it tomorrow.

## The Idea

At home, it happens to all of us: you tuck away spare keys, medicines, chargers, passports, or winter clothes in a drawer, cupboard, or suitcase—and weeks later, right when you need them, you can't remember where they are.

**WhereIsIt** solves that problem with voice and semantic search. Whenever you put something somewhere, tap the mic and say where you kept it. Later, when you need it, flip the switch to **Ask** and ask out loud—WhereIsIt searches your saved notes by meaning and speaks the answer back to you.

Works seamlessly across **English** and **Hindi** (save in Hindi and ask in English, or ask in Hindi and recall an English note).

## How to Use

1. Start the app with `./start.sh` and open **`http://localhost:5173`**.
2. Use the **Save ↔ Ask** switch above the mic button:
   - **Save:** Tap the mic (or type below) and say where you kept something.
     - *English:* `"I kept my passport in the top blue folder in the study."`
     - *Hindi:* `"मैंने अपनी गाड़ी की चाबी किचन की दराज में रखी है।"`
   - **Ask:** Flip the switch to **Ask**, tap the mic (or type below), and ask for it.
     - *English:* `"Where are my car keys?"` → matches the Hindi note and answers in English.
     - *Hindi:* `"मेरा पासपोर्ट कहाँ है?"` → matches the English note and answers in Hindi.
3. **If you move something later**, just save a new note—WhereIsIt compares timestamps and prefers your most recent note automatically.
4. **Controls:**
   - **Voice On / Muted:** Toggle automatic spoken replies.
   - **Replay Audio / Stop:** Replay any reply from the live conversation feed.
   - **Sources:** Expand on `Answered` cards to see the exact saved notes, timestamps, and match scores.
   - **Memories (count):** Open the side drawer to browse all saved notes and delete ones you no longer need.

## Key Features

- **Save ↔ Ask toggle:** Clean single switch between storing a note and querying saved memories, with a text input fallback.
- **Voice capture + Gemini STT:** Records audio via `MediaRecorder` and transcribes it on the backend with `gemini-3.5-flash-lite` (strictly English & Devanagari Hindi—other scripts are rejected).
- **Cross-lingual semantic RAG:** Embeds notes with `gemini-embedding-001` (3072-dim cosine similarity) in a local persistent ChromaDB store (`backend/chroma_db/`) and answers concisely in the question's language.
- **Free neural voice replies:** Synthesizes crisp speech via `edge-tts` (`en-GB-RyanNeural` for English, `hi-IN-MadhurNeural` for Hindi) with in-memory caching for instant repeats.
- **Saved Memories drawer:** Lists every memory newest-first in local time with instant deletion.

## Tech Stack

| Layer | Technology |
| --- | --- |
| Backend API | FastAPI, Uvicorn, Pydantic v2 |
| Vector Database | ChromaDB (persistent local `./chroma_db`) |
| LLM & Speech-to-Text | Google Gemini (`gemini-3.5-flash-lite`) via `google-genai` |
| Embeddings | Google Gemini (`gemini-embedding-001`) |
| Text-to-Speech | `edge-tts` (`en-GB-RyanNeural`, `hi-IN-MadhurNeural`) |
| Frontend | React 19, Vite 8, TypeScript, Tailwind CSS v4 |

## Setup

### Prerequisites

- **Python 3.10+** (tested with 3.11–3.13)
- **Node.js 18+** and `npm`
- A **Google Gemini API key** from [Google AI Studio](https://aistudio.google.com/apikey)

### Installation

1. **Clone the repository**
   ```bash
   git clone <your-repo-url>
   cd WhereIsIt
   ```

2. **Set up the backend**
   ```bash
   python3 -m venv backend/venv
   backend/venv/bin/pip install -r backend/requirements.txt
   cp backend/.env.example backend/.env
   ```
   Open `backend/.env` and add your Gemini API key:
   ```env
   GEMINI_API_KEY=your_actual_gemini_api_key
   ```

3. **Set up the frontend**
   ```bash
   npm --prefix frontend install
   ```

### Run the App

```bash
chmod +x start.sh
./start.sh
```

- **App UI:** `http://localhost:5173`
- **API & Swagger Docs:** `http://localhost:8000/docs`
- Press `Ctrl+C` in the terminal to stop both servers cleanly.

## Project Structure

```text
WhereIsIt/
├── backend/
│   ├── app/
│   │   ├── main.py          # FastAPI routes & CORS
│   │   ├── rag_service.py   # Gemini STT, intent, embeddings, ChromaDB RAG
│   │   ├── schemas.py       # Pydantic request/response models
│   │   └── tts_service.py   # edge-tts synthesis + LRU cache
│   ├── .env.example         # Environment template (copy to .env)
│   └── requirements.txt
├── frontend/
│   ├── src/
│   │   ├── components/
│   │   │   ├── ConversationFeed.tsx
│   │   │   └── MemoriesDrawer.tsx
│   │   ├── hooks/
│   │   │   └── useVoice.ts  # MediaRecorder capture + audio playback
│   │   ├── App.tsx
│   │   └── types.ts
│   └── vite.config.ts       # Proxies /api -> http://localhost:8000
├── start.sh                 # Launches backend + frontend together
└── .gitignore
```

## API Endpoints

| Method | Endpoint | Description |
| --- | --- | --- |
| `GET` | `/api/health` | Health check (`{"status": "ok"}`) |
| `POST` | `/api/voice-command` | Process typed text (`{ text, mode: "auto" \| "save" \| "query" }`) |
| `POST` | `/api/transcribe-and-run` | Upload audio (`multipart/form-data`: `audio`, `mode`) to transcribe and save/query |
| `GET` | `/api/memories` | List all saved memories (newest first) |
| `DELETE` | `/api/memories/{memory_id}` | Delete a memory by ID |
| `POST` | `/api/tts` | Synthesize reply text to `audio/mpeg` via `edge-tts` |

## Security & Data Privacy

- **Never commit `backend/.env`.** It is excluded by `.gitignore`, along with `chroma_db/`, virtual environments (`venv/`, `voice_venv/`), personal audio files (`voice_profile/`, `*.wav`, `*.mp3`, `*.webm`), and `node_modules/`.
- **Saved memories** are stored locally on disk in `backend/chroma_db/`.
- **Audio recordings** are sent to the Gemini API for transcription and are not written to disk.
- If an API key is ever accidentally committed, **revoke and rotate it immediately** in Google AI Studio.
