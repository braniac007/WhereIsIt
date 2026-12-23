# WhereIsIt — Never Forget Where You Kept Anything at Home

> A voice-first personal memory app in **English & Hindi**. Tell **WhereIsIt** where you put something today, and just ask when you need it tomorrow.

## The Idea

At home, it happens to all of us: you tuck away spare keys, medicines, chargers, passports, or winter clothes in a drawer, cupboard, or suitcase—and weeks later, right when you need them, you can't remember where they are.

**WhereIsIt** solves that problem with voice and semantic search. Whenever you put something somewhere, flip the switch to **Save**, speak (or type), confirm your note, and store it. Later, when you need it, just say **`"OK Jarvis"`** (or tap the mic in **Ask** mode) and ask—WhereIsIt searches your saved notes by meaning and gives you the answer instantly.

Works seamlessly across **English** and **Hindi** (save in Hindi and ask in English, or ask in Hindi and recall an English note).

## How to Use

1. Open **`http://localhost:5173`** (or `http://localhost:8080` with Docker).
2. The app starts in **Ask** mode with voice replies **Muted** by default so answers appear instantly as text.
3. **Hands-free wake word:** When the window is active/focused, **`"OK Jarvis"`** is automatically enabled (Chrome / Edge / Safari). Say **`"OK Jarvis"`**, hear the chime, speak your question or note, and it **automatically stops and sends after 1.6s of silence**.
4. **Save ↔ Ask switch:**
   - **Ask** *(default)*: Ask out loud or type below.
     - *English:* `"Where are my car keys?"` → matches a Hindi note and replies in English.
     - *Hindi:* `"मेरा पासपोर्ट कहाँ है?"` → matches an English note and replies in Hindi.
   - **Save:** Speak or type where you kept something. Nothing is written until you review/edit and click **Confirm Save** (or **Cancel**).
     - *English:* `"I kept my passport in the top blue folder in the study."`
     - *Hindi:* `"मैंने अपनी गाड़ी की चाबी किचन की दराज में रखी है।"`
5. **Controls:**
   - **Cancel:** Available while recording, transcribing/thinking, or generating voice if you pressed a button by mistake.
   - **Wake Word:** Toggle automatic `"OK Jarvis"` listening on/off (also pauses automatically when you switch tabs or minimize).
   - **Muted / Voice On:** Toggle automatic neural voice replies (`edge-tts`).
   - **Replay Audio / Stop:** Listen to any reply on demand from the conversation feed.
   - **Sources:** Expand on `Answered` cards to see the exact retrieved notes, timestamps, and match scores.
   - **Memories (count):** Open the side drawer to browse all saved notes newest-first and delete entries immediately.

## Key Features

- **Hands-free `"OK Jarvis"` wake word** (zero API cost — runs locally in the browser; auto-enabled while window is active) + **automatic silence stop** (Web Audio API VAD).
- **Confirm before saving:** `Save` mode transcribes first via `POST /api/transcribe` and lets you edit or cancel before writing to ChromaDB.
- **Cancel anywhere:** Discard accidental recordings or abort in-flight requests cleanly.
- **Cross-lingual semantic RAG:** Embeds notes with `gemini-embedding-001` (3072-dim cosine space) in local persistent ChromaDB (`backend/chroma_db/`). Strictly English & Devanagari Hindi—foreign script hallucinations are rejected. Prefers newer timestamps when notes contradict.
- **Free neural voice replies (on demand):** Uses `edge-tts` (`en-GB-RyanNeural` for English, `hi-IN-MadhurNeural` for Hindi) with in-memory caching.

## Tech Stack

| Layer | Technology |
| --- | --- |
| Backend API | FastAPI, Uvicorn, Pydantic v2 |
| Vector Database | ChromaDB (persistent local `./chroma_db`) |
| LLM & Speech-to-Text | Google Gemini (`gemini-3.5-flash-lite`) via `google-genai` |
| Embeddings | Google Gemini (`gemini-embedding-001`) |
| Text-to-Speech | `edge-tts` (`en-GB-RyanNeural`, `hi-IN-MadhurNeural`) |
| Frontend | React 19, Vite 8, TypeScript, Tailwind CSS v4 |
| Wake Word & Silence Detection | Browser `SpeechRecognition` + Web Audio API `AnalyserNode` |
| Deployment | Docker Compose + Nginx (Linux / macOS) |

## Quick Start (macOS / Linux)

### Prerequisites

