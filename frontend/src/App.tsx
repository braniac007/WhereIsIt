import { useCallback, useEffect, useState } from 'react'
import { ConversationFeed } from './components/ConversationFeed'
import { MemoriesDrawer } from './components/MemoriesDrawer'
import { useVoice } from './hooks/useVoice'
import { useWakeWord, WAKE_PHRASE_LABEL } from './hooks/useWakeWord'
import type { CommandMode, MemoryItem, VoiceState } from './types'

const PLACEHOLDERS: Record<CommandMode, string> = {
  auto: 'Ask or save in English / Hindi…',
  save: 'Type a note to save (English / Hindi)…',
  query: 'Ask about your memories (English / Hindi)…',
}

const WAVE_DELAYS = ['0ms', '140ms', '280ms', '120ms', '240ms']

function getGlowClass(state: VoiceState): string {
  switch (state) {
    case 'listening':
      return 'bg-emerald-500/18'
    case 'processing':
      return 'bg-amber-400/14'
    case 'speaking':
      return 'bg-sky-500/18'
    default:
      return 'bg-indigo-500/10'
  }
}

function getMicButtonClass(state: VoiceState, supported: boolean): string {
  if (!supported && state === 'idle') {
    return 'bg-zinc-900/70 border-zinc-800 text-zinc-500 cursor-not-allowed'
  }
  switch (state) {
    case 'listening':
      return 'bg-emerald-500/15 border-emerald-400/80 text-emerald-200 shadow-[0_0_50px_rgba(16,185,129,0.28)]'
    case 'processing':
      return 'bg-zinc-900 border-amber-400/40 text-amber-200 cursor-wait'
    case 'speaking':
      return 'bg-sky-500/15 border-sky-400/80 text-sky-200 shadow-[0_0_50px_rgba(56,189,248,0.26)]'
    default:
      return 'bg-zinc-900 border-zinc-700/80 text-zinc-100 hover:border-zinc-500 hover:bg-zinc-800/90 shadow-[0_12px_40px_rgba(0,0,0,0.45)]'
  }
}

function getMicAriaLabel(state: VoiceState, supported: boolean): string {
  if (!supported && state === 'idle') {
    return 'Microphone unavailable in this browser'
  }
  switch (state) {
    case 'listening':
      return 'Stop recording and send audio'
    case 'processing':
      return 'Transcribing and processing command'
    case 'speaking':
      return 'Stop speaking'
    default:
      return 'Start recording voice command'
  }
}

function formatDuration(totalSeconds: number): string {
  const mins = Math.floor(totalSeconds / 60)
  const secs = totalSeconds % 60
  return `${mins}:${secs.toString().padStart(2, '0')}`
}

