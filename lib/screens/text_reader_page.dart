import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../utils/memory_text_utils.dart';

class TextReaderPage extends StatefulWidget {
  final String title;
  final String sectionLabel;
  final String text;
  final List<String> extractedUrls;
  final DateTime? savedAt;
  final String? imagePath;
  final bool formatAsImageText;

  const TextReaderPage({
    super.key,
    required this.title,
    required this.sectionLabel,
    required this.text,
    this.extractedUrls = const [],
    this.savedAt,
    this.imagePath,
    this.formatAsImageText = false,
  });

  @override
  State<TextReaderPage> createState() => _TextReaderPageState();
}

class _TextReaderPageState extends State<TextReaderPage> {
  static const double _minScale = 0.85;
  static const double _maxScale = 1.5;
  static const double _stepScale = 0.1;

  double _fontScale = 1.0;
  bool? _darkModeOverride;
  bool _imageExpanded = false;
  late ({String markdown, String? sourceDomain, String? sourceUrl}) _formatted;

  @override
  void initState() {
    super.initState();
    _formatted = widget.formatAsImageText
        ? MemoryTextUtils.formatExtractedTextForReader(
            widget.text,
            pageTitle: widget.title,
            extractedUrls: widget.extractedUrls,
          )
        : (
            markdown: widget.text.trim(),
            sourceDomain: _firstDomain(widget.extractedUrls),
            sourceUrl: _firstUrl(widget.extractedUrls),
          );
    _loadPrefs();
  }

