#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UVICORN_BIN="$ROOT_DIR/backend/venv/bin/uvicorn"

if [[ ! -x "$UVICORN_BIN" ]]; then
  echo "Error: backend virtual environment not found at $UVICORN_BIN" >&2
  exit 1
fi

if [[ ! -d "$ROOT_DIR/frontend/node_modules" ]]; then
  echo "Error: frontend/node_modules not found. Run 'npm --prefix frontend install' first." >&2
  exit 1
fi

if [[ ! -f "$ROOT_DIR/backend/.env" ]]; then
  echo "Warning: backend/.env not found. Copy backend/.env.example to backend/.env and set GEMINI_API_KEY."
fi

BACKEND_PID=""
FRONTEND_PID=""
CLEANED=0

stop_process_tree() {
  local pid="${1:-}"
  if [[ -z "$pid" ]]; then
    return
  fi
  if kill -0 "$pid" 2>/dev/null; then
    pkill -TERM -P "$pid" 2>/dev/null || true
    kill -TERM "$pid" 2>/dev/null || true
  fi
}

cleanup() {
  if [[ "$CLEANED" -eq 1 ]]; then
    return
  fi
  CLEANED=1
  trap - INT TERM EXIT
  echo ""
  echo "Stopping backend and frontend..."
  stop_process_tree "$BACKEND_PID"
  stop_process_tree "$FRONTEND_PID"
  wait "$BACKEND_PID" 2>/dev/null || true
  wait "$FRONTEND_PID" 2>/dev/null || true
  echo "Stopped."
}

trap cleanup INT TERM EXIT

(
  cd "$ROOT_DIR/backend"
  exec "$UVICORN_BIN" app.main:app --reload --port 8000
) &
BACKEND_PID=$!

(
  cd "$ROOT_DIR/frontend"
  exec npm run dev
) &
FRONTEND_PID=$!

echo "Backend running at  http://localhost:8000"
echo "Frontend running at http://localhost:5173"
echo "Press Ctrl+C to stop both."

wait "$BACKEND_PID" "$FRONTEND_PID"
