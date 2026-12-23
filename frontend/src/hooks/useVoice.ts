import { useCallback, useEffect, useRef, useState } from 'react'
import type {
  CommandMode,
  ConversationEntry,
  VoiceCommandResponse,
  VoiceState,
} from '../types'

const DEVANAGARI_PATTERN = /[\u0900-\u097f]/

// Local silence detection (VAD) settings for hands-free "OK Jarvis" wake-ups
const VAD_POLL_MS = 80
const VAD_STARTUP_GRACE_MS = 350
const VAD_SPEECH_THRESHOLD = 0.025
const VAD_SILENCE_STOP_MS = 1600
const VAD_NO_SPEECH_CANCEL_MS = 8000

function isHindiText(text: string): boolean {
  return DEVANAGARI_PATTERN.test(text)
}

function isMediaRecorderSupported(): boolean {
  return (
    typeof window !== 'undefined' &&
    typeof MediaRecorder !== 'undefined' &&
    Boolean(navigator.mediaDevices?.getUserMedia)
  )
}

function getPreferredAudioMimeType(): string {
  if (typeof MediaRecorder === 'undefined') return ''
  if (typeof MediaRecorder.isTypeSupported !== 'function') return 'audio/webm'
  const candidates = [
    'audio/webm;codecs=opus',
    'audio/webm',
    'audio/ogg;codecs=opus',
    'audio/mp4',
  ]
  for (const candidate of candidates) {
    if (MediaRecorder.isTypeSupported(candidate)) {
      return candidate
    }
  }
  return ''
}

function getFilenameForMimeType(mimeType: string): string {
  const lower = mimeType.toLowerCase()
  if (lower.includes('mp4')) return 'recording.mp4'
  if (lower.includes('ogg')) return 'recording.ogg'
  return 'recording.webm'
}

function formatMicError(err: unknown): string {
  if (err instanceof DOMException) {
    switch (err.name) {
      case 'NotAllowedError':
      case 'PermissionDeniedError':
        return 'Microphone access was denied. Enable mic permission or type below.'
      case 'NotFoundError':
      case 'DevicesNotFoundError':
        return 'No microphone was detected. Check your input device or type below.'
      case 'NotReadableError':
        return 'Microphone is already in use by another app.'
      default:
        return 'Could not access the microphone. Try again or type below.'
    }
  }
  return 'Could not start audio recording. Try again or type below.'
}

async function parseErrorDetail(res: Response): Promise<string> {
  let detail = `Request failed (${res.status})`
  try {
    const body = (await res.json()) as { detail?: string }
    if (typeof body.detail === 'string' && body.detail.trim()) {
      detail = body.detail
    }
  } catch {
    // Keep default HTTP error message when response isn't JSON
  }
  return detail
}

function createEntryId(): string {
  return typeof crypto !== 'undefined' && 'randomUUID' in crypto
    ? crypto.randomUUID()
    : `${Date.now()}-${Math.random().toString(36).slice(2)}`
}

export interface UseVoiceOptions {
  initialMode?: CommandMode
  onMemorySaved?: () => void
}

export interface UseVoiceResult {
  voiceState: VoiceState
  isSynthesizing: boolean
  mode: CommandMode
  setMode: (mode: CommandMode) => void
  isMuted: boolean
  toggleMute: () => void
  micSupported: boolean
  recordingSeconds: number
  autoStopActive: boolean
  history: ConversationEntry[]
  speakingEntryId: string | null
  pendingSave: string | null
  error: string | null
  clearError: () => void
  startListening: (options?: { autoStopOnSilence?: boolean }) => void
  stopListening: () => void
  stopSpeaking: () => void
  cancel: () => void
  confirmSave: (text: string) => Promise<void>
  cancelPendingSave: () => void
  replayReply: (entryId: string, text: string) => void
  toggleMic: () => void
  submitCommand: (text: string) => Promise<void>
}

