import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/memory.dart';
import '../theme/app_theme.dart';
import '../utils/memory_text_utils.dart';

class _ShareTheme {
  final String name;
  final List<Color> gradient;
  final Color textColor;
  final Color mutedColor;
  final Color chipBg;

  const _ShareTheme({
    required this.name,
    required this.gradient,
    required this.textColor,
    required this.mutedColor,
    required this.chipBg,
  });
}

class ShareCardPage extends StatefulWidget {
  final Memory memory;

  const ShareCardPage({super.key, required this.memory});

  @override
  State<ShareCardPage> createState() => _ShareCardPageState();
}

class _ShareCardPageState extends State<ShareCardPage> {
  static const _themes = [
    _ShareTheme(
      name: 'Archival Ink',
      gradient: [Color(0xFF14212B), Color(0xFF0E6F64)],
      textColor: Colors.white,
      mutedColor: Color(0xFFD6ECE9),
      chipBg: Color(0x2EFFFFFF),
    ),
    _ShareTheme(
      name: 'Slate Paper',
      gradient: [Color(0xFFF4F5F2), Color(0xFFE7EAE4)],
      textColor: Color(0xFF14212B),
      mutedColor: Color(0xFF525E67),
      chipBg: Color(0x1414212B),
    ),
    _ShareTheme(
      name: 'Amber Dusk',
      gradient: [Color(0xFF7C2D12), Color(0xFFB45309)],
      textColor: Colors.white,
      mutedColor: Color(0xFFFDE68A),
      chipBg: Color(0x2EFFFFFF),
    ),
    _ShareTheme(
      name: 'Forest',
      gradient: [Color(0xFF064E3B), Color(0xFF0E6F64)],
      textColor: Colors.white,
      mutedColor: Color(0xFFD1FAE5),
      chipBg: Color(0x2EFFFFFF),
    ),
  ];

  final _cardKey = GlobalKey();
  int _selectedTheme = 0;
  bool _showDate = true;
  bool _showLocation = true;
  bool _showTags = true;
  bool _isExporting = false;

  Future<void> _shareCard() async {
    setState(() => _isExporting = true);
    try {
      final boundary =
          _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        throw Exception('Card preview is not ready yet.');
      }
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw Exception('Could not render PNG image.');
      }
      final tempDir = await getTemporaryDirectory();
      final outFile = File(
        '${tempDir.path}/memory_card_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await outFile.writeAsBytes(byteData.buffer.asUint8List());
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(outFile.path)],
          text: widget.memory.title,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to share card: $e')),
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.memory;
    final theme = _themes[_selectedTheme];
    final title = m.title.trim().isNotEmpty
        ? MemoryTextUtils.cleanSubjectTitle(
            m.title.trim(),
            fallback: m.title.trim(),
          )
        : MemoryTextUtils.cleanSubjectTitle(
            m.aiAnalysis?.title ?? m.aiAnalysis?.description ?? '',
            userNote: m.content,
            fallback: 'Saved Memory',
          );
    final rawBody = m.content.trim().isNotEmpty
        ? m.content.trim()
        : (m.aiAnalysis?.summary.trim().isNotEmpty == true
            ? m.aiAnalysis!.summary.trim()
            : (m.aiAnalysis?.description.trim() ?? ''));
    final body = MemoryTextUtils.cleanDescription(rawBody, title: title);
    final hasImage = (m.type == MemoryType.photo ||
            m.type == MemoryType.screenshot) &&
        m.mediaPaths.isNotEmpty &&
        File(m.mediaPaths.first).existsSync();

    return Scaffold(
      backgroundColor: AppTheme.surface,
      appBar: AppBar(
        backgroundColor: AppTheme.surface,
        elevation: 0,
        foregroundColor: AppTheme.primary,
        title: Text('Share Card', style: AppTheme.titleSm),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            Center(
              child: RepaintBoundary(
                key: _cardKey,
                child: Container(
                  width: 340,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: theme.gradient,
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.16),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.auto_awesome,
                            size: 16,
                            color: theme.mutedColor,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            AppTheme.getMemoryTypeLabel(m.type.name),
                            style: GoogleFonts.newsreader(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: theme.mutedColor,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (hasImage) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Image.file(
                            File(m.mediaPaths.first),
                            width: double.infinity,
                            height: 180,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      Text(
                        title,
                        style: GoogleFonts.newsreader(
                          fontSize: 24,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                          color: theme.textColor,
                        ),
                      ),
                      if (body.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          body,
                          maxLines: 6,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.newsreader(
                            fontSize: 14,
                            height: 1.5,
                            color: theme.textColor.withValues(alpha: 0.9),
                          ),
                        ),
                      ],
                      if (_showTags && m.tags.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: m.tags.take(4).map((t) {
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: theme.chipBg,
                                borderRadius: BorderRadius.circular(100),
                              ),
                              child: Text(
                                '#$t',
                                style: GoogleFonts.newsreader(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: theme.textColor,
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Divider(color: theme.mutedColor.withValues(alpha: 0.3)),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              [
                                if (_showDate)
                                  DateFormat('MMM d, yyyy').format(m.createdAt),
                                if (_showLocation && m.hasLocation)
                                  m.locationName ?? '',
                              ].where((s) => s.isNotEmpty).join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.newsreader(
                                fontSize: 11,
                                color: theme.mutedColor,
                              ),
                            ),
                          ),
                          Text(
                            'Memory Box',
                            style: GoogleFonts.newsreader(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: theme.textColor,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text('Theme', style: AppTheme.labelCaps),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: List.generate(_themes.length, (i) {
                final t = _themes[i];
                final selected = i == _selectedTheme;
                return ChoiceChip(
                  label: Text(t.name),
                  selected: selected,
                  onSelected: (_) => setState(() => _selectedTheme = i),
                );
              }),
            ),
            const SizedBox(height: 16),
            Text('Details', style: AppTheme.labelCaps),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  label: const Text('Date'),
                  selected: _showDate,
                  onSelected: (v) => setState(() => _showDate = v),
                ),
                if (m.hasLocation)
                  FilterChip(
                    label: const Text('Location'),
                    selected: _showLocation,
                    onSelected: (v) => setState(() => _showLocation = v),
                  ),
                if (m.tags.isNotEmpty)
                  FilterChip(
                    label: const Text('Tags'),
                    selected: _showTags,
                    onSelected: (v) => setState(() => _showTags = v),
                  ),
              ],
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: _isExporting ? null : _shareCard,
              icon: _isExporting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.share_rounded),
              label: Text(_isExporting ? 'Rendering...' : 'Share card as PNG'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
