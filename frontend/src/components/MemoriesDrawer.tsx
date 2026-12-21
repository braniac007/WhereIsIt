import { useCallback, useEffect, useRef, useState } from 'react'
import type { MemoryItem } from '../types'

interface MemoriesDrawerProps {
  isOpen: boolean
  refreshKey: number
  onClose: () => void
  onCountChange: (count: number) => void
}

function formatLocalDateTime(iso: string): string {
  const date = new Date(iso)
  if (Number.isNaN(date.getTime())) return iso
  return new Intl.DateTimeFormat(undefined, {
    year: 'numeric',
    month: 'short',
    day: 'numeric',
    hour: 'numeric',
    minute: '2-digit',
  }).format(date)
}

export function MemoriesDrawer({
  isOpen,
  refreshKey,
  onClose,
  onCountChange,
}: MemoriesDrawerProps) {
  const dialogRef = useRef<HTMLDialogElement | null>(null)
  const pressedOutsideRef = useRef(false)

  const [memories, setMemories] = useState<MemoryItem[]>([])
  const [loading, setLoading] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [deletingId, setDeletingId] = useState<string | null>(null)

  const loadMemories = useCallback(
    async (signal?: AbortSignal) => {
      try {
        const res = await fetch('/api/memories', { signal })
        if (!res.ok) {
          let detail = `Failed to load memories (${res.status})`
          try {
            const body = (await res.json()) as { detail?: string }
            if (typeof body.detail === 'string' && body.detail.trim()) {
              detail = body.detail
            }
          } catch {
            // Keep default error message
          }
          throw new Error(detail)
        }
        const data = (await res.json()) as MemoryItem[]
        if (signal?.aborted) return
        setMemories(data)
        onCountChange(data.length)
        setError(null)
      } catch (err) {
        if (signal?.aborted) return
        setError(
          err instanceof Error ? err.message : 'Unable to load saved memories.',
        )
      } finally {
        if (!signal?.aborted) {
          setLoading(false)
        }
      }
    },
    [onCountChange],
  )

  const handleRetry = () => {
    setLoading(true)
    setError(null)
    void loadMemories()
  }

  useEffect(() => {
    const dialog = dialogRef.current
    if (!dialog) return

    if (!isOpen) {
      if (dialog.open) {
        dialog.close()
      }
      return
    }

    if (!dialog.open) {
      dialog.showModal()
    }

    const controller = new AbortController()
    let active = true
    const run = async () => {
      await Promise.resolve()
      if (!active) return
      setLoading(true)
      setError(null)
      await loadMemories(controller.signal)
    }
    void run()

    return () => {
      active = false
      controller.abort()
    }
  }, [isOpen, refreshKey, loadMemories])

  const handleClose = () => {
    dialogRef.current?.close()
  }

  const handleDialogClose = () => {
    onClose()
  }

  const isOutsideDialog = (e: React.PointerEvent<HTMLDialogElement>) => {
    const dialog = dialogRef.current
    if (!dialog) return false
    const r = dialog.getBoundingClientRect()
    return (
      e.clientX < r.left ||
      e.clientX > r.right ||
      e.clientY < r.top ||
      e.clientY > r.bottom
    )
  }

  const handlePointerDown = (e: React.PointerEvent<HTMLDialogElement>) => {
    pressedOutsideRef.current = isOutsideDialog(e)
  }

  const handlePointerUp = (e: React.PointerEvent<HTMLDialogElement>) => {
    if (pressedOutsideRef.current && isOutsideDialog(e)) {
      handleClose()
    }
    pressedOutsideRef.current = false
  }

  const handleDelete = async (memoryId: string) => {
    setDeletingId(memoryId)
    setError(null)
    try {
      const res = await fetch(`/api/memories/${encodeURIComponent(memoryId)}`, {
        method: 'DELETE',
      })
      if (!res.ok) {
        let detail = `Failed to delete memory (${res.status})`
        try {
          const body = (await res.json()) as { detail?: string }
          if (typeof body.detail === 'string' && body.detail.trim()) {
            detail = body.detail
          }
        } catch {
          // Keep default error message
        }
        throw new Error(detail)
      }
      setMemories((prev) => {
        const next = prev.filter((item) => item.id !== memoryId)
        onCountChange(next.length)
        return next
      })
    } catch (err) {
      setError(
        err instanceof Error ? err.message : 'Unable to delete this memory.',
      )
    } finally {
      setDeletingId(null)
    }
  }

  return (
    <dialog
      ref={dialogRef}
      aria-labelledby="memories-drawer-title"
      onClose={handleDialogClose}
      onPointerDown={handlePointerDown}
      onPointerUp={handlePointerUp}
      className="memories-drawer"
    >
      <div className="flex items-center justify-between border-b border-zinc-800/90 px-5 py-4">
        <div className="flex items-center gap-2.5">
          <h1
            id="memories-drawer-title"
            className="text-base font-medium tracking-tight text-zinc-100"
          >
            Saved Memories
          </h1>
          <span className="inline-flex min-w-6 items-center justify-center rounded-full bg-zinc-800 px-2 py-0.5 text-xs font-medium text-zinc-300">
            {memories.length}
          </span>
        </div>

        <button
          type="button"
          autoFocus
          onClick={handleClose}
          aria-label="Close memories drawer"
          className="inline-flex min-h-9 min-w-9 items-center justify-center rounded-full border border-zinc-800 bg-zinc-900 text-zinc-400 transition hover:border-zinc-600 hover:text-zinc-100 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-zinc-300"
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
            <line x1="18" y1="6" x2="6" y2="18" />
            <line x1="6" y1="6" x2="18" y2="18" />
          </svg>
        </button>
      </div>

      <div className="flex-1 overflow-y-auto px-5 py-4">
        {error && (
          <div
            role="alert"
            className="mb-4 flex items-start justify-between gap-3 rounded-xl border border-rose-500/30 bg-rose-950/40 px-3.5 py-2.5 text-xs text-rose-200"
          >
            <p>{error}</p>
            <button
              type="button"
              onClick={handleRetry}
              className="shrink-0 font-medium text-rose-100 underline underline-offset-2 hover:text-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-rose-300"
            >
              Retry
            </button>
          </div>
        )}

        {loading && memories.length === 0 ? (
          <div className="flex flex-col items-center justify-center gap-3 py-16 text-sm text-zinc-400">
            <span
              aria-hidden="true"
              className="h-6 w-6 animate-spin rounded-full border-2 border-zinc-700 border-t-zinc-200"
            />
            <span>Loading memories…</span>
          </div>
        ) : memories.length === 0 ? (
          <div className="flex flex-col items-center justify-center gap-2 py-16 text-center">
            <p className="text-sm font-medium text-zinc-300">
              No saved memories yet
            </p>
            <p className="max-w-[16rem] text-xs leading-relaxed text-zinc-500">
              Speak or type a note and WhereIsIt will store it here for recall.
            </p>
          </div>
        ) : (
          <ul className="space-y-3">
            {memories.map((memory) => {
              const isDeleting = deletingId === memory.id
              return (
                <li
                  key={memory.id}
                  className="rounded-xl border border-zinc-800/80 bg-zinc-900/60 p-3.5 transition-colors hover:border-zinc-700/80"
                >
                  <p className="text-sm leading-relaxed text-zinc-100">
                    {memory.text}
                  </p>
                  <div className="mt-2.5 flex items-center justify-between gap-2">
                    <time
                      dateTime={memory.created_at}
                      className="text-xs text-zinc-500"
                    >
                      {formatLocalDateTime(memory.created_at)}
                    </time>
                    <button
                      type="button"
                      onClick={() => void handleDelete(memory.id)}
                      disabled={isDeleting}
                      aria-label={`Delete memory saved on ${formatLocalDateTime(memory.created_at)}`}
                      className="inline-flex min-h-8 items-center gap-1 rounded-full border border-zinc-800 bg-zinc-950/70 px-2.5 text-xs font-medium text-zinc-400 transition hover:border-rose-500/40 hover:bg-rose-500/10 hover:text-rose-300 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-rose-300 disabled:cursor-wait disabled:opacity-50"
                    >
                      <svg
                        aria-hidden="true"
                        className="h-3.5 w-3.5"
                        viewBox="0 0 24 24"
                        fill="none"
                        stroke="currentColor"
                        strokeWidth="1.8"
                        strokeLinecap="round"
                        strokeLinejoin="round"
                      >
                        <polyline points="3 6 5 6 21 6" />
                        <path d="M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6" />
                        <path d="M10 11v6M14 11v6" />
                        <path d="M9 6V4a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v2" />
                      </svg>
                      <span>{isDeleting ? 'Deleting…' : 'Delete'}</span>
                    </button>
                  </div>
                </li>
              )
            })}
          </ul>
        )}
      </div>
    </dialog>
  )
}
