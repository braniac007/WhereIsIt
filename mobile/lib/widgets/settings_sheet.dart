import 'package:flutter/material.dart';

import '../api_service.dart';

class SettingsSheet extends StatefulWidget {
  const SettingsSheet({
    super.key,
    required this.api,
    required this.onSaved,
  });

  final ApiService api;
  final VoidCallback onSaved;

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  late final TextEditingController _controller;
  bool _testing = false;
  bool _saving = false;
  String? _statusMessage;
  bool _statusOk = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.api.baseUrl);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    final candidate = ApiService.normalizeUrl(_controller.text);
    if (candidate.isEmpty) {
      setState(() {
        _statusOk = false;
        _statusMessage = 'Enter a backend URL first.';
      });
      return;
    }

    setState(() {
      _testing = true;
      _statusMessage = null;
    });

    try {
      final ok = await widget.api.checkHealth(candidate);
      if (!mounted) return;
      setState(() {
        _statusOk = ok;
        _statusMessage = ok
            ? 'Connected to $candidate'
            : 'Server responded unexpectedly.';
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _statusOk = false;
        _statusMessage = err.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() => _testing = false);
      }
    }
  }

  Future<void> _save() async {
    final candidate = ApiService.normalizeUrl(_controller.text);
    setState(() => _saving = true);
    try {
      await widget.api.saveBaseUrl(candidate);
      widget.onSaved();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
      decoration: const BoxDecoration(
        color: Color(0xFF09090B),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: Color(0xFF27272A))),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFF3F3F46),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Backend Server URL',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFF4F4F5),
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(false),
                icon: const Icon(Icons.close, color: Color(0xFFA1A1AA)),
                tooltip: 'Close',
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.url,
            autocorrect: false,
            style: const TextStyle(color: Color(0xFFF4F4F5), fontSize: 14),
            decoration: InputDecoration(
              hintText: 'http://192.168.1.10:8000',
              hintStyle: const TextStyle(color: Color(0xFF71717A)),
              filled: true,
              fillColor: const Color(0xFF18181B),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 14,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xFF27272A)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xFF27272A)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xFF38BDF8)),
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Examples:\n'
            '• Android emulator: http://10.0.2.2:8000\n'
            '• iOS simulator: http://127.0.0.1:8000\n'
            '• Phone on Wi-Fi: http://<computer-ip>:8000\n'
            '• Deployed server: https://yourdomain.com',
            style: TextStyle(
              fontSize: 12,
              height: 1.45,
              color: Color(0xFF71717A),
            ),
          ),
          if (_statusMessage != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: _statusOk
                    ? const Color(0xFF064E3B).withValues(alpha: 0.45)
                    : const Color(0xFF4C0519).withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _statusOk
                      ? const Color(0xFF34D399).withValues(alpha: 0.4)
                      : const Color(0xFFFB7185).withValues(alpha: 0.4),
                ),
              ),
              child: Text(
                _statusMessage!,
                style: TextStyle(
                  fontSize: 12.5,
                  color: _statusOk
                      ? const Color(0xFF6EE7B7)
                      : const Color(0xFFFDA4AF),
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _testing || _saving ? null : _testConnection,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFE4E4E7),
                    side: const BorderSide(color: Color(0xFF3F3F46)),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  child: _testing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Color(0xFFE4E4E7),
                          ),
                        )
                      : const Text('Test Connection'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: _saving || _testing ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFF4F4F5),
                    foregroundColor: const Color(0xFF09090B),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  child: const Text(
                    'Save URL',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
