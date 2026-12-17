import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../models/memory.dart';
import '../theme/app_theme.dart';
import '../utils/memory_text_utils.dart';

/// Displays a clean, content-sized archival bottom sheet of memories with
/// image thumbnails, cleaned subject titles, muted metadata, hairline dividers,
/// and subtle navigation chevrons.
Future<void> showMemoryListSheet(
  BuildContext context, {
  required String title,
  required List<Memory> memories,
  required ValueChanged<Memory> onSelectMemory,
}) {
  final countLabel =
      '${memories.length} ${memories.length == 1 ? 'memory' : 'memories'}';

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surfaceContainerLowest,
    showDragHandle: false,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      final maxHeight = MediaQuery.of(ctx).size.height * 0.82;
      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 6),
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppTheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 12, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.titleSm.copyWith(fontSize: 22),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            countLabel,
                            style: GoogleFonts.newsreader(
                              fontSize: 12.5,
                              color: AppTheme.outline,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: AppTheme.onSurfaceVariant,
                      ),
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: AppTheme.outlineVariant),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  itemCount: memories.length,
                  separatorBuilder: (_, __) => const Divider(
                    height: 1,
                    indent: 84,
                    endIndent: 20,
                    color: AppTheme.outlineVariant,
                  ),
                  itemBuilder: (_, index) {
                    final m = memories[index];
                    return _MemorySheetRow(
                      memory: m,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        onSelectMemory(m);
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
}

class MemoryThumbnail extends StatelessWidget {
  final Memory memory;
  final double size;
  final double radius;

  const MemoryThumbnail({
    super.key,
    required this.memory,
    this.size = 50,
    this.radius = 10,
  });

  @override
  Widget build(BuildContext context) {
    final isVisual = (memory.type == MemoryType.photo ||
            memory.type == MemoryType.screenshot) &&
        memory.mediaPaths.isNotEmpty;
    final imageFile = isVisual ? File(memory.mediaPaths.first) : null;

    if (imageFile != null) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: AppTheme.outlineVariant, width: 1),
          color: AppTheme.surfaceContainerLow,
        ),
        clipBehavior: Clip.antiAlias,
        child: Image.file(
          imageFile,
          fit: BoxFit.cover,
          cacheWidth: (size * 3).round(),
          errorBuilder: (_, __, ___) => _fallbackIcon(),
        ),
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppTheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: AppTheme.outlineVariant, width: 1),
      ),
      alignment: Alignment.center,
      child: _fallbackIcon(),
    );
  }

  Widget _fallbackIcon() {
    return Icon(
      AppTheme.getMemoryTypeIcon(memory.type.name),
      size: size * 0.42,
      color: AppTheme.getMemoryTypeColor(memory.type.name),
    );
  }
}

class _MemorySheetRow extends StatelessWidget {
  final Memory memory;
  final VoidCallback onTap;

  const _MemorySheetRow({required this.memory, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final title = MemoryTextUtils.cleanSubjectTitle(
      memory.title,
      userNote: memory.content,
      fallback: AppTheme.getMemoryTypeLabel(memory.type.name),
    );
    final metaParts = <String>[
      AppTheme.getMemoryTypeLabel(memory.type.name),
      DateFormat('MMM d, yyyy').format(memory.createdAt),
    ];

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
          child: Row(
            children: [
              MemoryThumbnail(memory: memory, size: 50, radius: 10),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.newsreader(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.onSurface,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      metaParts.join('  •  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.newsreader(
                        fontSize: 12.5,
                        color: AppTheme.outline,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppTheme.outline.withValues(alpha: 0.7),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
