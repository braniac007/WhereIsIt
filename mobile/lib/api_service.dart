import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

const String _kBackendUrlKey = 'whereisit_backend_url';

class ApiException implements Exception {
  const ApiException(this.message);
  final String message;

  @override
  String toString() => message;
}

class ApiService {
  ApiService({String? initialBaseUrl}) : _baseUrl = normalizeUrl(initialBaseUrl ?? '');

  String _baseUrl;

  String get baseUrl => _baseUrl;
  bool get hasUrl => _baseUrl.isNotEmpty;

  static String normalizeUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  static Future<String> loadSavedUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return normalizeUrl(prefs.getString(_kBackendUrlKey) ?? '');
  }

  Future<void> saveBaseUrl(String rawUrl) async {
    final normalized = normalizeUrl(rawUrl);
    _baseUrl = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kBackendUrlKey, normalized);
  }

  Uri _uri(String path, [String? overrideBaseUrl]) {
    final base = normalizeUrl(overrideBaseUrl ?? _baseUrl);
    if (base.isEmpty) {
      throw const ApiException('Backend URL is not configured yet. Tap the settings icon to set it.');
    }
    return Uri.parse('$base$path');
  }

  String _extractError(http.Response response) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic> && decoded['detail'] is String) {
        final detail = (decoded['detail'] as String).trim();
        if (detail.isNotEmpty) return detail;
      }
    } catch (_) {
      // Fallback to HTTP status
    }
    return 'Request failed (${response.statusCode})';
  }

  MediaType _audioMediaType(String filePath) {
    final lower = filePath.toLowerCase();
    if (lower.endsWith('.webm')) return MediaType('audio', 'webm');
    if (lower.endsWith('.wav')) return MediaType('audio', 'wav');
    if (lower.endsWith('.ogg')) return MediaType('audio', 'ogg');
    return MediaType('audio', 'mp4');
  }

  Future<bool> checkHealth([String? overrideBaseUrl]) async {
    final uri = _uri('/api/health', overrideBaseUrl);
    final res = await http.get(uri).timeout(const Duration(seconds: 6));
    if (res.statusCode != 200) {
      throw ApiException(_extractError(res));
    }
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    return data['status'] == 'ok';
  }

  Future<String> transcribeOnly(String filePath) async {
    final uri = _uri('/api/transcribe');
    final file = File(filePath);
    if (!await file.exists()) {
      throw const ApiException('Recorded audio file could not be read.');
    }

    final req = http.MultipartRequest('POST', uri)
      ..files.add(
        await http.MultipartFile.fromPath(
          'audio',
          filePath,
          contentType: _audioMediaType(filePath),
        ),
      );

    final streamed = await req.send().timeout(const Duration(seconds: 60));
    final res = await http.Response.fromStream(streamed);
    if (res.statusCode != 200) {
      throw ApiException(_extractError(res));
    }
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    return data['transcript']?.toString().trim() ?? '';
  }

  Future<VoiceCommandResponse> transcribeAndRun({
    required String filePath,
    required CommandMode mode,
  }) async {
    final uri = _uri('/api/transcribe-and-run');
    final file = File(filePath);
    if (!await file.exists()) {
      throw const ApiException('Recorded audio file could not be read.');
    }

    final req = http.MultipartRequest('POST', uri)
      ..fields['mode'] = mode.apiValue
      ..files.add(
        await http.MultipartFile.fromPath(
          'audio',
          filePath,
          contentType: _audioMediaType(filePath),
        ),
      );

    final streamed = await req.send().timeout(const Duration(seconds: 60));
    final res = await http.Response.fromStream(streamed);
    if (res.statusCode != 200) {
      throw ApiException(_extractError(res));
    }
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    return VoiceCommandResponse.fromJson(data);
  }

  Future<VoiceCommandResponse> sendVoiceCommand({
    required String text,
    required CommandMode mode,
  }) async {
    final uri = _uri('/api/voice-command');
    final res = await http
        .post(
          uri,
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'text': text, 'mode': mode.apiValue}),
        )
        .timeout(const Duration(seconds: 45));
    if (res.statusCode != 200) {
      throw ApiException(_extractError(res));
    }
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    return VoiceCommandResponse.fromJson(data);
  }

  Future<List<MemoryItem>> listMemories() async {
    final uri = _uri('/api/memories');
    final res = await http.get(uri).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw ApiException(_extractError(res));
    }
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(MemoryItem.fromJson)
        .toList();
  }

  Future<void> deleteMemory(String memoryId) async {
    final uri = _uri('/api/memories/${Uri.encodeComponent(memoryId)}');
    final res = await http.delete(uri).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw ApiException(_extractError(res));
    }
  }

  Future<Uint8List> synthesizeSpeech(String text) async {
    final uri = _uri('/api/tts');
    final isHindi = RegExp(r'[\u0900-\u097f]').hasMatch(text);
    final res = await http
        .post(
          uri,
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'text': text, 'language': isHindi ? 'hi' : 'en'}),
        )
        .timeout(const Duration(seconds: 45));
    if (res.statusCode != 200) {
      throw ApiException(_extractError(res));
    }
    return res.bodyBytes;
  }
}