export function useVoice(options: UseVoiceOptions = {}): UseVoiceResult {
  const { initialMode = 'auto', onMemorySaved } = options
  const [voiceState, setVoiceState] = useState<VoiceState>('idle')
  const [isSynthesizing, setIsSynthesizing] = useState(false)
  const [mode, setMode] = useState<CommandMode>(initialMode)
  const [isMuted, setIsMuted] = useState(true)
  const [recordingSeconds, setRecordingSeconds] = useState(0)
  const [autoStopActive, setAutoStopActive] = useState(false)
  const [history, setHistory] = useState<ConversationEntry[]>([])
  const [speakingEntryId, setSpeakingEntryId] = useState<string | null>(null)
  const [pendingSave, setPendingSave] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)

  const micSupported = isMediaRecorderSupported()

  const modeRef = useRef(mode)
  const isMutedRef = useRef(isMuted)
  const voiceStateRef = useRef(voiceState)
  const onMemorySavedRef = useRef(onMemorySaved)

  const mediaRecorderRef = useRef<MediaRecorder | null>(null)
  const mediaStreamRef = useRef<MediaStream | null>(null)
  const chunksRef = useRef<Blob[]>([])
  const abortedByUserRef = useRef(false)
  const timerRef = useRef<number | null>(null)
  const vadIntervalRef = useRef<number | null>(null)
  const vadAudioCtxRef = useRef<AudioContext | null>(null)
  const recordingSessionRef = useRef(0)
  const speechGenRef = useRef(0)
  const audioElRef = useRef<HTMLAudioElement | null>(null)
  const audioUrlRef = useRef<string | null>(null)
  const ttsAbortRef = useRef<AbortController | null>(null)
  const commandAbortRef = useRef<AbortController | null>(null)

  useEffect(() => {
    modeRef.current = mode
  }, [mode])

  useEffect(() => {
    isMutedRef.current = isMuted
  }, [isMuted])

  useEffect(() => {
    voiceStateRef.current = voiceState
  }, [voiceState])

  useEffect(() => {
    onMemorySavedRef.current = onMemorySaved
  }, [onMemorySaved])

  const clearRecordingTimer = useCallback(() => {
    if (timerRef.current !== null) {
      window.clearInterval(timerRef.current)
      timerRef.current = null
    }
  }, [])

  const stopSilenceDetector = useCallback(() => {
    if (vadIntervalRef.current !== null) {
      window.clearInterval(vadIntervalRef.current)
      vadIntervalRef.current = null
    }
    if (vadAudioCtxRef.current) {
      const ctx = vadAudioCtxRef.current
      vadAudioCtxRef.current = null
      void ctx.close().catch(() => {
        // Ignore close errors
      })
    }
    setAutoStopActive(false)
  }, [])

  const releaseMediaStream = useCallback(() => {
    stopSilenceDetector()
    if (mediaStreamRef.current) {
      for (const track of mediaStreamRef.current.getTracks()) {
        track.stop()
      }
      mediaStreamRef.current = null
    }
  }, [stopSilenceDetector])

  const abortRecording = useCallback(() => {
    recordingSessionRef.current += 1
    clearRecordingTimer()
    setRecordingSeconds(0)
    const recorder = mediaRecorderRef.current
    if (recorder) {
      abortedByUserRef.current = true
      mediaRecorderRef.current = null
      if (recorder.state !== 'inactive') {
        recorder.stop()
      }
    }
    releaseMediaStream()
    chunksRef.current = []
  }, [clearRecordingTimer, releaseMediaStream])

  const stopAudioElement = useCallback(() => {
    if (ttsAbortRef.current) {
      ttsAbortRef.current.abort()
      ttsAbortRef.current = null
    }
    if (audioElRef.current) {
      audioElRef.current.pause()
      audioElRef.current.onended = null
      audioElRef.current.onerror = null
      audioElRef.current = null
    }
    if (audioUrlRef.current) {
      URL.revokeObjectURL(audioUrlRef.current)
      audioUrlRef.current = null
    }
  }, [])

  const stopSpeaking = useCallback(() => {
    speechGenRef.current += 1
    stopAudioElement()
    setIsSynthesizing(false)
    setSpeakingEntryId(null)
    if (
      voiceStateRef.current === 'speaking' ||
      voiceStateRef.current === 'processing'
    ) {
      setVoiceState('idle')
    }
  }, [stopAudioElement])

  const speak = useCallback(
    (
      text: string,
      speakOptions?: { entryId?: string; ignoreMute?: boolean },
    ) => {
      const entryId = speakOptions?.entryId ?? null
      const ignoreMute = speakOptions?.ignoreMute ?? false

      speechGenRef.current += 1
      const generation = speechGenRef.current

      stopAudioElement()

      if (!ignoreMute && isMutedRef.current) {
        setIsSynthesizing(false)
        setSpeakingEntryId(null)
        setVoiceState('idle')
        return
      }

      const cleaned = text.trim()
      if (!cleaned) {
        setIsSynthesizing(false)
        setSpeakingEntryId(null)
        setVoiceState('idle')
        return
      }

      const controller = new AbortController()
      ttsAbortRef.current = controller
      setSpeakingEntryId(entryId)
      setIsSynthesizing(true)
      setVoiceState('processing')

      const playCloned = async () => {
        try {
          const res = await fetch('/api/tts', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
              text: cleaned,
              language: isHindiText(cleaned) ? 'hi' : 'en',
            }),
            signal: controller.signal,
          })
          if (!res.ok) {
            throw new Error(await parseErrorDetail(res))
          }
          const rawBlob = await res.blob()
          const blob = new Blob([rawBlob], { type: 'audio/mpeg' })
          if (generation !== speechGenRef.current || controller.signal.aborted) {
            return
          }
          const url = URL.createObjectURL(blob)
          audioUrlRef.current = url
          const audio = new Audio(url)
          audio.preload = 'auto'
          audioElRef.current = audio

          audio.onended = () => {
            if (generation !== speechGenRef.current) return
            stopAudioElement()
            setIsSynthesizing(false)
            setSpeakingEntryId(null)
            setVoiceState('idle')
          }
          audio.onerror = () => {
            if (generation !== speechGenRef.current) return
            stopAudioElement()
            setIsSynthesizing(false)
            setSpeakingEntryId(null)
            setError('Could not play voice audio in this browser.')
            setVoiceState('idle')
          }

          setIsSynthesizing(false)
          setVoiceState('speaking')
          await audio.play()
        } catch (err) {
          if (controller.signal.aborted || generation !== speechGenRef.current) {
            return
          }
          stopAudioElement()
          setIsSynthesizing(false)
          setSpeakingEntryId(null)
          setError(
            err instanceof Error
              ? err.message
              : 'Could not synthesize voice audio.',
          )
          setVoiceState('idle')
        }
      }

      void playCloned()
    },
    [stopAudioElement],
  )

  const recordResponseAndSpeak = useCallback(
    (fallbackPrompt: string, data: VoiceCommandResponse) => {
      const entryId = createEntryId()
      const entry: ConversationEntry = {
        id: entryId,
        prompt: data.transcript?.trim() || fallbackPrompt,
        action: data.action,
        reply: data.reply,
        sources: data.sources,
        memory_id: data.memory_id,
        created_at: new Date().toISOString(),
      }

      setHistory((prev) => [...prev, entry])
      if (data.action === 'saved') {
        onMemorySavedRef.current?.()
      }
      speak(data.reply, { entryId })
    },
    [speak],
  )

  const replayReply = useCallback(
    (entryId: string, text: string) => {
      if (
        (voiceStateRef.current === 'speaking' || isSynthesizing) &&
        speakingEntryId === entryId
      ) {
        stopSpeaking()
        return
      }
      setError(null)
      speak(text, { entryId, ignoreMute: true })
    },
    [isSynthesizing, speak, speakingEntryId, stopSpeaking],
  )

  const cancel = useCallback(() => {
    if (commandAbortRef.current) {
      commandAbortRef.current.abort()
      commandAbortRef.current = null
    }
    abortRecording()
    speechGenRef.current += 1
    stopAudioElement()
    setIsSynthesizing(false)
    setSpeakingEntryId(null)
    setError(null)
    setVoiceState('idle')
  }, [abortRecording, stopAudioElement])

  const cancelPendingSave = useCallback(() => {
    setPendingSave(null)
    setError(null)
  }, [])

  const confirmSave = useCallback(
    async (rawText: string) => {
      const text = rawText.trim()
      if (!text) return

      setPendingSave(null)
      if (commandAbortRef.current) {
        commandAbortRef.current.abort()
      }
      const controller = new AbortController()
      commandAbortRef.current = controller

      stopSpeaking()
      setError(null)
      setVoiceState('processing')

      try {
        const res = await fetch('/api/voice-command', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ text, mode: 'save' }),
          signal: controller.signal,
        })

        if (!res.ok) {
          throw new Error(await parseErrorDetail(res))
        }

        const data = (await res.json()) as VoiceCommandResponse
        if (controller.signal.aborted) return
        commandAbortRef.current = null
        recordResponseAndSpeak(text, data)
      } catch (err) {
        if (controller.signal.aborted) return
        commandAbortRef.current = null
        const message =
          err instanceof Error
            ? err.message
            : 'Unable to reach the backend service.'
        setError(message)
        setVoiceState('idle')
      }
    },
    [recordResponseAndSpeak, stopSpeaking],
  )

  const submitAudio = useCallback(
    async (blob: Blob, mimeType: string) => {
      if (commandAbortRef.current) {
        commandAbortRef.current.abort()
      }
      const controller = new AbortController()
      commandAbortRef.current = controller

      setError(null)
      setVoiceState('processing')

      const formData = new FormData()
      formData.append('audio', blob, getFilenameForMimeType(mimeType))

      // In Save mode, transcribe first and ask for confirmation before storing
      if (modeRef.current === 'save') {
        try {
          const res = await fetch('/api/transcribe', {
            method: 'POST',
            body: formData,
            signal: controller.signal,
          })

          if (!res.ok) {
            throw new Error(await parseErrorDetail(res))
          }

          const data = (await res.json()) as { transcript: string }
          if (controller.signal.aborted) return
          commandAbortRef.current = null
          setPendingSave(data.transcript)
          setVoiceState('idle')
        } catch (err) {
          if (controller.signal.aborted) return
          commandAbortRef.current = null
          const message =
            err instanceof Error
              ? err.message
              : 'Unable to reach the backend service.'
          setError(message)
          setVoiceState('idle')
        }
        return
      }

      formData.append('mode', modeRef.current)

      try {
        const res = await fetch('/api/transcribe-and-run', {
          method: 'POST',
          body: formData,
          signal: controller.signal,
        })

        if (!res.ok) {
          throw new Error(await parseErrorDetail(res))
        }

        const data = (await res.json()) as VoiceCommandResponse
        if (controller.signal.aborted) return
        commandAbortRef.current = null
        recordResponseAndSpeak('(Voice command)', data)
      } catch (err) {
        if (controller.signal.aborted) return
        commandAbortRef.current = null
        const message =
          err instanceof Error
            ? err.message
            : 'Unable to reach the backend service.'
        setError(message)
        setVoiceState('idle')
      }
    },
    [recordResponseAndSpeak],
  )

  const submitCommand = useCallback(
    async (rawText: string) => {
      const text = rawText.trim()
      if (!text) return

      abortRecording()
      stopSpeaking()
      setError(null)

      if (modeRef.current === 'save') {
        setPendingSave(text)
        return
      }

      if (commandAbortRef.current) {
        commandAbortRef.current.abort()
      }
      const controller = new AbortController()
      commandAbortRef.current = controller

      setVoiceState('processing')

      try {
        const res = await fetch('/api/voice-command', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ text, mode: modeRef.current }),
          signal: controller.signal,
        })

        if (!res.ok) {
          throw new Error(await parseErrorDetail(res))
        }

        const data = (await res.json()) as VoiceCommandResponse
        if (controller.signal.aborted) return
        commandAbortRef.current = null
        recordResponseAndSpeak(text, data)
      } catch (err) {
        if (controller.signal.aborted) return
        commandAbortRef.current = null
        const message =
          err instanceof Error
            ? err.message
            : 'Unable to reach the backend service.'
        setError(message)
        setVoiceState('idle')
      }
    },
    [abortRecording, recordResponseAndSpeak, stopSpeaking],
  )

  const startListening = useCallback(
    (listenOptions?: { autoStopOnSilence?: boolean }) => {
      const autoStopOnSilence = listenOptions?.autoStopOnSilence ?? false

      if (!isMediaRecorderSupported()) {
        setError(
          'Audio recording is not supported in this browser. Use the text input below.',
        )
        return
      }

      stopSpeaking()
      stopSilenceDetector()
      setPendingSave(null)
      setError(null)
      setRecordingSeconds(0)
      chunksRef.current = []
      abortedByUserRef.current = false
      recordingSessionRef.current += 1
      const sessionId = recordingSessionRef.current

      const begin = async () => {
        let stream: MediaStream
        try {
          stream = await navigator.mediaDevices.getUserMedia({ audio: true })
        } catch (err) {
          if (sessionId !== recordingSessionRef.current) return
          setError(formatMicError(err))
          setVoiceState('idle')
          return
        }

        if (sessionId !== recordingSessionRef.current) {
          for (const track of stream.getTracks()) {
            track.stop()
          }
          return
        }

        mediaStreamRef.current = stream
        const preferredMime = getPreferredAudioMimeType()
        let recorder: MediaRecorder
        try {
          recorder = preferredMime
            ? new MediaRecorder(stream, { mimeType: preferredMime })
            : new MediaRecorder(stream)
        } catch {
          releaseMediaStream()
          setError(
            'Could not initialize audio recorder. Use the text input below.',
          )
          setVoiceState('idle')
          return
        }

        recorder.ondataavailable = (event) => {
          if (event.data && event.data.size > 0) {
            chunksRef.current.push(event.data)
          }
        }

        recorder.onerror = () => {
          if (sessionId !== recordingSessionRef.current) return
          abortedByUserRef.current = true
          clearRecordingTimer()
          releaseMediaStream()
          mediaRecorderRef.current = null
          setRecordingSeconds(0)
          setError('Audio recording encountered an error. Please try again.')
          setVoiceState('idle')
        }

        recorder.onstop = () => {
          clearRecordingTimer()
          releaseMediaStream()
          if (mediaRecorderRef.current === recorder) {
            mediaRecorderRef.current = null
          }
          setRecordingSeconds(0)

          if (abortedByUserRef.current) {
            abortedByUserRef.current = false
            chunksRef.current = []
            setVoiceState('idle')
            return
          }

          const recordedMime =
            recorder.mimeType || preferredMime || 'audio/webm'
          const baseMime = recordedMime.split(';', 1)[0].trim() || 'audio/webm'
          const blob = new Blob(chunksRef.current, { type: baseMime })
          chunksRef.current = []

          if (blob.size === 0) {
            setError("Didn't capture any audio. Tap the mic and try again.")
            setVoiceState('idle')
            return
          }

          void submitAudio(blob, baseMime)
        }

        mediaRecorderRef.current = recorder
        setVoiceState('listening')
        recorder.start()

        timerRef.current = window.setInterval(() => {
          setRecordingSeconds((prev) => prev + 1)
        }, 1000)

        if (autoStopOnSilence && typeof window.AudioContext !== 'undefined') {
          try {
            const audioCtx = new window.AudioContext()
            vadAudioCtxRef.current = audioCtx
            const source = audioCtx.createMediaStreamSource(stream)
            const analyser = audioCtx.createAnalyser()
            analyser.fftSize = 1024
            source.connect(analyser)

            const samples = new Uint8Array(analyser.fftSize)
            const startedAt = Date.now()
            let hasSpoken = false
            let lastSpeechAt = startedAt

            setAutoStopActive(true)

            vadIntervalRef.current = window.setInterval(() => {
              if (
                sessionId !== recordingSessionRef.current ||
                mediaRecorderRef.current !== recorder ||
                recorder.state !== 'recording'
              ) {
                stopSilenceDetector()
                return
              }

              const now = Date.now()
              if (now - startedAt < VAD_STARTUP_GRACE_MS) {
                return
              }

              analyser.getByteTimeDomainData(samples)
              let sumSquares = 0
              for (let i = 0; i < samples.length; i += 1) {
                const normalized = (samples[i] - 128) / 128
                sumSquares += normalized * normalized
              }
              const rms = Math.sqrt(sumSquares / samples.length)

              if (rms >= VAD_SPEECH_THRESHOLD) {
                hasSpoken = true
                lastSpeechAt = now
              } else if (
                hasSpoken &&
                now - lastSpeechAt >= VAD_SILENCE_STOP_MS
              ) {
                stopSilenceDetector()
                recorder.stop()
              } else if (
                !hasSpoken &&
                now - startedAt >= VAD_NO_SPEECH_CANCEL_MS
              ) {
                abortedByUserRef.current = true
                stopSilenceDetector()
                recorder.stop()
              }
            }, VAD_POLL_MS)
          } catch {
            // Fall back gracefully to manual stop if AudioContext is unavailable
            setAutoStopActive(false)
          }
        }
      }

      void begin()
    },
    [
      clearRecordingTimer,
      releaseMediaStream,
      stopSilenceDetector,
      stopSpeaking,
      submitAudio,
    ],
  )

  const stopListening = useCallback(() => {
    const recorder = mediaRecorderRef.current
    if (recorder && recorder.state === 'recording') {
      recorder.stop()
    }
  }, [])

  const toggleMic = useCallback(() => {
    if (voiceStateRef.current === 'idle') {
      startListening()
    } else if (voiceStateRef.current === 'listening') {
      stopListening()
    } else if (voiceStateRef.current === 'speaking') {
      stopSpeaking()
    }
  }, [startListening, stopListening, stopSpeaking])

  const toggleMute = useCallback(() => {
    setIsMuted((prev) => {
      const next = !prev
      if (next) {
        speechGenRef.current += 1
        stopAudioElement()
        setIsSynthesizing(false)
        setSpeakingEntryId(null)
        if (voiceStateRef.current === 'speaking') {
          setVoiceState('idle')
        }
      }
      return next
    })
  }, [stopAudioElement])

  const clearError = useCallback(() => setError(null), [])

  useEffect(() => {
    return () => {
      speechGenRef.current += 1
      commandAbortRef.current?.abort()
      stopAudioElement()
      abortRecording()
    }
  }, [abortRecording, stopAudioElement])

  return {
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
    stopListening,
    stopSpeaking,
    cancel,
    confirmSave,
    cancelPendingSave,
    replayReply,
    toggleMic,
    submitCommand,
  }
}
