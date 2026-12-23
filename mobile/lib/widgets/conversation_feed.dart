import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models.dart';

class ConversationFeed extends StatelessWidget {
  const ConversationFeed({
    super.key,
    required this.entries,
    required this.playingEntryId,
    required this.onReplay,
  });

  final List<ConversationEntry> entries;
  final String? playingEntryId;
  final void Function(String entryId, String text) onReplay;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            'Ask where you kept something, or switch to Save to store a new note.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFF71717A), fontSize: 13.5, height: 1.45),
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: entries.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final entry = entries[index];
        return _ConversationCard(
          entry: entry,
          isPlaying: playingEntryId == entry.id,
          onReplay: onReplay,
        );
      },
    );
  }
}

class _ConversationCard extends StatefulWidget {
  const _ConversationCard({
    required this.entry,
    required this.isPlaying,
    required this.onReplay,
  });

  final ConversationEntry entry;
  final bool isPlaying;
  final void Function(String entryId, String text) onReplay;

  @override
  State<_ConversationCard> createState() => _ConversationCardState();
}

class _ConversationCardState extends State<_ConversationCard> {
  bool _sourcesOpen = false;

  String _formatTime(DateTime dt) {
    return DateFormat('MMM d · h:mm a').format(dt.toLocal());
  }

  String _formatIso(String iso) {
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return iso;
    return DateFormat('MMM d · h:mm a').format(parsed.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final isSaved = entry.isSaved;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF18181B).withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF27272A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  '“${entry.prompt}”',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFFA1A1AA),
                    height: 1.35,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: isSaved
                      ? const Color(0xFF10B981).withValues(alpha: 0.16)
                      : const Color(0xFF38BDF8).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: isSaved
                        ? const Color(0xFF34D399).withValues(alpha: 0.35)
                        : const Color(0xFF38BDF8).withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  isSaved ? 'Saved' : 'Answered',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isSaved
                        ? const Color(0xFF6EE7B7)
                        : const Color(0xFF7DD3FC),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            entry.reply,
            style: const TextStyle(
              fontSize: 14.5,
              color: Color(0xFFF4F4F5),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          const Divider(height: 1, color: Color(0xFF27272A)),
          const SizedBox(height: 8),
          Row(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => widget.onReplay(entry.id, entry.reply),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF09090B).withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: const Color(0xFF27272A)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        widget.isPlaying ? Icons.stop : Icons.volume_up_outlined,
                        size: 14,
                        color: widget.isPlaying
                            ? const Color(0xFF7DD3FC)
                            : const Color(0xFFA1A1AA),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        widget.isPlaying ? 'Stop' : 'Replay',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFFD4D4D8),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (!isSaved) ...[
                const SizedBox(width: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => setState(() => _sourcesOpen = !_sourcesOpen),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF09090B).withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: const Color(0xFF27272A)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          entry.sources.isEmpty
                              ? 'Sources'
                              : 'Sources (${entry.sources.length})',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFFD4D4D8),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          _sourcesOpen
                              ? Icons.keyboard_arrow_up
                              : Icons.keyboard_arrow_down,
                          size: 15,
                          color: const Color(0xFFA1A1AA),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const Spacer(),
              Text(
                _formatTime(entry.createdAt),
                style: const TextStyle(fontSize: 11, color: Color(0xFF71717A)),
              ),
            ],
          ),
          if (!isSaved && _sourcesOpen) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF09090B).withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF27272A)),
              ),
              child: entry.sources.isEmpty
                  ? const Text(
                      'No saved notes were retrieved for this answer.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF71717A)),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (int i = 0; i < entry.sources.length; i++) ...[
                          if (i > 0)
                            const Divider(height: 14, color: Color(0xFF27272A)),
                          Text(
                            entry.sources[i].text,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFFD4D4D8),
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _formatIso(entry.sources[i].createdAt),
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: Color(0xFF71717A),
                                ),
                              ),
                              Text(
                                '${(entry.sources[i].score * 100).round()}% match',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: Color(0xFF71717A),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
            ),
          ],
        ],
      ),
    );
  }
}
