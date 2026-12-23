import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';

class WakeWordService {
  WakeWordService({required this.onWake, this.onStateChanged});

  static const String phraseLabel = 'OK Jarvis / Elli';

  static final RegExp _wakeWordRe = RegExp(
    r'(?:\b(?:ok|okay|o\.?k\.?|hey|hi)[\s,.;:-]+jarv(?:is|es|us)\b|\b(?:(?:hey|ok|okay|hi)[\s,.;:-]+)?(?:ell(?:i|ie|y)|eli|ali|all(?:y|ey)|ailey)\b|\bl\.?\s+e\.?\b|\bl\.e\.?|(?:जार्विस|एली|ऐली|इली|अली|हेली))',
    caseSensitive: false,
  );

  static const Duration _cooldown = Duration(milliseconds: 2200);

  final VoidCallback onWake;
  final VoidCallback? onStateChanged;

  final SpeechToText _speech = SpeechToText();
  bool _initialized = false;
  bool _available = false;
  bool _enabled = true;
  bool _paused = false;
  bool _foreground = true;
  bool _disposed = false;
  bool _listening = false;
  bool _starting = false;
  DateTime _lastTriggered = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _restartTimer;
  Timer? _wakeTimer;

  bool get isAvailable => _available;
  bool get isEnabled => _enabled;
  bool get isActive => _available && _enabled && _foreground && !_paused;

  bool get _shouldListen =>
      !_disposed && _enabled && _foreground && !_paused;

  Future<void> initialize() async {
    if (_initialized || _disposed) return;
    _initialized = true;
    try {
      _available = await _speech.initialize(
        onStatus: _handleStatus,
        onError: (_) => _scheduleRestart(const Duration(milliseconds: 600)),
      );
    } catch (err) {
      debugPrint('[wake] initialize failed: $err');
      _available = false;
    }
    onStateChanged?.call();
    if (_shouldListen && _available) {
      unawaited(_startListening());
    }
  }

  void setEnabled(bool enabled) {
    if (_enabled == enabled) return;
    _enabled = enabled;
    onStateChanged?.call();
    if (_shouldListen) {
      if (!_initialized) {
        unawaited(initialize());
      } else {
        unawaited(_startListening());
      }
    } else {
      unawaited(_stopListening());
    }
  }

  void setPaused(bool paused) {
    if (_paused == paused) return;
    _paused = paused;
    onStateChanged?.call();
    if (_shouldListen) {
      unawaited(_startListening());
    } else {
      unawaited(_stopListening());
    }
  }

  void setForeground(bool foreground) {
    if (_foreground == foreground) return;
    _foreground = foreground;
    onStateChanged?.call();
    if (_shouldListen) {
      unawaited(_startListening());
    } else {
      unawaited(_stopListening());
    }
  }

  void _handleStatus(String status) {
    if (_disposed) return;
    if (status == 'listening') {
      _listening = true;
      onStateChanged?.call();
    } else if (status == 'notListening' || status == 'done') {
      _listening = false;
      onStateChanged?.call();
      if (_shouldListen && _available) {
        _scheduleRestart(const Duration(milliseconds: 350));
      }
    }
  }

  void _scheduleRestart(Duration delay) {
    _restartTimer?.cancel();
    if (!_shouldListen || !_available) return;
    _restartTimer = Timer(delay, () {
      if (_shouldListen && _available && !_listening) {
        unawaited(_startListening());
      }
    });
  }

  Future<void> _startListening() async {
    if (!_shouldListen || !_available || _listening || _starting) return;
    _starting = true;
    _restartTimer?.cancel();
    try {
      await _speech.listen(
        onResult: (result) {
          if (!_shouldListen) return;
          final now = DateTime.now();
          if (now.difference(_lastTriggered) < _cooldown) return;

          final text = result.recognizedWords.trim();
          if (text.isNotEmpty) {
            debugPrint('[wake] heard: $text');
          }

          if (_wakeWordRe.hasMatch(text)) {
            _lastTriggered = now;
            _triggerWake();
          }
        },
        listenOptions: SpeechListenOptions(
          localeId: 'en_IN',
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 5),
          partialResults: true,
          cancelOnError: false,
          listenMode: ListenMode.confirmation,
        ),
      );
      _listening = true;
    } catch (err) {
      debugPrint('[wake] listen failed: $err');
      _listening = false;
      _scheduleRestart(const Duration(milliseconds: 900));
    } finally {
      _starting = false;
    }
  }

  void _triggerWake() {
    unawaited(_stopListening());
    unawaited(HapticFeedback.mediumImpact());
    unawaited(SystemSound.play(SystemSoundType.click));
    _wakeTimer?.cancel();
    _wakeTimer = Timer(const Duration(milliseconds: 180), () {
      if (_disposed) return;
      onWake();
    });
  }

  Future<void> _stopListening() async {
    _restartTimer?.cancel();
    _restartTimer = null;
    if (!_listening && !_speech.isListening) return;
    _listening = false;
    try {
      await _speech.stop();
    } catch (_) {
      try {
        await _speech.cancel();
      } catch (_) {}
    }
  }

  void dispose() {
    _disposed = true;
    _restartTimer?.cancel();
    _wakeTimer?.cancel();
    unawaited(_speech.cancel());
  }
}
