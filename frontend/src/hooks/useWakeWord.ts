import { useCallback, useEffect, useRef, useState } from 'react'

interface SpeechRecognitionAlternativeLike {
  transcript: string
}

interface SpeechRecognitionResultLike {
  readonly length: number
  [index: number]: SpeechRecognitionAlternativeLike
}

interface SpeechRecognitionResultListLike {
  readonly length: number
  [index: number]: SpeechRecognitionResultLike
}

interface SpeechRecognitionEventLike extends Event {
  readonly resultIndex: number
  readonly results: SpeechRecognitionResultListLike
}

interface SpeechRecognitionErrorEventLike extends Event {
  readonly error: string
}

interface SpeechRecognitionLike extends EventTarget {
  lang: string
  interimResults: boolean
  continuous: boolean
  onresult: ((event: SpeechRecognitionEventLike) => void) | null
  onerror: ((event: SpeechRecognitionErrorEventLike) => void) | null
  onend: (() => void) | null
  start(): void
  stop(): void
  abort(): void
}

type SpeechRecognitionConstructor = new () => SpeechRecognitionLike

declare global {
  interface Window {
    SpeechRecognition?: SpeechRecognitionConstructor
    webkitSpeechRecognition?: SpeechRecognitionConstructor
  }
}

export const WAKE_PHRASE_LABEL = 'OK Jarvis'

const WAKE_WORD_RE = /\b(?:ok|okay|o\.?k\.?)\s+jarv(?:is|es|us)\b/i
const WAKE_COOLDOWN_MS = 2500

function getRecognitionConstructor(): SpeechRecognitionConstructor | null {
  if (typeof window === 'undefined') return null
  return window.SpeechRecognition ?? window.webkitSpeechRecognition ?? null
}

function isWindowActive(): boolean {
  if (typeof document === 'undefined') return false
  return document.visibilityState === 'visible' && document.hasFocus()
}

function playWakeChime(): void {
  try {
    const AudioCtx = window.AudioContext
    if (!AudioCtx) return
    const ctx = new AudioCtx()
    const now = ctx.currentTime
    const notes = [880, 1175]

    notes.forEach((freq, idx) => {
      const osc = ctx.createOscillator()
      const gain = ctx.createGain()
      osc.type = 'sine'
      osc.frequency.setValueAtTime(freq, now + idx * 0.09)
      gain.gain.setValueAtTime(0.001, now + idx * 0.09)
      gain.gain.exponentialRampToValueAtTime(0.08, now + idx * 0.09 + 0.02)
      gain.gain.exponentialRampToValueAtTime(0.001, now + idx * 0.09 + 0.14)
      osc.connect(gain)
      gain.connect(ctx.destination)
      osc.start(now + idx * 0.09)
      osc.stop(now + idx * 0.09 + 0.16)
    })

    window.setTimeout(() => {
      void ctx.close()
    }, 450)
  } catch {
    // Ignore audio context errors when blocked
  }
}

interface UseWakeWordOptions {
  paused: boolean
  onWake: () => void
}

export interface UseWakeWordResult {
  wakeSupported: boolean
  wakeEnabled: boolean
  wakeActive: boolean
  toggleWake: () => void
}

export function useWakeWord({
  paused,
  onWake,
}: UseWakeWordOptions): UseWakeWordResult {
  const [wakeEnabled, setWakeEnabled] = useState(true)
  const [windowActive, setWindowActive] = useState(isWindowActive)
  const wakeSupported = getRecognitionConstructor() !== null

  const onWakeRef = useRef(onWake)
  const enabledRef = useRef(wakeEnabled)
  const shouldListenRef = useRef(false)
  const lastTriggeredRef = useRef(0)
  const recognitionRef = useRef<SpeechRecognitionLike | null>(null)
  const restartTimerRef = useRef<number | null>(null)

  const shouldListen = wakeSupported && wakeEnabled && windowActive && !paused

  useEffect(() => {
    onWakeRef.current = onWake
  }, [onWake])

  useEffect(() => {
    enabledRef.current = wakeEnabled
  }, [wakeEnabled])

  useEffect(() => {
    shouldListenRef.current = shouldListen
  }, [shouldListen])

  useEffect(() => {
    const syncWindowState = () => {
      setWindowActive(isWindowActive())
    }
    window.addEventListener('focus', syncWindowState)
    window.addEventListener('blur', syncWindowState)
    document.addEventListener('visibilitychange', syncWindowState)
    return () => {
      window.removeEventListener('focus', syncWindowState)
      window.removeEventListener('blur', syncWindowState)
      document.removeEventListener('visibilitychange', syncWindowState)
    }
  }, [])

  const clearRestartTimer = useCallback(() => {
    if (restartTimerRef.current !== null) {
      window.clearTimeout(restartTimerRef.current)
      restartTimerRef.current = null
    }
  }, [])

  const stopRecognizer = useCallback(() => {
    clearRestartTimer()
    const rec = recognitionRef.current
    if (rec) {
      recognitionRef.current = null
      rec.onresult = null
      rec.onerror = null
      rec.onend = null
      try {
        rec.abort()
      } catch {
        // Ignore abort errors when already stopped
      }
    }
  }, [clearRestartTimer])

  useEffect(() => {
    if (!shouldListen) {
      stopRecognizer()
      return
    }

    const Recognition = getRecognitionConstructor()
    if (!Recognition) return

    let active = true

    const startRecognizer = () => {
      if (!active || !shouldListenRef.current) return
      stopRecognizer()

      const rec = new Recognition()
      rec.lang = 'en-IN'
      rec.interimResults = true
      rec.continuous = true

      rec.onresult = (event) => {
        if (!active || !shouldListenRef.current) return
        const now = Date.now()
        if (now - lastTriggeredRef.current < WAKE_COOLDOWN_MS) return

        let text = ''
        for (let i = event.resultIndex; i < event.results.length; i += 1) {
          text += `${event.results[i][0]?.transcript ?? ''} `
        }

        if (WAKE_WORD_RE.test(text)) {
          lastTriggeredRef.current = now
          stopRecognizer()
          playWakeChime()
          onWakeRef.current()
        }
      }

      rec.onerror = (event) => {
        if (
          event.error === 'not-allowed' ||
          event.error === 'service-not-allowed'
        ) {
          enabledRef.current = false
          setWakeEnabled(false)
          stopRecognizer()
        }
      }

      rec.onend = () => {
        if (recognitionRef.current === rec) {
          recognitionRef.current = null
        }
        if (!active || !shouldListenRef.current) return
        clearRestartTimer()
        restartTimerRef.current = window.setTimeout(startRecognizer, 300)
      }

      recognitionRef.current = rec
      try {
        rec.start()
      } catch {
        recognitionRef.current = null
      }
    }

    startRecognizer()

    return () => {
      active = false
      stopRecognizer()
    }
  }, [shouldListen, clearRestartTimer, stopRecognizer])

  const toggleWake = useCallback(() => {
    if (!wakeSupported) return
    setWakeEnabled((prev) => !prev)
  }, [wakeSupported])

  return {
    wakeSupported,
    wakeEnabled,
    wakeActive: shouldListen,
    toggleWake,
  }
}
