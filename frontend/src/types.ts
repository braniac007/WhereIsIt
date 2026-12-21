export type CommandMode = 'auto' | 'save' | 'query'

export type VoiceState = 'idle' | 'listening' | 'processing' | 'speaking'

export interface SourceMemory {
  id: string
  text: string
  created_at: string
  score: number
}

export interface VoiceCommandResponse {
  action: 'saved' | 'answered'
  reply: string
  sources: SourceMemory[]
  memory_id: string | null
  transcript?: string | null
}

export interface MemoryItem {
  id: string
  text: string
  created_at: string
}

export interface ConversationEntry {
  id: string
  prompt: string
  action: 'saved' | 'answered'
  reply: string
  sources: SourceMemory[]
  memory_id: string | null
  created_at: string
}
