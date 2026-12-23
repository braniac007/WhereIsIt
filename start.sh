#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKEND_DIR="$ROOT_DIR/backend"
FRONTEND_DIR="$ROOT_DIR/frontend"
VENV_DIR="$BACKEND_DIR/venv"
UVICORN_BIN="$VENV_DIR/bin/uvicorn"

pick_python() {
  local candidate
  for candidate in python3.13 python3.12 python3.11 python3.10 python3; do
    if command -v "$candidate" >/dev/null 2>&1; then
      if "$candidate" -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 10) else 1)' >/dev/null 2>&1; then
        echo "$candidate"
        return 0
      fi
    fi
  done
  return 1
}

if [[ ! -x "$UVICORN_BIN" ]]; then
  PYTHON_BIN="$(pick_python || true)"
  if [[ -z "$PYTHON_BIN" ]]; then
    echo "Error: Python 3.10+ is required but was not found on PATH." >&2
    exit 1
  fi
  echo "Creating Python virtual environment with $PYTHON_BIN..."
  "$PYTHON_BIN" -m venv "$VENV_DIR"
  echo "Installing backend dependencies..."
  "$VENV_DIR/bin/pip" install --upgrade pip >/dev/null
  "$VENV_DIR/bin/pip" install -r "$BACKEND_DIR/requirements.txt"
fi

if [[ ! -d "$FRONTEND_DIR/node_modules" ]]; then
  if ! command -v npm >/dev/null 2>&1; then
    echo "Error: Node.js / npm is required but was not found on PATH." >&2
    exit 1
  fi
  echo "Installing frontend dependencies..."
  npm --prefix "$FRONTEND_DIR" install
fi

if [[ ! -f "$BACKEND_DIR/.env" ]]; then
  cp "$BACKEND_DIR/.env.example" "$BACKEND_DIR/.env"
  echo "Created backend/.env from backend/.env.example."
  echo "Important: add your GEMINI_API_KEY in backend/.env before making voice or AI requests."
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
  cd "$BACKEND_DIR"
  exec "$UVICORN_BIN" app.main:app --reload --host 0.0.0.0 --port 8000
) &
BACKEND_PID=$!

(
  cd "$FRONTEND_DIR"
  exec npm run dev
) &
FRONTEND_PID=$!

echo "Backend running at  http://localhost:8000"
echo "Frontend running at http://localhost:5173"
echo "Press Ctrl+C to stop both."

wait "$BACKEND_PID" "$FRONTEND_PID"
