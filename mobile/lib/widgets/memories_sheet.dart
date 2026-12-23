import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../api_service.dart';
import '../models.dart';

class MemoriesSheet extends StatefulWidget {
  const MemoriesSheet({
    super.key,
    required this.api,
    required this.onCountChanged,
  });

  final ApiService api;
  final ValueChanged<int> onCountChanged;

  @override
  State<MemoriesSheet> createState() => _MemoriesSheetState();
}

class _MemoriesSheetState extends State<MemoriesSheet> {
  List<MemoryItem> _memories = [];
  bool _loading = true;
  String? _error;
  String? _deletingId;

  @override
  void initState() {
    super.initState();
    _loadMemories();
  }

  Future<void> _loadMemories() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final items = await widget.api.listMemories();
      if (!mounted) return;
      setState(() {
        _memories = items;
        _loading = false;
      });
      widget.onCountChanged(items.length);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _deleteMemory(String id) async {
    setState(() {
      _deletingId = id;
      _error = null;
    });
    try {
      await widget.api.deleteMemory(id);
      if (!mounted) return;
      setState(() {
        _memories.removeWhere((item) => item.id == id);
      });
      widget.onCountChanged(_memories.length);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() => _deletingId = null);
      }
    }
  }

  String _formatDate(String iso) {
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return iso;
    return DateFormat('MMM d, y · h:mm a').format(parsed.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.78,
      decoration: const BoxDecoration(
        color: Color(0xFF09090B),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: Color(0xFF27272A))),
      ),
      child: Column(
        children: [
          const SizedBox(height: 12),
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFF3F3F46),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
            child: Row(
              children: [
                const Text(
                  'Saved Memories',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFF4F4F5),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF27272A),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${_memories.length}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFD4D4D8),
                    ),
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close, color: Color(0xFFA1A1AA)),
                  tooltip: 'Close',
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFF27272A)),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadMemories,
              color: const Color(0xFFF4F4F5),
              backgroundColor: const Color(0xFF18181B),
              child: _buildBody(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _memories.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFFD4D4D8)),
      );
    }

    if (_error != null && _memories.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 48),
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFFDA4AF), fontSize: 13.5),
          ),
          const SizedBox(height: 16),
          Center(
            child: OutlinedButton(
              onPressed: _loadMemories,
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFF4F4F5),
                side: const BorderSide(color: Color(0xFF3F3F46)),
              ),
              child: const Text('Retry'),
            ),
          ),
        ],
      );
    }

    if (_memories.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(32),
        children: const [
          SizedBox(height: 60),
          Text(
            'No saved memories yet',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFFD4D4D8),
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
          SizedBox(height: 8),
          Text(
            'Switch to Save, speak or type a note, and WhereIsIt will keep it here.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFF71717A), fontSize: 13),
          ),
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _memories.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final memory = _memories[index];
        final isDeleting = _deletingId == memory.id;
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF18181B).withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF27272A)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                memory.text,
                style: const TextStyle(
                  color: Color(0xFFF4F4F5),
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _formatDate(memory.createdAt),
                      style: const TextStyle(
                        color: Color(0xFF71717A),
                        fontSize: 12,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed:
                        isDeleting ? null : () => _deleteMemory(memory.id),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFA1A1AA),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.delete_outline, size: 16),
                    label: Text(
                      isDeleting ? 'Deleting…' : 'Delete',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
