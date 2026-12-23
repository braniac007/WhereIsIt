enum CommandMode {
  save('save'),
  query('query');

  const CommandMode(this.apiValue);
  final String apiValue;
}

enum VoiceState {
  idle,
  listening,
  processing,
  speaking,
}

class SourceMemory {
  const SourceMemory({
    required this.id,
    required this.text,
    required this.createdAt,
    required this.score,
  });

  final String id;
  final String text;
  final String createdAt;
  final double score;

  factory SourceMemory.fromJson(Map<String, dynamic> json) {
    return SourceMemory(
      id: json['id']?.toString() ?? '',
      text: json['text']?.toString() ?? '',
      createdAt: json['created_at']?.toString() ?? '',
      score: (json['score'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class VoiceCommandResponse {
  const VoiceCommandResponse({
    required this.action,
    required this.reply,
    required this.sources,
    this.memoryId,
    this.transcript,
  });

  final String action;
  final String reply;
  final List<SourceMemory> sources;
  final String? memoryId;
  final String? transcript;

  bool get isSaved => action == 'saved';

  factory VoiceCommandResponse.fromJson(Map<String, dynamic> json) {
    final rawSources = json['sources'] as List<dynamic>? ?? const [];
    return VoiceCommandResponse(
      action: json['action']?.toString() ?? 'answered',
      reply: json['reply']?.toString() ?? '',
      sources: rawSources
          .whereType<Map<String, dynamic>>()
          .map(SourceMemory.fromJson)
          .toList(),
      memoryId: json['memory_id']?.toString(),
      transcript: json['transcript']?.toString(),
    );
  }
}

class MemoryItem {
  const MemoryItem({
    required this.id,
    required this.text,
    required this.createdAt,
  });

  final String id;
  final String text;
  final String createdAt;

  factory MemoryItem.fromJson(Map<String, dynamic> json) {
    return MemoryItem(
      id: json['id']?.toString() ?? '',
      text: json['text']?.toString() ?? '',
      createdAt: json['created_at']?.toString() ?? '',
    );
  }
}

class ConversationEntry {
  const ConversationEntry({
    required this.id,
    required this.prompt,
    required this.action,
    required this.reply,
    required this.sources,
    required this.createdAt,
  });

  final String id;
  final String prompt;
  final String action;
  final String reply;
  final List<SourceMemory> sources;
  final DateTime createdAt;

  bool get isSaved => action == 'saved';
}
