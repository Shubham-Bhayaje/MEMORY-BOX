import 'dart:async';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../database/db_helper.dart';
import '../models/memory.dart';
import '../services/home_widget_service.dart';
import '../services/reminder_service.dart';
import '../theme/app_theme.dart';
import '../utils/memory_links.dart';
import '../utils/memory_text_utils.dart';
import 'add_memory_sheet.dart';
import 'share_card_page.dart';
import 'text_reader_page.dart';

class MemoryPreviewPage extends StatefulWidget {
  final Memory memory;
  final VoidCallback? onChanged;

  const MemoryPreviewPage({
    super.key,
    required this.memory,
    this.onChanged,
  });

  @override
  State<MemoryPreviewPage> createState() => _MemoryPreviewPageState();
}

class _MemoryPreviewPageState extends State<MemoryPreviewPage> {
  final _dbHelper = DBHelper();
  final _audioPlayer = AudioPlayer();
  late Memory _memory;
  List<Memory> _relatedMemories = [];
  int _photoIndex = 0;

  bool _isPlaying = false;
  bool _noteExpanded = false;
  bool _ocrExpanded = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _durSub;

  @override
  void initState() {
    super.initState();
    _memory = widget.memory;
    _initAudioListeners();
    _loadRelated();
  }

  void _initAudioListeners() {
    _stateSub = _audioPlayer.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() => _isPlaying = state == PlayerState.playing);
    });
    _posSub = _audioPlayer.onPositionChanged.listen((pos) {
      if (!mounted) return;
      setState(() => _position = pos);
    });
    _durSub = _audioPlayer.onDurationChanged.listen((dur) {
      if (!mounted) return;
      setState(() => _duration = dur);
    });
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _audioPlayer.dispose();
    super.dispose();
  }

  Future<void> _reloadMemory() async {
    try {
      final latest = await _dbHelper.getMemoryById(_memory.id);
      if (!mounted) return;
      if (latest == null) {
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        _memory = latest;
        _photoIndex = 0;
      });
      await _loadRelated();
    } catch (_) {}
  }

  Future<void> _loadRelated() async {
    try {
      final all = await _dbHelper.getMemories();
      final related = MemoryLinks.findRelatedMemories(_memory, all, limit: 3);
      if (!mounted) return;
      setState(() => _relatedMemories = related);
    } catch (_) {}
  }

  Future<void> _toggleAudio() async {
    final path = _memory.mediaPath;
    if (path == null || path.isEmpty) return;
    if (_isPlaying) {
      await _audioPlayer.stop();
      return;
    }
    await _audioPlayer.play(DeviceFileSource(path));
  }

  Future<void> _togglePin() async {
    final next = !_memory.isPinned;
    await _dbHelper.togglePin(_memory.id, next);
    unawaited(HomeWidgetService.instance.refreshWidget());
    widget.onChanged?.call();
    if (!mounted) return;
    setState(() => _memory = _memory.copyWith(isPinned: next));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(next ? 'Memory pinned to top.' : 'Memory unpinned.'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _toggleDontResurface() async {
    final next = !_memory.dontResurface;
    await _dbHelper.toggleDontResurface(_memory.id, next);
    widget.onChanged?.call();
    if (!mounted) return;
    setState(() => _memory = _memory.copyWith(dontResurface: next));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          next
              ? 'Hidden from "From your past" and Recall suggestions.'
              : 'Memory can resurface again.',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _openEdit() async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AddMemorySheet(
        memoryToEdit: _memory,
        onOpenRelated: (related) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => MemoryPreviewPage(
                memory: related,
                onChanged: widget.onChanged,
              ),
            ),
          );
        },
        onMemoryAdded: () {
          widget.onChanged?.call();
          _reloadMemory();
        },
      ),
    );
    await _reloadMemory();
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Memory?'),
        content: Text('Delete "${_memory.title}" permanently?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _dbHelper.deleteMemory(_memory.id);
    if (_memory.reminderAt != null) {
      await ReminderService.instance.cancelReminder(_memory.id);
    }
    unawaited(HomeWidgetService.instance.refreshWidget());
    widget.onChanged?.call();
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  void _openFullImage(String path) {
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            elevation: 0,
          ),
          body: Center(
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 5.0,
              child: Image.file(
                File(path),
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.broken_image_rounded,
                  color: Colors.white54,
                  size: 64,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openUrl(String rawUrl) async {
    final trimmed = rawUrl.trim();
    final uri = MemoryTextUtils.normalizeExternalUri(trimmed);
    var launched = false;
    if (uri != null) {
      try {
        launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {}
      if (!launched) {
        try {
          launched = await launchUrl(uri, mode: LaunchMode.platformDefault);
        } catch (_) {}
      }
    }
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text("Couldn't open link"),
          action: trimmed.isNotEmpty
              ? SnackBarAction(
                  label: 'Copy',
                  onPressed: () => _copyText(trimmed, 'Link'),
                )
              : null,
        ),
      );
    }
  }

  String _formatDuration(Duration d) {
    final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final m = _memory;
    final typeColor = AppTheme.getMemoryTypeColor(m.type.name);
    final typeLabel = AppTheme.getMemoryTypeLabel(m.type.name);
    final dateStr =
        DateFormat('EEEE, MMM d, yyyy · h:mm a').format(m.createdAt);
    final hasImages = (m.type == MemoryType.photo ||
            m.type == MemoryType.screenshot) &&
        m.mediaPaths.isNotEmpty;
    final isVoice = m.type == MemoryType.voice &&
        m.mediaPath != null &&
        m.mediaPath!.isNotEmpty;

    final rawTitle = m.title.trim();
    final isUntitled = rawTitle.isEmpty ||
        rawTitle.toLowerCase().startsWith('untitled') ||
        rawTitle.toLowerCase() == 'auto-captured screenshot';
    final displayTitle = isUntitled
        ? MemoryTextUtils.cleanSubjectTitle(
            m.aiAnalysis?.title.isNotEmpty == true
                ? m.aiAnalysis!.title
                : (m.aiAnalysis?.description ?? ''),
            userNote: m.content.trim(),
            fallback: rawTitle.isNotEmpty ? rawTitle : 'Memory',
          )
        : MemoryTextUtils.cleanSubjectTitle(rawTitle, fallback: rawTitle);

    final ai = m.aiAnalysis;
    final parsed = _extractDisplaySections(m, displayTitle);
    final showRegularAiCard = ai != null &&
        !ai.hasStructuredVoice &&
        (parsed.summary.isNotEmpty ||
            parsed.ocrText.isNotEmpty ||
            ai.extractedUrls.isNotEmpty);

    return Scaffold(
      backgroundColor: AppTheme.surface,
      appBar: AppBar(
        backgroundColor: AppTheme.surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        foregroundColor: AppTheme.primary,
        title: Text(
          typeLabel,
          style: AppTheme.titleSm.copyWith(fontSize: 17),
        ),
        actions: [
          IconButton(
            tooltip: m.isPinned ? 'Unpin' : 'Pin to top',
            icon: Icon(
              m.isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
              color: m.isPinned ? AppTheme.secondary : AppTheme.onSurfaceVariant,
            ),
            onPressed: _togglePin,
          ),
          IconButton(
            tooltip: 'Edit memory',
            icon: const Icon(Icons.edit_outlined),
            onPressed: _openEdit,
          ),
          IconButton(
            tooltip: 'Share as card',
            icon: const Icon(Icons.ios_share_rounded),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ShareCardPage(memory: _memory),
                ),
              );
            },
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'resurface') {
                _toggleDontResurface();
              } else if (value == 'delete') {
                _confirmDelete();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'resurface',
                child: Row(
                  children: [
                    Icon(
                      m.dontResurface
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 18,
                      color: AppTheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      m.dontResurface ? 'Allow resurfacing' : "Don't resurface",
                    ),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'delete',
                child: Row(
                  children: [
                    Icon(Icons.delete_rounded, size: 18, color: AppTheme.error),
                    SizedBox(width: 8),
                    Text('Delete', style: TextStyle(color: AppTheme.error)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Type & status badges
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: typeColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      typeLabel,
                      style: AppTheme.labelCaps.copyWith(
                        color: typeColor,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (m.isPinned)
                    _statusBadge(
                      icon: Icons.push_pin_rounded,
                      label: 'Pinned',
                      color: AppTheme.secondary,
                    ),
                  if (m.dontResurface)
                    _statusBadge(
                      icon: Icons.visibility_off_outlined,
                      label: 'No resurface',
                      color: AppTheme.onSurfaceVariant,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                displayTitle,
                style: AppTheme.headlineMdMobile.copyWith(fontSize: 24),
              ),
              const SizedBox(height: 6),
              Text(
                dateStr,
                style: AppTheme.bodyMd.copyWith(
                  fontSize: 12.5,
                  color: AppTheme.outline,
                ),
              ),
              if (m.hasLocation || m.hasWeather || m.reminderAt != null) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (m.hasLocation || m.hasWeather)
                      _infoChip(
                        icon: Icons.location_on_outlined,
                        color: AppTheme.primary,
                        label: [
                          if (m.locationName != null &&
                              m.locationName!.trim().isNotEmpty)
                            m.locationName!.trim()
                          else if (m.latitude != null && m.longitude != null)
                            '${m.latitude!.toStringAsFixed(3)}, ${m.longitude!.toStringAsFixed(3)}',
                          if (m.weatherSummary != null &&
                              m.weatherSummary!.trim().isNotEmpty)
                            m.weatherSummary!.trim(),
                        ].join(' · '),
                      ),
                    if (m.reminderAt != null)
                      _infoChip(
                        icon: Icons.notifications_active_rounded,
                        color: AppTheme.secondary,
                        label: DateFormat('MMM d, h:mm a')
                            .format(m.reminderAt!),
                      ),
                  ],
                ),
              ],
              if (hasImages) ...[
                const SizedBox(height: 18),
                _buildImageViewer(m.mediaPaths),
              ],
              if (isVoice) ...[
                const SizedBox(height: 18),
                _buildVoicePlayer(),
              ],
              if (ai != null && ai.hasStructuredVoice) ...[
                const SizedBox(height: 18),
                _buildStructuredVoiceCard(ai),
              ],
              if (parsed.userNote.isNotEmpty) ...[
                const SizedBox(height: 18),
                _buildExpandableTextSection(
                  heading: isVoice ? 'Transcript' : 'Note',
                  text: parsed.userNote,
                  expanded: _noteExpanded,
                  onToggleExpanded: () =>
                      setState(() => _noteExpanded = !_noteExpanded),
                  readerTitle: displayTitle,
                  cardColor: AppTheme.surfaceContainerLowest,
                ),
              ],
              if (showRegularAiCard) ...[
                const SizedBox(height: 18),
                _buildAiAnalysisCard(
                  ai,
                  summary: parsed.summary,
                  ocrText: parsed.ocrText,
                  readerTitle: displayTitle,
                ),
              ],
              if (m.tags.isNotEmpty) ...[
                const SizedBox(height: 18),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: m.tags.map((tag) {
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.tertiaryContainer.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(100),
                      ),
                      child: Text(
                        '#$tag',
                        style: AppTheme.labelCaps.copyWith(
                          color: AppTheme.tertiaryContainer,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
              if (_relatedMemories.isNotEmpty) ...[
                const SizedBox(height: 24),
                Row(
                  children: [
                    const Icon(
                      Icons.hub_outlined,
                      size: 16,
                      color: AppTheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Related memories',
                      style: AppTheme.labelCaps.copyWith(
                        color: AppTheme.secondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _relatedMemories.map((related) {
                    return ActionChip(
                      avatar: const Icon(Icons.link_rounded, size: 15),
                      label: Text(
                        related.title.isNotEmpty ? related.title : 'Memory',
                        overflow: TextOverflow.ellipsis,
                      ),
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => MemoryPreviewPage(
                              memory: related,
                              onChanged: widget.onChanged,
                            ),
                          ),
                        );
                      },
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusBadge({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: AppTheme.labelCaps.copyWith(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoChip({
    required IconData icon,
    required Color color,
    required String label,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(100),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.bodyMd.copyWith(
                fontSize: 12,
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImageViewer(List<String> paths) {
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Container(
            height: 290,
            width: double.infinity,
            color: AppTheme.surfaceContainerLow,
            child: PageView.builder(
              itemCount: paths.length,
              onPageChanged: (i) => setState(() => _photoIndex = i),
              itemBuilder: (_, index) {
                final path = paths[index];
                return GestureDetector(
                  onTap: () => _openFullImage(path),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.file(
                        File(path),
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const Center(
                          child: Icon(
                            Icons.broken_image_rounded,
                            size: 48,
                            color: AppTheme.outline,
                          ),
                        ),
                      ),
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Icon(
                            Icons.fullscreen_rounded,
                            size: 18,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        if (paths.length > 1) ...[
          const SizedBox(height: 8),
          Text(
            '${_photoIndex + 1} / ${paths.length} · Tap image to zoom',
            style: AppTheme.labelCaps.copyWith(color: AppTheme.outline),
          ),
        ] else ...[
          const SizedBox(height: 6),
          Text(
            'Tap image to zoom',
            style: AppTheme.labelCaps.copyWith(
              color: AppTheme.outline,
              fontSize: 10.5,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildVoicePlayer() {
    final progress = _duration.inMilliseconds > 0
        ? (_position.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.glassDecoration(),
      child: Row(
        children: [
          InkWell(
            onTap: _toggleAudio,
            borderRadius: BorderRadius.circular(999),
            child: Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: AppTheme.fabGradient,
              ),
              child: Icon(
                _isPlaying ? Icons.stop_rounded : Icons.play_arrow_rounded,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(
                  value: progress,
                  backgroundColor:
                      AppTheme.primaryContainer.withValues(alpha: 0.25),
                  valueColor:
                      const AlwaysStoppedAnimation<Color>(AppTheme.primary),
                ),
                const SizedBox(height: 6),
                Text(
                  '${_formatDuration(_position)} / ${_formatDuration(_duration)}',
                  style: AppTheme.labelCaps.copyWith(
                    color: AppTheme.outline,
                    fontSize: 10.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStructuredVoiceCard(AIAnalysis analysis) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassDecoration().copyWith(
        color: AppTheme.primary.withValues(alpha: 0.05),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome, size: 16, color: AppTheme.primary),
              const SizedBox(width: 6),
              Text(
                'Structured summary',
                style: AppTheme.labelCaps.copyWith(
                  color: AppTheme.secondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          if (analysis.summary.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              analysis.summary.trim(),
              style: AppTheme.bodyMd.copyWith(
                fontWeight: FontWeight.w600,
                fontSize: 14.5,
              ),
            ),
          ],
          if (analysis.keyPoints.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Key points',
              style: AppTheme.labelCaps.copyWith(
                color: AppTheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            ...analysis.keyPoints.map(
              (pt) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('• ',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    Expanded(child: Text(pt, style: AppTheme.bodyMd)),
                  ],
                ),
              ),
            ),
          ],
          if (analysis.actionItems.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Action items',
              style: AppTheme.labelCaps.copyWith(
                color: AppTheme.secondary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            ...analysis.actionItems.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.check_box_outline_blank_rounded,
                      size: 16,
                      color: AppTheme.secondary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(child: Text(item, style: AppTheme.bodyMd)),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Separates legacy screenshot `content` joined by `\n\n---\n\n` into
  /// clean user note, AI summary, and extracted OCR text without duplication.
  ({String userNote, String summary, String ocrText}) _extractDisplaySections(
    Memory m,
    String displayTitle,
  ) {
    final ai = m.aiAnalysis;
    final cleanSummary = ai == null
        ? ''
        : MemoryTextUtils.cleanDescription(ai.description, title: displayTitle);
    final rawOcr = ai?.extractedText.trim() ?? '';
    final rawContent = m.content.trim();

    if (rawContent.isEmpty) {
      return (userNote: '', summary: cleanSummary, ocrText: rawOcr);
    }

    final hasLegacySeparator = rawContent.contains('\n\n---\n\n');
    final parts = hasLegacySeparator
        ? rawContent
            .split('\n\n---\n\n')
            .map((p) => p.trim())
            .where((p) => p.isNotEmpty)
            .toList()
        : [rawContent];

    final summaryLower = cleanSummary.toLowerCase();
    final ocrLower = rawOcr.toLowerCase();

    final noteParts = <String>[];
    for (final part in parts) {
      final lower = part.toLowerCase();
      final matchesSummary =
          summaryLower.isNotEmpty && lower == summaryLower;
      final matchesRawAiDesc = ai != null &&
          ai.description.trim().isNotEmpty &&
          lower == ai.description.trim().toLowerCase();
      final matchesOcr = ocrLower.isNotEmpty && lower == ocrLower;
      if (!matchesSummary && !matchesRawAiDesc && !matchesOcr) {
        noteParts.add(part);
      }
    }

    return (
      userNote: noteParts.join('\n\n'),
      summary: cleanSummary,
      ocrText: rawOcr,
    );
  }

  void _copyText(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copied'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _openFullNoteReader({
    required String title,
    required String sectionLabel,
    required String text,
    bool formatAsImageText = false,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => TextReaderPage(
          title: title,
          sectionLabel: sectionLabel,
          text: text,
          extractedUrls: _memory.aiAnalysis?.extractedUrls ?? const [],
          savedAt: _memory.createdAt,
          imagePath: formatAsImageText && _memory.mediaPaths.isNotEmpty
              ? _memory.mediaPaths.first
              : null,
          formatAsImageText: formatAsImageText,
        ),
      ),
    );
  }

  Widget _buildExpandableTextSection({
    required String heading,
    required String text,
    required bool expanded,
    required VoidCallback onToggleExpanded,
    required String readerTitle,
    required Color cardColor,
  }) {
    final isLong = text.length > 260 || '\n'.allMatches(text).length >= 6;
    final bodyStyle = GoogleFonts.newsreader(
      fontSize: 15,
      height: 1.55,
      color: AppTheme.onSurface,
    );
    final bodySpan = MemoryTextUtils.buildQuotedTextSpan(
      text,
      baseStyle: bodyStyle,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                heading,
                style: AppTheme.labelCaps.copyWith(
                  color: AppTheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () => _openFullNoteReader(
                title: readerTitle,
                sectionLabel: heading,
                text: text,
              ),
              icon: const Icon(Icons.open_in_full_rounded, size: 15),
              label: const Text('Read', style: TextStyle(fontSize: 12.5)),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              ),
            ),
            IconButton(
              tooltip: 'Copy $heading',
              icon: const Icon(Icons.copy_rounded, size: 17),
              color: AppTheme.outline,
              visualDensity: VisualDensity.compact,
              onPressed: () => _copyText(text, heading),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (expanded || !isLong)
                SelectableText.rich(bodySpan)
              else
                Text.rich(
                  bodySpan,
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                ),
              if (isLong) ...[
                const SizedBox(height: 8),
                InkWell(
                  onTap: onToggleExpanded,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      expanded ? 'Show less' : 'Read more',
                      style: GoogleFonts.newsreader(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.secondary,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAiAnalysisCard(
    AIAnalysis analysis, {
    required String summary,
    required String ocrText,
    required String readerTitle,
  }) {
    final isOcrLong =
        ocrText.length > 180 || '\n'.allMatches(ocrText).length >= 4;
    final ocrBaseStyle = GoogleFonts.newsreader(
      fontSize: 13,
      height: 1.5,
      color: AppTheme.onSurfaceVariant,
    );
    final ocrSpan = MemoryTextUtils.buildQuotedTextSpan(
      ocrText,
      baseStyle: ocrBaseStyle,
      quoteStyle: ocrBaseStyle.copyWith(
        fontWeight: FontWeight.w700,
        color: AppTheme.onSurface,
      ),
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome,
                size: 16,
                color: AppTheme.secondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'AI summary',
                  style: AppTheme.labelCaps.copyWith(
                    color: AppTheme.secondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (summary.isNotEmpty)
                IconButton(
                  tooltip: 'Copy summary',
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  color: AppTheme.outline,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _copyText(summary, 'Summary'),
                ),
            ],
          ),
          if (summary.isNotEmpty) ...[
            const SizedBox(height: 6),
            SelectableText(
              summary,
              style: GoogleFonts.newsreader(
                fontSize: 14.5,
                height: 1.5,
                color: AppTheme.onSurface,
              ),
            ),
          ],
          if (ocrText.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Divider(height: 1, color: AppTheme.outlineVariant),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Text in image',
                    style: AppTheme.labelCaps.copyWith(
                      color: AppTheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _openFullNoteReader(
                    title: readerTitle,
                    sectionLabel: 'Text in image',
                    text: ocrText,
                    formatAsImageText: true,
                  ),
                  icon: const Icon(Icons.open_in_full_rounded, size: 14),
                  label: const Text('Read', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                ),
                IconButton(
                  tooltip: 'Copy extracted text',
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  color: AppTheme.outline,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _copyText(ocrText, 'Text in image'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_ocrExpanded || !isOcrLong)
                    SelectableText.rich(ocrSpan)
                  else
                    Text.rich(
                      ocrSpan,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  if (isOcrLong) ...[
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: () =>
                          setState(() => _ocrExpanded = !_ocrExpanded),
                      child: Text(
                        _ocrExpanded ? 'Show less' : 'Show full text',
                        style: GoogleFonts.newsreader(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.secondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (analysis.extractedUrls.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: analysis.extractedUrls.map((url) {
                return ActionChip(
                  avatar: const Icon(Icons.open_in_new_rounded, size: 14),
                  label: Text(
                    url.length > 38 ? '${url.substring(0, 38)}...' : url,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  onPressed: () => _openUrl(url),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}
