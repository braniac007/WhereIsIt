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

export const WAKE_PHRASE_LABEL = 'OK Jarvis / Elli'

const WAKE_WORD_RE =
  /(?:\b(?:ok|okay|o\.?k\.?|hey|hi)[\s,.;:-]+jarv(?:is|es|us)\b|\b(?:(?:hey|ok|okay|hi)[\s,.;:-]+)?(?:ell(?:i|ie|y)|eli|ali|all(?:y|ey)|ailey)\b|\bl\.?\s+e\.?\b|\bl\.e\.?|(?:जार्विस|एली|ऐली|इली|अली|हेली))/i
const WAKE_COOLDOWN_MS = 2200

function getRecognitionConstructor(): SpeechRecognitionConstructor | null {
  if (typeof window === 'undefined') return null
  return window.SpeechRecognition ?? window.webkitSpeechRecognition ?? null
}

function isTabVisible(): boolean {
  if (typeof document === 'undefined') return false
  return document.visibilityState === 'visible'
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
      osc.frequency.setValueAtTime(freq, now + idx * 0.08)
      gain.gain.setValueAtTime(0.001, now + idx * 0.08)
      gain.gain.exponentialRampToValueAtTime(0.08, now + idx * 0.08 + 0.02)
      gain.gain.exponentialRampToValueAtTime(0.001, now + idx * 0.08 + 0.13)
      osc.connect(gain)
      gain.connect(ctx.destination)
      osc.start(now + idx * 0.08)
      osc.stop(now + idx * 0.08 + 0.15)
    })

    window.setTimeout(() => {
      void ctx.close()
    }, 400)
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
  const [tabVisible, setTabVisible] = useState(isTabVisible)
  const wakeSupported = getRecognitionConstructor() !== null

  const onWakeRef = useRef(onWake)
  const shouldListenRef = useRef(false)
  const lastTriggeredRef = useRef(0)
  const recognitionRef = useRef<SpeechRecognitionLike | null>(null)
  const restartTimerRef = useRef<number | null>(null)
  const wakeTimerRef = useRef<number | null>(null)

  const shouldListen = wakeSupported && wakeEnabled && tabVisible && !paused

  useEffect(() => {
    onWakeRef.current = onWake
  }, [onWake])

  useEffect(() => {
    shouldListenRef.current = shouldListen
  }, [shouldListen])

  useEffect(() => {
    const syncVisibility = () => {
      setTabVisible(isTabVisible())
    }
    document.addEventListener('visibilitychange', syncVisibility)
    return () => {
      document.removeEventListener('visibilitychange', syncVisibility)
    }
  }, [])

  const clearTimers = useCallback(() => {
    if (restartTimerRef.current !== null) {
      window.clearTimeout(restartTimerRef.current)
      restartTimerRef.current = null
    }
    if (wakeTimerRef.current !== null) {
      window.clearTimeout(wakeTimerRef.current)
      wakeTimerRef.current = null
    }
  }, [])

  const stopRecognizer = useCallback(() => {
    if (restartTimerRef.current !== null) {
      window.clearTimeout(restartTimerRef.current)
      restartTimerRef.current = null
    }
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
  }, [])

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

        // Include previous result chunk so "OK" + "Jarvis" split across two results still matches
        const start = Math.max(0, event.resultIndex - 1)
        let text = ''
        for (let i = start; i < event.results.length; i += 1) {
          text += `${event.results[i][0]?.transcript ?? ''} `
        }

        const trimmed = text.trim()
        if (trimmed) {
          console.debug('[wake] heard:', trimmed)
        }

        if (WAKE_WORD_RE.test(trimmed)) {
          lastTriggeredRef.current = now
          stopRecognizer()
          playWakeChime()
          if (wakeTimerRef.current !== null) {
            window.clearTimeout(wakeTimerRef.current)
          }
          wakeTimerRef.current = window.setTimeout(() => {
            wakeTimerRef.current = null
            onWakeRef.current()
          }, 80)
        }
      }

      rec.onerror = (event) => {
        console.debug('[wake] error:', event.error)
        if (
          event.error === 'not-allowed' ||
          event.error === 'service-not-allowed'
        ) {
          setWakeEnabled(false)
          stopRecognizer()
        }
      }

      rec.onend = () => {
        if (recognitionRef.current === rec) {
          recognitionRef.current = null
        }
        if (!active || !shouldListenRef.current) return
        if (restartTimerRef.current !== null) {
          window.clearTimeout(restartTimerRef.current)
        }
        restartTimerRef.current = window.setTimeout(startRecognizer, 250)
      }

      recognitionRef.current = rec
      try {
        rec.start()
      } catch (err) {
        console.debug('[wake] start failed, retrying:', err)
        recognitionRef.current = null
        if (restartTimerRef.current !== null) {
          window.clearTimeout(restartTimerRef.current)
        }
        restartTimerRef.current = window.setTimeout(startRecognizer, 400)
      }
    }

    startRecognizer()

    return () => {
      active = false
      stopRecognizer()
    }
  }, [shouldListen, stopRecognizer])

  useEffect(() => {
    return () => {
      clearTimers()
      stopRecognizer()
    }
  }, [clearTimers, stopRecognizer])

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
