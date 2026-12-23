import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'api_service.dart';
import 'models.dart';
import 'wake_word_service.dart';
import 'widgets/conversation_feed.dart';
import 'widgets/memories_sheet.dart';
import 'widgets/settings_sheet.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const WhereIsItApp());
}

class WhereIsItApp extends StatelessWidget {
  const WhereIsItApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'WhereIsIt',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF09090B),
        colorScheme: const ColorScheme.dark(
          surface: Color(0xFF09090B),
          primary: Color(0xFF38BDF8),
          secondary: Color(0xFF34D399),
        ),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const double _vadSpeechDbThreshold = -34.0;
  static const Duration _vadStartupGrace = Duration(milliseconds: 400);
  static const Duration _vadSilenceStop = Duration(milliseconds: 1600);
  static const Duration _vadNoSpeechCancel = Duration(seconds: 8);

  final ApiService _api = ApiService();
  final AudioRecorder _recorder = AudioRecorder();
  final AudioPlayer _player = AudioPlayer();
  final TextEditingController _inputController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();

  late final AnimationController _pulseController;
  late final WakeWordService _wakeWord;

  CommandMode _mode = CommandMode.query; // Default: Ask
  VoiceState _voiceState = VoiceState.idle;
  bool _isMuted = true; // Default: text only, no auto TTS
  bool _isSynthesizing = false;
  bool _autoStopActive = false;
  bool _sheetOpen = false;
  int _memoryCount = 0;
  int _recordingSeconds = 0;
  int _requestToken = 0;
  String? _playingEntryId;
  String? _pendingSave;
  String? _error;
  String? _activeRecordingPath;
  Timer? _recordTimer;
  StreamSubscription<void>? _playerCompleteSub;
  StreamSubscription<Amplitude>? _ampSub;
  final List<ConversationEntry> _history = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();

    _wakeWord = WakeWordService(
      onWake: () => unawaited(_startRecording(autoStopOnSilence: true)),
      onStateChanged: () {
        if (mounted) setState(() {});
      },
    );

    _playerCompleteSub = _player.onPlayerComplete.listen((_) {
      if (!mounted) return;
      setState(() {
        _playingEntryId = null;
        if (_voiceState == VoiceState.speaking) {
          _voiceState = VoiceState.idle;
        }
      });
      _syncWakePaused();
    });

    _initBackend();
    unawaited(_wakeWord.initialize());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _wakeWord.setForeground(state == AppLifecycleState.resumed);
  }

  void _syncWakePaused() {
    _wakeWord.setPaused(
      _voiceState != VoiceState.idle || _isSynthesizing || _sheetOpen,
    );
  }

  Future<void> _initBackend() async {
    final savedUrl = await ApiService.loadSavedUrl();
    if (!mounted) return;
    if (savedUrl.isEmpty) {
      setState(() {});
      return;
    }
    await _api.saveBaseUrl(savedUrl);
    if (!mounted) return;
    setState(() {});
    await _refreshMemoryCount();
  }

  Future<void> _refreshMemoryCount() async {
    if (!_api.hasUrl) return;
    try {
      final items = await _api.listMemories();
      if (!mounted) return;
      setState(() => _memoryCount = items.length);
    } catch (_) {
      // Leave count unchanged if backend is temporarily unreachable
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _requestToken += 1;
    _recordTimer?.cancel();
    _ampSub?.cancel();
    _playerCompleteSub?.cancel();
    _wakeWord.dispose();
    _pulseController.dispose();
    _inputController.dispose();
    _confirmController.dispose();
    _recorder.dispose();
    _player.dispose();
    _cleanupRecordingFile();
    super.dispose();
  }

  void _stopSilenceDetector() {
    _ampSub?.cancel();
    _ampSub = null;
    if (_autoStopActive && mounted) {
      setState(() => _autoStopActive = false);
    } else {
      _autoStopActive = false;
    }
  }

  void _cleanupRecordingFile([String? path]) {
    final target = path ?? _activeRecordingPath;
    if (target == null) return;
    if (target == _activeRecordingPath) _activeRecordingPath = null;
    try {
      final file = File(target);
      if (file.existsSync()) file.deleteSync();
    } catch (_) {
      // Ignore cleanup errors
    }
  }

  Future<void> _openSettings() async {
    _sheetOpen = true;
    _syncWakePaused();
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SettingsSheet(
        api: _api,
        onSaved: () {
          setState(() => _error = null);
          unawaited(_refreshMemoryCount());
        },
      ),
    );
    _sheetOpen = false;
    _syncWakePaused();
  }

  Future<void> _openMemories() async {
    if (!_ensureBackendConfigured()) return;
    _sheetOpen = true;
    _syncWakePaused();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MemoriesSheet(
        api: _api,
        onCountChanged: (count) {
          if (mounted) {
            setState(() => _memoryCount = count);
          }
        },
      ),
    );
    _sheetOpen = false;
    _syncWakePaused();
  }

  bool _ensureBackendConfigured() {
    if (_api.hasUrl) return true;
    setState(() {
      _error = 'Set your Backend URL in Settings before using WhereIsIt.';
    });
    unawaited(_openSettings());
    return false;
  }

  Future<void> _stopPlayback() async {
    _requestToken += 1;
    await _player.stop();
    if (!mounted) return;
    setState(() {
      _isSynthesizing = false;
      _playingEntryId = null;
      if (_voiceState == VoiceState.speaking) {
        _voiceState = VoiceState.idle;
      }
    });
    _syncWakePaused();
  }

  Future<void> _cancelAll() async {
    _requestToken += 1;
    _recordTimer?.cancel();
    _recordTimer = null;
    _stopSilenceDetector();

    if (_voiceState == VoiceState.listening) {
      try {
        await _recorder.cancel();
      } catch (_) {}
      _cleanupRecordingFile();
    }

    await _player.stop();
    if (!mounted) return;
    setState(() {
      _recordingSeconds = 0;
      _isSynthesizing = false;
      _playingEntryId = null;
      _error = null;
      _voiceState = VoiceState.idle;
    });
    _syncWakePaused();
  }

  Future<void> _speak(
    String text, {
    required String entryId,
    bool ignoreMute = false,
  }) async {
    if (!ignoreMute && _isMuted) {
      if (mounted) {
        setState(() {
          _isSynthesizing = false;
          _playingEntryId = null;
          _voiceState = VoiceState.idle;
        });
        _syncWakePaused();
      }
      return;
    }

    final token = ++_requestToken;
    await _player.stop();
    if (!mounted) return;
    setState(() {
      _playingEntryId = entryId;
      _isSynthesizing = true;
      _voiceState = VoiceState.processing;
    });
    _syncWakePaused();

    try {
      final bytes = await _api.synthesizeSpeech(text);
      if (!mounted || token != _requestToken) return;
      setState(() {
        _isSynthesizing = false;
        _voiceState = VoiceState.speaking;
      });
      await _player.play(BytesSource(bytes));
    } catch (err) {
      if (!mounted || token != _requestToken) return;
      setState(() {
        _isSynthesizing = false;
        _playingEntryId = null;
        _error = err.toString().replaceFirst('Exception: ', '');
        _voiceState = VoiceState.idle;
      });
      _syncWakePaused();
    }
  }

  Future<void> _handleReplay(String entryId, String text) async {
    if ((_voiceState == VoiceState.speaking || _isSynthesizing) &&
        _playingEntryId == entryId) {
      await _stopPlayback();
      return;
    }
    if (!_ensureBackendConfigured()) return;
    setState(() => _error = null);
    await _speak(text, entryId: entryId, ignoreMute: true);
  }

  void _recordEntry(String fallbackPrompt, VoiceCommandResponse res) {
    final entry = ConversationEntry(
      id: '${DateTime.now().microsecondsSinceEpoch}',
      prompt: (res.transcript != null && res.transcript!.trim().isNotEmpty)
          ? res.transcript!.trim()
          : fallbackPrompt,
      action: res.action,
      reply: res.reply,
      sources: res.sources,
      createdAt: DateTime.now(),
    );

    setState(() {
      _history.insert(0, entry);
    });
    if (res.isSaved) {
      unawaited(_refreshMemoryCount());
    }
    unawaited(_speak(res.reply, entryId: entry.id));
  }

  Future<void> _toggleMic() async {
    if (_voiceState == VoiceState.idle) {
      await _startRecording();
    } else if (_voiceState == VoiceState.listening) {
      await _stopRecordingAndSend();
    } else if (_voiceState == VoiceState.speaking) {
      await _stopPlayback();
    }
  }

  Future<void> _startRecording({bool autoStopOnSilence = false}) async {
    if (!_ensureBackendConfigured()) return;
    await _stopPlayback();
    _stopSilenceDetector();

    _wakeWord.setPaused(true);

    final hasPerm = await _recorder.hasPermission();
    if (!hasPerm) {
      if (!mounted) return;
      setState(() {
        _error = 'Microphone permission is required to record voice commands.';
      });
      _syncWakePaused();
      return;
    }

    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/whereisit_${DateTime.now().millisecondsSinceEpoch}.m4a';
    _activeRecordingPath = path;

    try {
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: path,
      );
      if (!mounted) return;
      setState(() {
        _pendingSave = null;
        _error = null;
        _recordingSeconds = 0;
        _autoStopActive = autoStopOnSilence;
        _voiceState = VoiceState.listening;
      });
      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _recordingSeconds += 1);
      });

      if (autoStopOnSilence) {
        final startedAt = DateTime.now();
        var hasSpoken = false;
        var lastSpeechAt = startedAt;

        _ampSub = _recorder
            .onAmplitudeChanged(const Duration(milliseconds: 120))
            .listen((amp) {
          if (_voiceState != VoiceState.listening || !mounted) return;
          final now = DateTime.now();
          if (now.difference(startedAt) < _vadStartupGrace) return;

          if (amp.current >= _vadSpeechDbThreshold) {
            hasSpoken = true;
            lastSpeechAt = now;
          } else if (hasSpoken &&
              now.difference(lastSpeechAt) >= _vadSilenceStop) {
            _stopSilenceDetector();
            unawaited(_stopRecordingAndSend());
          } else if (!hasSpoken &&
              now.difference(startedAt) >= _vadNoSpeechCancel) {
            unawaited(_cancelAll());
          }
        });
      }
    } catch (err) {
      _cleanupRecordingFile(path);
      if (!mounted) return;
      setState(() {
        _error = 'Could not start recording: $err';
        _autoStopActive = false;
        _voiceState = VoiceState.idle;
      });
      _syncWakePaused();
    }
  }

  Future<void> _stopRecordingAndSend() async {
    _recordTimer?.cancel();
    _recordTimer = null;
    _stopSilenceDetector();

    String? recordedPath;
    try {
      recordedPath = await _recorder.stop();
    } catch (_) {
      recordedPath = _activeRecordingPath;
    }

    final path = recordedPath ?? _activeRecordingPath;
    if (path == null || !File(path).existsSync()) {
      setState(() {
        _recordingSeconds = 0;
        _error = 'No audio was captured. Please try again.';
        _voiceState = VoiceState.idle;
      });
      _syncWakePaused();
      return;
    }

    final token = ++_requestToken;
    setState(() {
      _recordingSeconds = 0;
      _error = null;
      _voiceState = VoiceState.processing;
    });
    _syncWakePaused();

    try {
      if (_mode == CommandMode.save) {
        final transcript = await _api.transcribeOnly(path);
        if (!mounted || token != _requestToken) return;
        _confirmController.text = transcript;
        setState(() {
          _pendingSave = transcript;
          _voiceState = VoiceState.idle;
        });
        _syncWakePaused();
      } else {
        final res = await _api.transcribeAndRun(filePath: path, mode: _mode);
        if (!mounted || token != _requestToken) return;
        _recordEntry('(Voice command)', res);
      }
    } catch (err) {
      if (!mounted || token != _requestToken) return;
      setState(() {
        _error = err.toString().replaceFirst('Exception: ', '');
        _voiceState = VoiceState.idle;
      });
      _syncWakePaused();
    } finally {
      _cleanupRecordingFile(path);
    }
  }

  Future<void> _submitTextCommand() async {
    final text = _inputController.text.trim();
    if (text.isEmpty || _voiceState == VoiceState.processing) return;
    if (!_ensureBackendConfigured()) return;

    _inputController.clear();
    FocusScope.of(context).unfocus();

    if (_mode == CommandMode.save) {
      _confirmController.text = text;
      setState(() {
        _error = null;
        _pendingSave = text;
      });
      return;
    }

    final token = ++_requestToken;
    await _stopPlayback();
    setState(() {
      _error = null;
      _voiceState = VoiceState.processing;
    });
    _syncWakePaused();

    try {
      final res = await _api.sendVoiceCommand(text: text, mode: _mode);
      if (!mounted || token != _requestToken) return;
      _recordEntry(text, res);
    } catch (err) {
      if (!mounted || token != _requestToken) return;
      setState(() {
        _error = err.toString().replaceFirst('Exception: ', '');
        _voiceState = VoiceState.idle;
      });
      _syncWakePaused();
    }
  }

  Future<void> _confirmSave() async {
    final text = _confirmController.text.trim();
    if (text.isEmpty) return;

    final token = ++_requestToken;
    setState(() {
      _pendingSave = null;
      _error = null;
      _voiceState = VoiceState.processing;
    });
    _syncWakePaused();

    try {
      final res = await _api.sendVoiceCommand(
        text: text,
        mode: CommandMode.save,
      );
      if (!mounted || token != _requestToken) return;
      _recordEntry(text, res);
    } catch (err) {
      if (!mounted || token != _requestToken) return;
      setState(() {
        _error = err.toString().replaceFirst('Exception: ', '');
        _voiceState = VoiceState.idle;
      });
      _syncWakePaused();
    }
  }

  String _formatDuration(int totalSeconds) {
    final mins = totalSeconds ~/ 60;
    final secs = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  Color _stateAccent() {
    switch (_voiceState) {
      case VoiceState.listening:
        return const Color(0xFF34D399);
      case VoiceState.processing:
        return const Color(0xFFFBBF24);
      case VoiceState.speaking:
        return const Color(0xFF38BDF8);
      case VoiceState.idle:
        return const Color(0xFF71717A);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = _stateAccent();
    final isSaveMode = _mode == CommandMode.save;

    return Scaffold(
      backgroundColor: const Color(0xFF09090B),
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(accent),
            if (!_api.hasUrl) _buildSetupBanner(),
            if (_error != null) _buildErrorBanner(),
            if (_pendingSave != null) _buildConfirmSaveCard(),
            Expanded(
              child: ConversationFeed(
                entries: _history,
                playingEntryId: _playingEntryId,
                onReplay: (id, text) => unawaited(_handleReplay(id, text)),
              ),
            ),
            const SizedBox(height: 8),
            _buildModeSwitch(isSaveMode),
            const SizedBox(height: 16),
            _buildMicArea(accent),
            _buildInputBar(isSaveMode),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(Color accent) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
      child: Row(
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 9),
          const Text(
            'WhereIsIt',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.3,
              color: Color(0xFFF4F4F5),
            ),
          ),
          const Spacer(),
          IconButton(
            onPressed: () {
              _wakeWord.setEnabled(!_wakeWord.isEnabled);
              setState(() {});
            },
            tooltip: _wakeWord.isEnabled
                ? 'Disable wake word (${WakeWordService.phraseLabel})'
                : 'Enable wake word (${WakeWordService.phraseLabel})',
            icon: Icon(
              _wakeWord.isEnabled ? Icons.hearing : Icons.hearing_disabled,
              color: _wakeWord.isActive
                  ? const Color(0xFF34D399)
                  : _wakeWord.isEnabled
                      ? const Color(0xFFFBBF24)
                      : const Color(0xFF71717A),
            ),
          ),
          IconButton(
            onPressed: () {
              setState(() => _isMuted = !_isMuted);
              if (_isMuted) unawaited(_stopPlayback());
            },
            tooltip: _isMuted ? 'Unmute voice replies' : 'Mute voice replies',
            icon: Icon(
              _isMuted ? Icons.volume_off_outlined : Icons.volume_up_outlined,
              color: _isMuted
                  ? const Color(0xFF71717A)
                  : const Color(0xFF7DD3FC),
            ),
          ),
          TextButton.icon(
            onPressed: () => unawaited(_openMemories()),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFE4E4E7),
              backgroundColor: const Color(0xFF18181B),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
                side: const BorderSide(color: Color(0xFF27272A)),
              ),
            ),
            icon: const Icon(Icons.menu_book_outlined, size: 16),
            label: Text(
              '$_memoryCount',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 2),
          Stack(
            alignment: Alignment.center,
            children: [
              IconButton(
                onPressed: () => unawaited(_openSettings()),
                tooltip: 'Backend URL settings',
                icon: const Icon(
                  Icons.settings_outlined,
                  color: Color(0xFFA1A1AA),
                ),
              ),
              Positioned(
                top: 10,
                right: 10,
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: _api.hasUrl
                        ? const Color(0xFF34D399)
                        : const Color(0xFFFBBF24),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSetupBanner() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF451A03).withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFFBBF24).withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Add your Backend URL to start using WhereIsIt.',
              style: TextStyle(fontSize: 12.5, color: Color(0xFFFDE68A)),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () => unawaited(_openSettings()),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFFEF3C7),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text(
              'Configure',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: const Color(0xFF4C0519).withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFFB7185).withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _error!,
              style: const TextStyle(fontSize: 12.5, color: Color(0xFFFECDD3)),
            ),
          ),
          IconButton(
            onPressed: () => setState(() => _error = null),
            icon: const Icon(Icons.close, size: 17, color: Color(0xFFFDA4AF)),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _buildConfirmSaveCard() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF18181B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF34D399).withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Save this to your memory?',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF6EE7B7),
                ),
              ),
              Text(
                'Editable',
                style: TextStyle(fontSize: 11, color: Color(0xFF71717A)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _confirmController,
            maxLines: 2,
            minLines: 1,
            style: const TextStyle(fontSize: 14, color: Color(0xFFF4F4F5)),
            decoration: InputDecoration(
              filled: true,
              fillColor: const Color(0xFF09090B),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFF3F3F46)),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OutlinedButton(
                onPressed: () => setState(() => _pendingSave = null),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFD4D4D8),
                  side: const BorderSide(color: Color(0xFF3F3F46)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => unawaited(_confirmSave()),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF34D399),
                  foregroundColor: const Color(0xFF09090B),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                child: const Text(
                  'Confirm Save',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildModeSwitch(bool isSaveMode) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF18181B),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFF27272A)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Save',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: isSaveMode
                  ? const Color(0xFF6EE7B7)
                  : const Color(0xFF71717A),
            ),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: () => setState(() {
              _mode = isSaveMode ? CommandMode.query : CommandMode.save;
            }),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 50,
              height: 28,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                color: isSaveMode
                    ? const Color(0xFF10B981).withValues(alpha: 0.25)
                    : const Color(0xFF38BDF8).withValues(alpha: 0.25),
                border: Border.all(
                  color: isSaveMode
                      ? const Color(0xFF34D399).withValues(alpha: 0.55)
                      : const Color(0xFF38BDF8).withValues(alpha: 0.55),
                ),
              ),
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 200),
                alignment:
                    isSaveMode ? Alignment.centerLeft : Alignment.centerRight,
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSaveMode
                        ? const Color(0xFF6EE7B7)
                        : const Color(0xFF7DD3FC),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            'Ask',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: !isSaveMode
                  ? const Color(0xFF7DD3FC)
                  : const Color(0xFF71717A),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMicArea(Color accent) {
    final statusLabel = switch (_voiceState) {
      VoiceState.listening => 'Recording… ${_formatDuration(_recordingSeconds)}',
      VoiceState.processing =>
        _isSynthesizing ? 'Generating voice…' : 'Transcribing & thinking…',
      VoiceState.speaking => 'Speaking…',
      VoiceState.idle => 'Tap to record',
    };

    return Column(
      children: [
        SizedBox(
          width: 132,
          height: 132,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (_voiceState == VoiceState.listening)
                AnimatedBuilder(
                  animation: _pulseController,
                  builder: (context, _) {
                    final t = _pulseController.value;
                    return Container(
                      width: 96 + t * 36,
                      height: 96 + t * 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFF34D399)
                              .withValues(alpha: (1 - t) * 0.65),
                          width: 2,
                        ),
                      ),
                    );
                  },
                ),
              if (_voiceState == VoiceState.processing)
                const SizedBox(
                  width: 112,
                  height: 112,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Color(0xFFFBBF24),
                    backgroundColor: Color(0xFF27272A),
                  ),
                ),
              GestureDetector(
                onTap: _voiceState == VoiceState.processing
                    ? null
                    : () => unawaited(_toggleMic()),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _voiceState == VoiceState.idle
                        ? const Color(0xFF18181B)
                        : accent.withValues(alpha: 0.16),
                    border: Border.all(
                      color: _voiceState == VoiceState.idle
                          ? const Color(0xFF3F3F46)
                          : accent.withValues(alpha: 0.85),
                      width: 1.5,
                    ),
                  ),
                  child: Icon(
                    _voiceState == VoiceState.speaking
                        ? Icons.graphic_eq
                        : _voiceState == VoiceState.processing
                            ? Icons.auto_awesome
                            : Icons.mic_none_rounded,
                    size: 38,
                    color: _voiceState == VoiceState.idle
                        ? const Color(0xFFF4F4F5)
                        : accent,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 82,
          child: Column(
            children: [
              SizedBox(
                height: 18,
                child: _voiceState == VoiceState.idle && _wakeWord.isActive
                    ? const Text(
                        'Listening for “${WakeWordService.phraseLabel}”',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF6EE7B7),
                        ),
                      )
                    : _voiceState == VoiceState.listening && _autoStopActive
                        ? const Text(
                            'Speak now — stops automatically on silence',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF6EE7B7),
                            ),
                          )
                        : null,
              ),
              const SizedBox(height: 2),
              Text(
                statusLabel,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFFD4D4D8),
                ),
              ),
              const SizedBox(height: 8),
              if (_voiceState != VoiceState.idle)
                SizedBox(
                  height: 32,
                  child: OutlinedButton(
                    onPressed: () => unawaited(_cancelAll()),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _voiceState == VoiceState.speaking
                          ? const Color(0xFF7DD3FC)
                          : const Color(0xFFD4D4D8),
                      side: BorderSide(
                        color: _voiceState == VoiceState.speaking
                            ? const Color(0xFF38BDF8).withValues(alpha: 0.45)
                            : const Color(0xFF3F3F46),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    child: Text(
                      _voiceState == VoiceState.speaking
                          ? 'Stop Speaking'
                          : 'Cancel',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildInputBar(bool isSaveMode) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
        decoration: BoxDecoration(
          color: const Color(0xFF18181B),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: const Color(0xFF27272A)),
        ),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _inputController,
                enabled: _voiceState != VoiceState.processing,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => unawaited(_submitTextCommand()),
                style: const TextStyle(fontSize: 14, color: Color(0xFFF4F4F5)),
                decoration: InputDecoration(
                  hintText: isSaveMode
                      ? 'Type a note to save…'
                      : 'Ask where you kept something…',
                  hintStyle: const TextStyle(
                    fontSize: 13.5,
                    color: Color(0xFF71717A),
                  ),
                  border: InputBorder.none,
                  isDense: true,
                ),
              ),
            ),
            IconButton.filled(
              onPressed: _voiceState == VoiceState.processing
                  ? null
                  : () => unawaited(_submitTextCommand()),
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xFFF4F4F5),
                foregroundColor: const Color(0xFF09090B),
                disabledBackgroundColor: const Color(0xFF27272A),
              ),
              icon: const Icon(Icons.send_rounded, size: 18),
              tooltip: 'Send',
            ),
          ],
        ),
      ),
    );
  }
}
