import { useEffect, useId, useRef, useState } from 'react'
import type { ConversationEntry } from '../types'

interface ConversationFeedProps {
  entries: ConversationEntry[]
  speakingEntryId: string | null
  isSpeaking: boolean
  onReplay: (entryId: string, text: string) => void
}

function formatLocalDateTime(iso: string): string {
  const date = new Date(iso)
  if (Number.isNaN(date.getTime())) return iso
  return new Intl.DateTimeFormat(undefined, {
    month: 'short',
    day: 'numeric',
    hour: 'numeric',
    minute: '2-digit',
  }).format(date)
}

function ConversationCard({
  entry,
  isPlaying,
  onReplay,
}: {
  entry: ConversationEntry
  isPlaying: boolean
  onReplay: (entryId: string, text: string) => void
}) {
  const [sourcesOpen, setSourcesOpen] = useState(false)
  const sourcesPanelId = useId()

  const isSaved = entry.action === 'saved'

  return (
    <li className="rounded-2xl border border-zinc-800/80 bg-zinc-900/65 p-4 backdrop-blur transition-colors hover:border-zinc-700/80">
      <div className="mb-2 flex items-start justify-between gap-3">
        <p className="text-xs leading-relaxed text-zinc-400">“{entry.prompt}”</p>
        <span
          className={`shrink-0 inline-flex items-center rounded-full border px-2 py-0.5 text-[11px] font-medium ${
            isSaved
              ? 'border-emerald-500/30 bg-emerald-500/15 text-emerald-300'
              : 'border-sky-500/30 bg-sky-500/15 text-sky-300'
          }`}
        >
          {isSaved ? 'Saved' : 'Answered'}
        </span>
      </div>

      <p className="text-sm leading-relaxed text-zinc-100 sm:text-[15px]">
        {entry.reply}
      </p>

      <div className="mt-3 flex flex-wrap items-center justify-between gap-2 border-t border-zinc-800/60 pt-2.5">
        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            onClick={() => onReplay(entry.id, entry.reply)}
            aria-label={
              isPlaying ? 'Stop replaying audio' : 'Replay audio for this reply'
            }
            className="inline-flex min-h-8 items-center gap-1.5 rounded-full border border-zinc-800 bg-zinc-950/60 px-3 text-xs font-medium text-zinc-300 transition hover:border-zinc-600 hover:text-zinc-100 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-zinc-300"
          >
            {isPlaying ? (
              <>
                <span
                  aria-hidden="true"
                  className="h-2 w-2 rounded-[1px] bg-sky-300"
                />
                <span>Stop</span>
              </>
            ) : (
              <>
                <svg
                  aria-hidden="true"
                  className="h-3.5 w-3.5 text-zinc-400"
                  viewBox="0 0 24 24"
                  fill="none"
                  stroke="currentColor"
                  strokeWidth="1.9"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                >
                  <polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5" />
                  <path d="M15.54 8.46a5 5 0 0 1 0 7.07" />
                </svg>
                <span>Replay Audio</span>
              </>
            )}
          </button>

          {!isSaved && (
            <button
              type="button"
              aria-expanded={sourcesOpen}
              aria-controls={sourcesPanelId}
              onClick={() => setSourcesOpen((prev) => !prev)}
              className="inline-flex min-h-8 items-center gap-1.5 rounded-full border border-zinc-800 bg-zinc-950/60 px-3 text-xs font-medium text-zinc-300 transition hover:border-zinc-600 hover:text-zinc-100 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-zinc-300"
            >
              <span>
                Sources
                {entry.sources.length > 0 ? ` (${entry.sources.length})` : ''}
              </span>
              <svg
                aria-hidden="true"
                className={`h-3.5 w-3.5 text-zinc-400 transition-transform duration-200 ${
                  sourcesOpen ? 'rotate-180' : ''
                }`}
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                strokeWidth="2"
                strokeLinecap="round"
                strokeLinejoin="round"
              >
                <polyline points="6 9 12 15 18 9" />
              </svg>
            </button>
          )}
        </div>

        <time
          dateTime={entry.created_at}
          className="text-[11px] text-zinc-500"
        >
          {formatLocalDateTime(entry.created_at)}
        </time>
      </div>

      {!isSaved && sourcesOpen && (
        <div
          id={sourcesPanelId}
          className="mt-3 rounded-xl border border-zinc-800/70 bg-zinc-950/70 p-3"
        >
          {entry.sources.length === 0 ? (
            <p className="text-xs text-zinc-500">
              No saved notes were retrieved for this answer.
            </p>
          ) : (
            <ul className="space-y-2">
              {entry.sources.map((source) => (
                <li
                  key={source.id}
                  className="border-b border-zinc-800/60 pb-2 text-xs text-zinc-300 last:border-b-0 last:pb-0"
                >
                  <p className="leading-snug">{source.text}</p>
                  <div className="mt-1 flex items-center justify-between text-[11px] text-zinc-500">
                    <time dateTime={source.created_at}>
                      {formatLocalDateTime(source.created_at)}
                    </time>
                    <span>{Math.round(source.score * 100)}% match</span>
                  </div>
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
    </li>
  )
}

export function ConversationFeed({
  entries,
  speakingEntryId,
  isSpeaking,
  onReplay,
}: ConversationFeedProps) {
  const bottomRef = useRef<HTMLDivElement | null>(null)

  useEffect(() => {
    if (entries.length > 0) {
      bottomRef.current?.scrollIntoView({ behavior: 'smooth', block: 'end' })
    }
  }, [entries.length])

  if (entries.length === 0) {
    return null
  }

  return (
    <section
      aria-label="Conversation feed"
      aria-live="polite"
      className="w-full max-w-xl"
    >
      <ol className="max-h-[38svh] space-y-3 overflow-y-auto pr-1">
        {entries.map((entry) => (
          <ConversationCard
            key={entry.id}
            entry={entry}
            isPlaying={isSpeaking && speakingEntryId === entry.id}
            onReplay={onReplay}
          />
        ))}
        <div ref={bottomRef} aria-hidden="true" />
      </ol>
    </section>
  )
}