  String? _firstUrl(List<String> urls) {
    for (final raw in urls) {
      final uri = MemoryTextUtils.normalizeExternalUri(raw);
      if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
        return uri.toString();
      }
    }
    return null;
  }

  String? _firstDomain(List<String> urls) {
    for (final raw in urls) {
      final uri = MemoryTextUtils.normalizeExternalUri(raw);
      if (uri != null && uri.host.isNotEmpty) {
        return uri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
      }
    }
    return null;
  }

  Future<File> _prefsFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/reader_prefs.json');
  }

  Future<void> _loadPrefs() async {
    try {
      final file = await _prefsFile();
      if (!await file.exists()) return;
      final data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        final scale = (data['font_scale'] as num?)?.toDouble();
        if (scale != null && scale.isFinite) {
          _fontScale = scale.clamp(_minScale, _maxScale);
        }
        final dark = data['dark_mode'];
        if (dark is bool) {
          _darkModeOverride = dark;
        }
      });
    } catch (_) {}
  }

  Future<void> _savePrefs() async {
    try {
      final file = await _prefsFile();
      await file.writeAsString(
        jsonEncode({
          'font_scale': _fontScale,
          if (_darkModeOverride != null) 'dark_mode': _darkModeOverride,
        }),
      );
    } catch (_) {}
  }

  void _changeFontScale(double delta) {
    final next = (_fontScale + delta).clamp(_minScale, _maxScale);
    if ((next - _fontScale).abs() < 0.001) return;
    setState(() => _fontScale = double.parse(next.toStringAsFixed(2)));
    _savePrefs();
  }

  void _toggleDarkMode(bool currentlyDark) {
    setState(() => _darkModeOverride = !currentlyDark);
    _savePrefs();
  }

  Future<void> _openSource(String rawUrl) async {
    final messenger = ScaffoldMessenger.of(context);
    final uri = MemoryTextUtils.normalizeExternalUri(rawUrl);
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
    if (!launched) {
      messenger.showSnackBar(
        SnackBar(
          content: const Text("Couldn't open link"),
          duration: const Duration(seconds: 2),
          action: SnackBarAction(
            label: 'Copy',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: rawUrl.trim()));
            },
          ),
        ),
      );
    }
  }

  void _copyAll() {
    final buffer = StringBuffer();
    if (widget.title.trim().isNotEmpty) {
      buffer.writeln(widget.title.trim());
    }
    if (_formatted.sourceDomain != null) {
      buffer.writeln(_formatted.sourceDomain);
    }
    if (buffer.isNotEmpty && _formatted.markdown.isNotEmpty) {
      buffer.writeln();
    }
    buffer.write(_formatted.markdown);
    Clipboard.setData(ClipboardData(text: buffer.toString().trim()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Copied'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _shareText() async {
    final buffer = StringBuffer();
    if (widget.title.trim().isNotEmpty) {
      buffer.writeln(widget.title.trim());
    }
    if (_formatted.sourceDomain != null) {
      buffer.writeln(_formatted.sourceDomain);
    }
    if (buffer.isNotEmpty && _formatted.markdown.isNotEmpty) {
      buffer.writeln();
    }
    buffer.write(_formatted.markdown);
    await SharePlus.instance.share(
      ShareParams(
        text: buffer.toString().trim(),
        subject: widget.title.trim().isNotEmpty ? widget.title.trim() : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final systemDark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final isDark = _darkModeOverride ?? systemDark;

    // Comfortable reading colors: never pure #FFFFFF on #000000.
    final bgColor = isDark ? const Color(0xFF121417) : const Color(0xFFFAFBF9);
    final inkColor = isDark ? const Color(0xFFE8E6E1) : const Color(0xFF1A232B);
    final mutedColor =
        isDark ? const Color(0xFF9EA4AA) : const Color(0xFF5D6872);
    final ruleColor =
        isDark ? const Color(0xFF2B3038) : const Color(0xFFD8DDD6);
    final linkColor =
        isDark ? const Color(0xFF67E8F9) : const Color(0xFF0E6F64);
    final cardColor =
        isDark ? const Color(0xFF1B1F24) : const Color(0xFFF0F2EE);

    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final textScaler = MediaQuery.textScalerOf(context);
    final bodyFontSize = 18.0 * _fontScale;
    const numeralFeatures = [
      ui.FontFeature.liningFigures(),
      ui.FontFeature.tabularFigures(),
    ];
    final bodyStyle = GoogleFonts.newsreader(
      fontSize: bodyFontSize,
      height: 1.55,
      color: inkColor,
      fontWeight: FontWeight.w400,
    ).copyWith(fontFeatures: numeralFeatures);
    final headingStyle = GoogleFonts.newsreader(
      fontSize: 28.0,
      height: 1.2,
      fontWeight: FontWeight.w700,
      color: inkColor,
    ).copyWith(fontFeatures: numeralFeatures);

    final hasImage = widget.imagePath != null &&
        widget.imagePath!.trim().isNotEmpty &&
        File(widget.imagePath!.trim()).existsSync();

    final dateLabel = widget.savedAt != null
        ? DateFormat('MMM d, yyyy').format(widget.savedAt!)
        : null;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark
          ? SystemUiOverlayStyle.light.copyWith(statusBarColor: bgColor)
          : SystemUiOverlayStyle.dark.copyWith(statusBarColor: bgColor),
      child: Theme(
        data: Theme.of(context).copyWith(
          brightness: isDark ? Brightness.dark : Brightness.light,
          scaffoldBackgroundColor: bgColor,
          colorScheme: (isDark
                  ? const ColorScheme.dark()
                  : const ColorScheme.light())
              .copyWith(
            primary: linkColor,
            surface: bgColor,
            onSurface: inkColor,
          ),
        ),
        child: Scaffold(
          backgroundColor: bgColor,
          appBar: AppBar(
            backgroundColor: bgColor,
            foregroundColor: inkColor,
            elevation: 0,
            scrolledUnderElevation: 0,
            surfaceTintColor: Colors.transparent,
            titleSpacing: 0,
            title: Text(
              widget.sectionLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.newsreader(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: inkColor,
              ),
            ),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Divider(height: 1, color: ruleColor),
            ),
            actions: [
              IconButton(
                tooltip: 'Decrease text size',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                onPressed: _fontScale <= _minScale + 0.001
                    ? null
                    : () => _changeFontScale(-_stepScale),
                icon: Text(
                  'A-',
                  style: GoogleFonts.newsreader(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: _fontScale <= _minScale + 0.001
                        ? mutedColor.withValues(alpha: 0.45)
                        : inkColor,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Increase text size',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                onPressed: _fontScale >= _maxScale - 0.001
                    ? null
                    : () => _changeFontScale(_stepScale),
                icon: Text(
                  'A+',
                  style: GoogleFonts.newsreader(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: _fontScale >= _maxScale - 0.001
                        ? mutedColor.withValues(alpha: 0.45)
                        : inkColor,
                  ),
                ),
              ),
              IconButton(
                tooltip: isDark ? 'Switch to light mode' : 'Switch to dark mode',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                icon: Icon(
                  isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                  size: 20,
                  color: inkColor,
                ),
                onPressed: () => _toggleDarkMode(isDark),
              ),
              IconButton(
                tooltip: 'Copy text',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                icon: Icon(Icons.copy_rounded, size: 19, color: inkColor),
                onPressed: _copyAll,
              ),
              IconButton(
                tooltip: 'Share text',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                icon: Icon(Icons.share_outlined, size: 19, color: inkColor),
                onPressed: _shareText,
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              const horizontalMargin = 22.0;
              final availableWidth =
                  math.max(120.0, constraints.maxWidth - horizontalMargin * 2);
              // Approximate ~65 characters per line on wide screens and center it.
              final effectiveBodyPx = textScaler.scale(bodyFontSize);
              final maxMeasure = (effectiveBodyPx * 34.0).clamp(360.0, 680.0);
              final contentWidth = math.min(availableWidth, maxMeasure);

              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  horizontalMargin,
                  18,
                  horizontalMargin,
                  bottomInset + 64,
                ),
                child: Center(
                  child: SizedBox(
                    width: contentWidth,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (hasImage) ...[
                          _buildCollapsibleImage(
                            path: widget.imagePath!.trim(),
                            cardColor: cardColor,
                            ruleColor: ruleColor,
                            inkColor: inkColor,
                            mutedColor: mutedColor,
                          ),
                          const SizedBox(height: 20),
                        ],
                        _BalancedSerifTitle(
                          text: widget.title,
                          style: headingStyle,
                          maxWidth: contentWidth,
                          textScaler: textScaler,
                        ),
                        const SizedBox(height: 14),
                        Divider(height: 1, color: ruleColor),
                        if (_formatted.sourceDomain != null ||
                            dateLabel != null) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (_formatted.sourceDomain != null)
                                InkWell(
                                  borderRadius: BorderRadius.circular(4),
                                  onTap: () => _openSource(
                                    _formatted.sourceUrl ??
                                        _formatted.sourceDomain!,
                                  ),
                                  child: Padding(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 2),
                                    child: Text(
                                      _formatted.sourceDomain!,
                                      style: GoogleFonts.newsreader(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: linkColor,
                                        decoration: TextDecoration.underline,
                                        decorationColor:
                                            linkColor.withValues(alpha: 0.45),
                                      ),
                                    ),
                                  ),
                                ),
                              if (_formatted.sourceDomain != null &&
                                  dateLabel != null)
                                Text(
                                  '·',
                                  style: GoogleFonts.newsreader(
                                    fontSize: 13,
                                    color: mutedColor,
                                  ),
                                ),
                              if (dateLabel != null)
                                Text(
                                  dateLabel,
                                  style: GoogleFonts.newsreader(
                                    fontSize: 13,
                                    color: mutedColor,
                                  ),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 20),
                        if (!widget.formatAsImageText &&
                            !RegExp(r'^(?:#{1,6}\s+|[-*]\s+|\d+\.\s+|```)',
                                    multiLine: true)
                                .hasMatch(_formatted.markdown))
                          SelectableText.rich(
                            MemoryTextUtils.buildQuotedTextSpan(
                              _formatted.markdown,
                              baseStyle: bodyStyle,
                            ),
                            textAlign: TextAlign.left,
                          )
                        else
                          SelectionArea(
                            child: MarkdownBody(
                            data: _formatted.markdown,
                            selectable: false,
                            shrinkWrap: true,
                            fitContent: false,
                            onTapLink: (_, href, __) {
                              if (href != null && href.isNotEmpty) {
                                _openSource(href);
                              }
                            },
                            bulletBuilder: (params) => Text(
                              params.style == BulletStyle.orderedList
                                  ? '${params.index + 1}.'
                                  : '•',
                              maxLines: 1,
                              softWrap: false,
                              textAlign: params.style == BulletStyle.orderedList
                                  ? TextAlign.right
                                  : TextAlign.center,
                              style: bodyStyle.copyWith(
                                color: mutedColor,
                                fontFeatures: numeralFeatures,
                              ),
                            ),
                            styleSheet: MarkdownStyleSheet(
                              p: bodyStyle,
                              pPadding: const EdgeInsets.only(bottom: 6),
                              h1: GoogleFonts.newsreader(
                                fontSize: 22 * _fontScale,
                                height: 1.25,
                                fontWeight: FontWeight.w700,
                                color: inkColor,
                              ),
                              h1Padding:
                                  const EdgeInsets.only(top: 10, bottom: 4),
                              h2: GoogleFonts.newsreader(
                                fontSize: 20 * _fontScale,
                                height: 1.28,
                                fontWeight: FontWeight.w700,
                                color: inkColor,
                              ),
                              h2Padding:
                                  const EdgeInsets.only(top: 8, bottom: 4),
                              h3: GoogleFonts.newsreader(
                                fontSize: 16 * _fontScale,
                                height: 1.35,
                                fontWeight: FontWeight.w700,
                                color: inkColor,
                              ),
                              h3Padding:
                                  const EdgeInsets.only(top: 6, bottom: 2),
                              strong: bodyStyle.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                              em: bodyStyle.copyWith(
                                fontStyle: FontStyle.italic,
                              ),
                              a: bodyStyle.copyWith(
                                color: linkColor,
                                decoration: TextDecoration.underline,
                                decorationColor:
                                    linkColor.withValues(alpha: 0.45),
                              ),
                              code: GoogleFonts.jetBrainsMono(
                                fontSize: 14.5 * _fontScale,
                                color: inkColor,
                                backgroundColor: cardColor,
                              ),
                              codeblockDecoration: BoxDecoration(
                                color: cardColor,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: ruleColor),
                              ),
                              blockquote: bodyStyle.copyWith(
                                color: mutedColor,
                                fontStyle: FontStyle.italic,
                              ),
                              blockquoteDecoration: BoxDecoration(
                                border: Border(
                                  left: BorderSide(color: linkColor, width: 3),
                                ),
                              ),
                              blockquotePadding: const EdgeInsets.only(left: 14),
                              // Paragraph gap = pPadding.bottom (6) + blockSpacing (8) = 14dp.
                              // Bullet item gap = blockSpacing (8dp).
                              blockSpacing: 8,
                              // Wide enough for double-digit numbers (10.–99.) at large font sizes.
                              listIndent: (38.0 * _fontScale).clamp(36.0, 62.0),
                              listBullet: bodyStyle.copyWith(
                                color: mutedColor,
                                fontFeatures: numeralFeatures,
                              ),
                              listBulletPadding:
                                  const EdgeInsets.only(right: 10),
                              textAlign: WrapAlignment.start,
                              unorderedListAlign: WrapAlignment.start,
                              orderedListAlign: WrapAlignment.start,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildCollapsibleImage({
    required String path,
    required Color cardColor,
    required Color ruleColor,
    required Color inkColor,
    required Color mutedColor,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ruleColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          InkWell(
            onTap: () => setState(() => _imageExpanded = !_imageExpanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.file(
                      File(path),
                      width: 40,
                      height: 40,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        width: 40,
                        height: 40,
                        color: ruleColor,
                        child: Icon(
                          Icons.image_outlined,
                          size: 18,
                          color: mutedColor,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Original image',
                          style: GoogleFonts.newsreader(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: inkColor,
                          ),
                        ),
                        Text(
                          _imageExpanded ? 'Tap to hide' : 'Tap to compare',
                          style: GoogleFonts.newsreader(
                            fontSize: 12,
                            color: mutedColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    _imageExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: mutedColor,
                  ),
                ],
              ),
            ),
          ),
          if (_imageExpanded) ...[
            Divider(height: 1, color: ruleColor),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: InteractiveViewer(
                minScale: 1.0,
                maxScale: 4.0,
                child: Image.file(
                  File(path),
                  width: double.infinity,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => Padding(
                    padding: const EdgeInsets.all(24),
                    child: Icon(
                      Icons.broken_image_outlined,
                      size: 36,
                      color: mutedColor,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Balances 2-line serif titles (similar to CSS `text-wrap: balance`) without
/// altering the underlying text string.
class _BalancedSerifTitle extends StatelessWidget {
  final String text;
  final TextStyle style;
  final double maxWidth;
  final TextScaler textScaler;

  const _BalancedSerifTitle({
    required this.text,
    required this.style,
    required this.maxWidth,
    required this.textScaler,
  });

  @override
  Widget build(BuildContext context) {
    final full = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: ui.TextDirection.ltr,
      textScaler: textScaler,
    )..layout(maxWidth: maxWidth);

    final lines = full.computeLineMetrics();
    var targetWidth = maxWidth;
    if (lines.length == 2) {
      var low = maxWidth * 0.56;
      var high = maxWidth;
      for (var i = 0; i < 8; i++) {
        final mid = (low + high) / 2;
        final probe = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: ui.TextDirection.ltr,
          textScaler: textScaler,
        )..layout(maxWidth: mid);
        if (probe.computeLineMetrics().length <= 2) {
          targetWidth = mid;
          high = mid;
        } else {
          low = mid;
        }
      }
    }

    return SizedBox(
      width: targetWidth,
      child: Text(
        text,
        style: style,
        textAlign: TextAlign.left,
      ),
    );
  }
}