- **Python 3.10+** (tested with 3.11–3.13)
- **Node.js 18+** and `npm`
- A **Google Gemini API key** from [Google AI Studio](https://aistudio.google.com/apikey)

### Clone & Run

```bash
git clone https://github.com/braniac007/WhereIsIt.git
cd WhereIsIt
cp backend/.env.example backend/.env   # paste your GEMINI_API_KEY
./start.sh
```

`start.sh` automatically:
1. Detects Python 3.10+ and creates `backend/venv` + installs `backend/requirements.txt` if missing.
2. Runs `npm --prefix frontend install` if `frontend/node_modules` is missing.
3. Copies `backend/.env.example` → `backend/.env` if missing.
4. Starts both FastAPI (`http://localhost:8000`) and Vite (`http://localhost:5173`), stopping both cleanly on `Ctrl+C`.

- **App UI:** `http://localhost:5173`
- **API & Swagger Docs:** `http://localhost:8000/docs`

## Deploy on Linux with Docker

```bash
git clone https://github.com/braniac007/WhereIsIt.git
cd WhereIsIt
cp backend/.env.example backend/.env   # paste your GEMINI_API_KEY
docker compose up -d --build
```

- Opens on **`http://localhost:8080`** (set `APP_PORT=80` in your shell or `.env` to serve on port 80).
- Nginx serves the compiled frontend, proxies `/api/*` → FastAPI, and allows audio uploads up to **25 MB**.
- Saved memories persist in the Docker volume `chroma_data` (`/app/chroma_db`).

> **HTTPS note for public Linux servers:** Browsers require **`https://`** for microphone access (`getUserMedia` / `SpeechRecognition`) on any non-`localhost` domain. Put **Caddy** or **Nginx + Let's Encrypt** in front of port `8080` to enable HTTPS automatically.

### Updating CORS (optional)

By default, the backend allows `http://localhost:5173` and `http://localhost:8080`. If you host the frontend on a different domain, set `ALLOWED_ORIGINS` in `backend/.env`:

```env
ALLOWED_ORIGINS=https://yourdomain.com
```

## Mobile App (Flutter — Android & iOS)

The `mobile/` folder contains a native dark-mode Flutter app with the same voice-first experience—including the **`"OK Jarvis" / "Elli"`** wake word (ear icon toggle), automatic silence stop, **Confirm Save** card, **Memories** drawer, and custom launch icon.

### 1. Serve the Backend Locally (for Mobile over Wi-Fi)

```bash
./start.sh
```

`start.sh` binds FastAPI to **`0.0.0.0:8000`**, so any phone on the same Wi-Fi network can reach it. Find your computer's local IP address:
- **macOS:** `ipconfig getifaddr en0` (e.g., `192.168.1.66`)
- **Linux:** `hostname -I`

Your local backend URL will be **`http://<your-computer-ip>:8000`**. *(For a deployed Linux server over the internet, use your `https://` domain.)*

### 2. Build & Install the Android App

```bash
cd mobile
flutter pub get
flutter build apk --release   # builds mobile/build/app/outputs/flutter-apk/app-release.apk
flutter install --release     # installs onto a USB-connected Android phone
```

*(You can also copy `app-release.apk` directly to your phone to install it. For **iOS**, open `mobile/ios/Runner.xcworkspace` in Xcode, select your signing team, and build to your device.)*

### 3. Connect the Mobile App to Your Server

1. Launch **WhereIsIt** on your phone and grant microphone permission when prompted.
2. Tap the **Settings** (gear) icon in the top-right corner.
3. Enter your backend URL:
   - **Real phone on same Wi-Fi:** `http://<your-computer-ip>:8000` *(most reliable on Android)*
   - **Android emulator:** `http://10.0.2.2:8000`
   - **iOS simulator:** `http://127.0.0.1:8000`
   - **Deployed server:** `https://yourdomain.com`
4. Tap **Test Connection** → verify `"Connected"` → tap **Save URL** (saved locally via `SharedPreferences`).

## Project Structure

```text
WhereIsIt/
├── backend/
│   ├── app/
│   │   ├── main.py          # FastAPI routes, CORS, error handling
│   │   ├── rag_service.py   # Gemini STT, intent, embeddings, ChromaDB RAG
│   │   ├── schemas.py       # Pydantic request/response models
│   │   └── tts_service.py   # edge-tts synthesis + LRU cache
│   ├── .dockerignore
│   ├── .env.example         # Environment template (copy to .env)
│   ├── Dockerfile
│   └── requirements.txt
├── frontend/
│   ├── src/
│   │   ├── components/
│   │   │   ├── ConversationFeed.tsx
│   │   │   └── MemoriesDrawer.tsx
│   │   ├── hooks/
│   │   │   ├── useVoice.ts     # MediaRecorder + VAD + confirm-save + TTS
│   │   │   └── useWakeWord.ts  # Auto "OK Jarvis" wake-word listener
│   │   ├── App.tsx
│   │   └── types.ts
│   ├── .dockerignore
│   ├── Dockerfile
│   ├── nginx.conf           # SPA fallback + /api proxy (25 MB upload limit)
│   └── vite.config.ts       # Dev proxy /api -> http://localhost:8000
├── docker-compose.yml       # One-command Linux / Docker deployment
├── start.sh                 # Auto-setup + dev launcher (macOS / Linux)
└── .gitignore
```

## API Endpoints

| Method | Endpoint | Description |
| --- | --- | --- |
| `GET` | `/api/health` | Health check (`{"status": "ok"}`) |
| `POST` | `/api/transcribe` | Upload audio (`multipart/form-data`) → returns `{ transcript }` without saving |
| `POST` | `/api/transcribe-and-run` | Upload audio (`audio`, `mode`) → transcribe and save/query |
| `POST` | `/api/voice-command` | Process text (`{ text, mode: "auto" \| "save" \| "query" }`) |
| `GET` | `/api/memories` | List all saved memories (newest first) |
| `DELETE` | `/api/memories/{memory_id}` | Delete a memory by ID |
| `POST` | `/api/tts` | Synthesize reply text to `audio/mpeg` via `edge-tts` |

## Security & Data Privacy

- **Never commit `backend/.env`.** It is excluded by `.gitignore`, along with `chroma_db/`, virtual environments (`venv/`, `voice_venv/`), personal audio files (`voice_profile/`, `*.wav`, `*.mp3`, `*.webm`), and `node_modules/`.
- **Saved memories** are stored locally on disk in `backend/chroma_db/` (or the `chroma_data` Docker volume).
- **Audio recordings** are sent to Gemini for transcription and are never written to disk.
- If an API key is ever accidentally committed, **revoke and rotate it immediately** in Google AI Studio.