function App() {
  const [memoryCount, setMemoryCount] = useState(0)
  const [drawerOpen, setDrawerOpen] = useState(false)
  const [memoriesRefreshKey, setMemoriesRefreshKey] = useState(0)
  const [typedInput, setTypedInput] = useState('')

  const refreshMemoryCount = useCallback(async () => {
    try {
      const res = await fetch('/api/memories')
      if (!res.ok) return
      const items = (await res.json()) as MemoryItem[]
      setMemoryCount(items.length)
    } catch {
      // Leave count unchanged if backend is temporarily unreachable
    }
  }, [])

  const handleMemorySaved = useCallback(() => {
    setMemoriesRefreshKey((prev) => prev + 1)
    void refreshMemoryCount()
  }, [refreshMemoryCount])

  useEffect(() => {
    const controller = new AbortController()
    const loadInitial = async () => {
      try {
        const memRes = await fetch('/api/memories', {
          signal: controller.signal,
        })
        if (memRes.ok) {
          const items = (await memRes.json()) as MemoryItem[]
          if (!controller.signal.aborted) {
            setMemoryCount(items.length)
          }
        }
      } catch {
        // Ignore initial load failures when backend is not running yet
      }
    }
    void loadInitial()
    return () => controller.abort()
  }, [])

  const {
    voiceState,
    isSynthesizing,
    mode,
    setMode,
    isMuted,
    toggleMute,
    micSupported,
    recordingSeconds,
    autoStopActive,
    history,
    speakingEntryId,
    pendingSave,
    error,
    clearError,
    startListening,
    cancel,
    confirmSave,
    cancelPendingSave,
    replayReply,
    toggleMic,
    submitCommand,
  } = useVoice({ initialMode: 'query', onMemorySaved: handleMemorySaved })

  const [draftSave, setDraftSave] = useState('')
  const [prevPendingSave, setPrevPendingSave] = useState<string | null>(null)
  if (pendingSave !== prevPendingSave) {
    setPrevPendingSave(pendingSave)
    setDraftSave(pendingSave ?? '')
  }

  const handleWake = useCallback(() => {
    startListening({ autoStopOnSilence: true })
  }, [startListening])

  const { wakeSupported, wakeEnabled, wakeActive, toggleWake } = useWakeWord({
    paused:
      voiceState !== 'idle' ||
      isSynthesizing ||
      pendingSave !== null ||
      drawerOpen,
    onWake: handleWake,
  })

  const handleSubmit = (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault()
    const value = typedInput.trim()
    if (!value || voiceState === 'processing') return
    setTypedInput('')
    void submitCommand(value)
  }

  return (
    <div className="relative flex min-h-svh flex-col overflow-x-hidden bg-zinc-950 text-zinc-100">
      <div
        aria-hidden="true"
        className={`pointer-events-none fixed left-1/2 top-1/2 h-[34rem] w-[34rem] -translate-x-1/2 -translate-y-1/2 rounded-full blur-3xl transition-colors duration-700 ${getGlowClass(voiceState)}`}
      />

      <header className="relative z-10 mx-auto flex w-full max-w-4xl items-center justify-between gap-3 px-5 py-5 sm:px-8">
        <div className="flex items-center gap-3">
          <span
            aria-hidden="true"
            className={`h-2.5 w-2.5 rounded-full transition-colors duration-500 ${
              voiceState === 'listening'
                ? 'bg-emerald-400'
                : voiceState === 'processing'
                  ? 'bg-amber-400'
                  : voiceState === 'speaking'
                    ? 'bg-sky-400'
                    : 'bg-zinc-500'
            }`}
          />
          <h1 className="text-lg font-medium tracking-tight text-zinc-100">
            WhereIsIt
          </h1>
        </div>

        <div className="flex items-center gap-2">
          {wakeSupported && (
            <button
              type="button"
              onClick={toggleWake}
              aria-pressed={wakeEnabled}
              aria-label={
                wakeEnabled
                  ? `Disable wake word (${WAKE_PHRASE_LABEL})`
                  : `Enable wake word (${WAKE_PHRASE_LABEL})`
              }
              className={`inline-flex min-h-10 items-center gap-2 rounded-full border px-3.5 text-sm transition focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-zinc-300 ${
                wakeEnabled
                  ? 'border-emerald-500/45 bg-emerald-500/12 text-emerald-200 hover:bg-emerald-500/20'
                  : 'border-zinc-800 bg-zinc-900/80 text-zinc-300 hover:border-zinc-600 hover:text-zinc-100'
              }`}
            >
              <span
                aria-hidden="true"
                className={`h-2 w-2 rounded-full ${
                  wakeActive
                    ? 'animate-pulse bg-emerald-400'
                    : wakeEnabled
                      ? 'bg-amber-400'
                      : 'bg-zinc-500'
                }`}
              />
              <span className="hidden sm:inline">Wake Word</span>
            </button>
          )}

          <button
            type="button"
            onClick={toggleMute}
            aria-pressed={isMuted}
            aria-label={isMuted ? 'Unmute voice replies' : 'Mute voice replies'}
            className="inline-flex min-h-10 items-center gap-2 rounded-full border border-zinc-800 bg-zinc-900/80 px-3.5 text-sm text-zinc-300 transition hover:border-zinc-600 hover:text-zinc-100 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-zinc-300"
          >
            {isMuted ? (
              <svg
                aria-hidden="true"
                className="h-4 w-4 text-zinc-400"
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                strokeWidth="1.8"
                strokeLinecap="round"
                strokeLinejoin="round"
              >
                <path d="M11 5 6 9H2v6h4l5 4V5Z" />
                <line x1="22" y1="9" x2="16" y2="15" />
                <line x1="16" y1="9" x2="22" y2="15" />
              </svg>
            ) : (
              <svg
                aria-hidden="true"
                className="h-4 w-4 text-sky-300"
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                strokeWidth="1.8"
                strokeLinecap="round"
                strokeLinejoin="round"
              >
                <path d="M11 5 6 9H2v6h4l5 4V5Z" />
                <path d="M15.54 8.46a5 5 0 0 1 0 7.07" />
                <path d="M19.07 4.93a10 10 0 0 1 0 14.14" />
              </svg>
            )}
            <span className="hidden sm:inline">
              {isMuted ? 'Muted' : 'Voice On'}
            </span>
          </button>

          <button
            type="button"
            onClick={() => setDrawerOpen(true)}
            className="inline-flex min-h-10 items-center gap-2 rounded-full border border-zinc-800 bg-zinc-900/80 px-3.5 text-sm font-medium text-zinc-200 transition hover:border-zinc-600 hover:bg-zinc-800/90 hover:text-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-zinc-300"
          >
            <svg
              aria-hidden="true"
              className="h-4 w-4 text-zinc-400"
              viewBox="0 0 24 24"
              fill="none"
              stroke="currentColor"
              strokeWidth="1.8"
              strokeLinecap="round"
              strokeLinejoin="round"
            >
              <path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20" />
              <path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2Z" />
            </svg>
            <span>Memories ({memoryCount})</span>
          </button>
        </div>
      </header>

      <main className="relative z-10 mx-auto flex w-full max-w-2xl flex-1 flex-col items-center justify-center gap-7 px-5 pb-8 pt-2 sm:px-8">
        <ConversationFeed
          entries={history}
          speakingEntryId={speakingEntryId}
          isSpeaking={voiceState === 'speaking'}
          onReplay={replayReply}
        />

        {pendingSave !== null && (
          <section
            aria-label="Confirm memory before saving"
            className="w-full max-w-xl rounded-2xl border border-emerald-500/35 bg-zinc-900/90 p-4 shadow-lg backdrop-blur"
          >
            <div className="mb-2 flex items-center justify-between gap-2">
              <p className="text-xs font-medium text-emerald-300">
                Save this to your memory?
              </p>
              <span className="text-[11px] text-zinc-500">
                You can edit before saving
              </span>
            </div>
            <label htmlFor="confirm-memory-text" className="visually-hidden">
              Memory text to save
            </label>
            <textarea
              id="confirm-memory-text"
              rows={2}
              value={draftSave}
              onChange={(e) => setDraftSave(e.target.value)}
              autoFocus
              className="w-full resize-none rounded-xl border border-zinc-700/80 bg-zinc-950/80 px-3 py-2 text-sm text-zinc-100 placeholder:text-zinc-500 focus:border-emerald-400/60 focus:outline-none"
            />
            <div className="mt-3 flex items-center justify-end gap-2">
              <button
                type="button"
                onClick={cancelPendingSave}
                className="inline-flex min-h-9 items-center rounded-full border border-zinc-700 px-3.5 text-xs font-medium text-zinc-300 transition hover:border-zinc-500 hover:text-zinc-100 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-zinc-300"
              >
                Cancel
              </button>
              <button
                type="button"
                disabled={!draftSave.trim()}
                onClick={() => void confirmSave(draftSave)}
                className="inline-flex min-h-9 items-center rounded-full bg-emerald-400 px-4 text-xs font-semibold text-zinc-950 transition hover:bg-emerald-300 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-emerald-300 disabled:cursor-not-allowed disabled:bg-zinc-800 disabled:text-zinc-500"
              >
                Confirm Save
              </button>
            </div>
          </section>
        )}

        {error && (
          <div
            role="alert"
            className="flex w-full max-w-xl items-start justify-between gap-3 rounded-2xl border border-rose-500/30 bg-rose-950/40 px-4 py-3 text-sm text-rose-200"
          >
            <p>{error}</p>
            <button
              type="button"
              onClick={clearError}
              aria-label="Dismiss error"
              className="min-h-6 min-w-6 rounded-full text-rose-300 transition hover:text-rose-100 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-rose-300"
            >
              ×
            </button>
          </div>
        )}

        <div className="flex flex-col items-center gap-5">
          <div className="flex flex-col items-center gap-2.5">
            <div className="inline-flex items-center gap-3 rounded-full border border-zinc-800/90 bg-zinc-900/75 px-4 py-2 backdrop-blur">
              <span
                className={`text-sm font-medium transition-colors ${
                  mode === 'save' ? 'text-emerald-300' : 'text-zinc-500'
                }`}
              >
                Save
              </span>

              <button
                type="button"
                role="switch"
                aria-checked={mode === 'query'}
                aria-label="Toggle between Save and Ask mode"
                onClick={() => setMode(mode === 'save' ? 'query' : 'save')}
                className={`relative inline-flex h-7 w-13 shrink-0 items-center rounded-full border transition-colors duration-200 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-zinc-300 ${
                  mode === 'query'
                    ? 'border-sky-400/50 bg-sky-500/25'
                    : 'border-emerald-400/50 bg-emerald-500/25'
                }`}
              >
                <span
                  aria-hidden="true"
                  className={`inline-block h-5 w-5 rounded-full shadow-sm transition-transform duration-200 ${
                    mode === 'query'
                      ? 'translate-x-7 bg-sky-300'
                      : 'translate-x-1 bg-emerald-300'
                  }`}
                />
              </button>

              <span
                className={`text-sm font-medium transition-colors ${
                  mode === 'query' ? 'text-sky-300' : 'text-zinc-500'
                }`}
              >
                Ask
              </span>
            </div>
          </div>

          <div className="flex flex-col items-center gap-5">
            <div className="relative flex items-center justify-center">
              {voiceState === 'listening' && (
                <>
                  <span
                    aria-hidden="true"
                    className="animate-pulse-ring pointer-events-none absolute h-32 w-32 rounded-full border border-emerald-400/50 sm:h-36 sm:w-36"
                  />
                  <span
                    aria-hidden="true"
                    className="animate-pulse-ring-delayed pointer-events-none absolute h-32 w-32 rounded-full border border-emerald-400/35 sm:h-36 sm:w-36"
                  />
                </>
              )}

              {voiceState === 'processing' && (
                <span
                  aria-hidden="true"
                  className="pointer-events-none absolute -inset-2.5 animate-spin rounded-full border-2 border-zinc-800 border-t-amber-300"
                />
              )}

              <button
                type="button"
                onClick={toggleMic}
                disabled={
                  voiceState === 'processing' ||
                  (!micSupported && voiceState === 'idle')
                }
                aria-label={getMicAriaLabel(voiceState, micSupported)}
                className={`relative flex h-32 w-32 items-center justify-center rounded-full border transition-all duration-300 focus-visible:outline-2 focus-visible:outline-offset-4 focus-visible:outline-zinc-200 sm:h-36 sm:w-36 ${getMicButtonClass(voiceState, micSupported)}`}
              >
                {voiceState === 'processing' ? (
                  <svg
                    aria-hidden="true"
                    className="h-8 w-8 animate-pulse text-amber-200"
                    viewBox="0 0 24 24"
                    fill="none"
                    stroke="currentColor"
                    strokeWidth="1.6"
                    strokeLinecap="round"
                    strokeLinejoin="round"
                  >
                    <circle cx="12" cy="12" r="3" />
                    <path d="M12 3v3M12 18v3M3 12h3M18 12h3" />
                  </svg>
                ) : voiceState === 'speaking' ? (
                  <div
                    aria-hidden="true"
                    className="flex h-11 items-center justify-center gap-1.5"
                  >
                    {WAVE_DELAYS.map((delay, idx) => (
                      <span
                        key={delay}
                        style={{ animationDelay: delay }}
                        className={`animate-wave-bar w-1.5 rounded-full bg-sky-300 ${
                          idx === 2
                            ? 'h-10'
                            : idx === 1 || idx === 3
                              ? 'h-7'
                              : 'h-4'
                        }`}
                      />
                    ))}
                  </div>
                ) : (
                  <svg
                    aria-hidden="true"
                    className="h-10 w-10"
                    viewBox="0 0 24 24"
                    fill="none"
                    stroke="currentColor"
                    strokeWidth="1.6"
                    strokeLinecap="round"
                    strokeLinejoin="round"
                  >
                    <rect x="9" y="2" width="6" height="12" rx="3" />
                    <path d="M5 10a7 7 0 0 0 14 0" />
                    <line x1="12" y1="17" x2="12" y2="21" />
                    <line x1="8" y1="21" x2="16" y2="21" />
                  </svg>
                )}
              </button>
            </div>

            <div className="flex h-[6.5rem] flex-col items-center justify-start gap-2 text-center">
              {voiceState === 'idle' && (
                <p
                  aria-hidden={!wakeActive}
                  className={`h-5 text-xs leading-5 text-emerald-300/85 transition-opacity duration-150 ${
                    wakeActive ? 'opacity-100' : 'opacity-0'
                  }`}
                >
                  Listening for “{WAKE_PHRASE_LABEL}”
                </p>
              )}

              <p className="text-sm font-medium leading-5 text-zinc-300">
                {voiceState === 'listening'
                  ? `Recording… ${formatDuration(recordingSeconds)}`
                  : isSynthesizing
                    ? 'Generating voice…'
                    : voiceState === 'processing'
                      ? 'Transcribing & thinking…'
                      : voiceState === 'speaking'
                        ? 'Speaking…'
                        : micSupported
                          ? 'Tap to record'
                          : 'Audio recording unavailable — type a command below'}
              </p>

              {voiceState === 'listening' && (
                <>
                  <p
                    aria-live="off"
                    className="max-w-lg text-sm text-emerald-200/90"
                  >
                    {autoStopActive
                      ? 'Speak now — stops automatically on silence'
                      : 'Tap the mic again to send'}
                  </p>
                  <button
                    type="button"
                    onClick={cancel}
                    className="inline-flex min-h-8 items-center gap-1.5 rounded-full border border-zinc-700/80 bg-zinc-900/80 px-3.5 text-xs font-medium text-zinc-300 transition hover:border-rose-500/40 hover:bg-rose-500/10 hover:text-rose-200 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-rose-300"
                  >
                    <span aria-hidden="true">×</span>
                    Cancel
                  </button>
                </>
              )}

              {(voiceState === 'processing' ||
                voiceState === 'speaking' ||
                isSynthesizing) && (
                <button
                  type="button"
                  onClick={cancel}
                  className="inline-flex min-h-9 items-center gap-2 rounded-full border border-sky-400/40 bg-sky-500/10 px-4 text-sm font-medium text-sky-200 transition hover:bg-sky-500/20 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-sky-300"
                >
                  <span
                    aria-hidden="true"
                    className="h-2.5 w-2.5 rounded-[2px] bg-sky-300"
                  />
                  {voiceState === 'speaking' ? 'Stop Speaking' : 'Cancel'}
                </button>
              )}
            </div>
          </div>
        </div>
      </main>

      <footer className="relative z-10 mx-auto w-full max-w-2xl px-5 pb-6 sm:px-8 sm:pb-8">
        <form
          onSubmit={handleSubmit}
          className="flex items-center gap-2 rounded-full border border-zinc-800 bg-zinc-900/90 p-1.5 pl-4 shadow-lg backdrop-blur transition focus-within:border-zinc-600"
        >
          <label htmlFor="command-input" className="visually-hidden">
            Type a note or question
          </label>
          <input
            id="command-input"
            type="text"
            value={typedInput}
            onChange={(e) => setTypedInput(e.target.value)}
            placeholder={PLACEHOLDERS[mode]}
            disabled={voiceState === 'processing'}
            autoComplete="off"
            className="min-h-10 flex-1 bg-transparent text-sm text-zinc-100 placeholder:text-zinc-500 focus:outline-none disabled:opacity-60"
          />
          <button
            type="submit"
            disabled={!typedInput.trim() || voiceState === 'processing'}
            aria-label="Send command"
            className="inline-flex min-h-10 min-w-10 items-center justify-center rounded-full bg-zinc-100 text-zinc-950 transition hover:bg-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-zinc-200 disabled:cursor-not-allowed disabled:bg-zinc-800 disabled:text-zinc-500"
          >
            <svg
              aria-hidden="true"
              className="h-4 w-4"
              viewBox="0 0 24 24"
              fill="none"
              stroke="currentColor"
              strokeWidth="2"
              strokeLinecap="round"
              strokeLinejoin="round"
            >
              <line x1="22" y1="2" x2="11" y2="13" />
              <polygon points="22 2 15 22 11 13 2 9 22 2" />
            </svg>
          </button>
        </form>
      </footer>

      <MemoriesDrawer
        isOpen={drawerOpen}
        refreshKey={memoriesRefreshKey}
        onClose={() => setDrawerOpen(false)}
        onCountChange={setMemoryCount}
      />
    </div>
  )
}

export default App
