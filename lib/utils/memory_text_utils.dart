import 'package:flutter/painting.dart';

/// Shared helpers for formatting subject-based memory titles,
/// deduplicating descriptions, highlighting quoted text, and detecting
/// screenshot filenames.
class MemoryTextUtils {
  MemoryTextUtils._();

  static final RegExp _quotedTextPattern = RegExp(
    r'("[^"\n]*"|\u201C[^\u201D\n]*\u201D)',
  );

  static final List<RegExp> _boilerplatePrefixes = [
    RegExp(r'^this\s+is\s+(?:a|an|the)\s+(?:screenshot|image|photo|picture)\s+(?:of|showing)\s+(?:a\s+|an\s+|the\s+)?', caseSensitive: false),
    RegExp(r'^(?:an?|the|this)\s+(?:image|screenshot|photo|picture)\s+(?:shows|depicts|displays|features|contains|captures)\s+(?:a\s+|an\s+|the\s+)?', caseSensitive: false),
    RegExp(r'^(?:image|screenshot|photo|picture)\s+(?:shows|depicts|displays|features|contains|captures)\s+(?:a\s+|an\s+|the\s+)?', caseSensitive: false),
    RegExp(r'^(?:an?|the|this)\s+(?:image|screenshot|photo|picture)\s+of\s+(?:a\s+|an\s+|the\s+)?', caseSensitive: false),
    RegExp(r'^(?:image|screenshot|photo|picture)\s+of\s+(?:a\s+|an\s+|the\s+)?', caseSensitive: false),
    RegExp(r'^showing\s+(?:a\s+|an\s+|the\s+)?', caseSensitive: false),
    RegExp(r'^depicting\s+(?:a\s+|an\s+|the\s+)?', caseSensitive: false),
  ];

  /// Returns a concise subject-based title (never "An image shows...").
  /// Prefers [userNote] whenever provided.
  static String cleanSubjectTitle(
    String raw, {
    String? userNote,
    int maxWords = 6,
    int maxChars = 48,
    String fallback = 'Memory',
  }) {
    final noteLine = _firstLine(userNote ?? '');
    if (noteLine.isNotEmpty) {
      return _shorten(noteLine, maxWords: maxWords, maxChars: maxChars);
    }

    var text = _firstLine(raw);
    if (text.isEmpty) return fallback;

    for (final pattern in _boilerplatePrefixes) {
      text = text.replaceFirst(pattern, '');
    }
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    text = text.replaceFirst(RegExp(r'[.,;:!?\-]+$'), '').trim();
    if (text.isEmpty) return fallback;

    final shortened = _shorten(text, maxWords: maxWords, maxChars: maxChars);
    if (shortened.isEmpty) return fallback;
    return shortened[0].toUpperCase() + shortened.substring(1);
  }

  /// Returns [description] unless it merely repeats [title].
  static String cleanDescription(String description, {required String title}) {
    final desc = description.trim();
    if (desc.isEmpty) return '';

    final normTitle = _normalize(title);
    final normDesc = _normalize(desc);
    if (normDesc.isEmpty) return '';
    if (normTitle.isNotEmpty && normDesc == normTitle) return '';
    if (normTitle.length >= 10 &&
        normDesc.length <= normTitle.length + 6 &&
        normDesc.startsWith(normTitle)) {
      return '';
    }
    return desc;
  }

  /// Formats [text] as a [TextSpan] where double-quoted segments (`"..."` and
  /// `“...”`) render with [quoteStyle] (defaulting to bold [baseStyle]).
  ///
  /// Single quotes and apostrophes (e.g. `can't`, `life's`) are untouched, and
  /// unclosed or whitespace-only quotes are left unstyled.
  static TextSpan buildQuotedTextSpan(
    String text, {
    required TextStyle baseStyle,
    TextStyle? quoteStyle,
  }) {
    final matches = _quotedTextPattern.allMatches(text);
    if (matches.isEmpty) {
      return TextSpan(text: text, style: baseStyle);
    }

    final resolvedQuoteStyle =
        quoteStyle ?? baseStyle.copyWith(fontWeight: FontWeight.w700);
    final children = <TextSpan>[];
    var cursor = 0;

    for (final match in matches) {
      final raw = match.group(0)!;
      if (raw.length <= 2 || raw.substring(1, raw.length - 1).trim().isEmpty) {
        continue;
      }
      if (match.start > cursor) {
        children.add(
          TextSpan(
            text: text.substring(cursor, match.start),
            style: baseStyle,
          ),
        );
      }
      children.add(TextSpan(text: raw, style: resolvedQuoteStyle));
      cursor = match.end;
    }

    if (children.isEmpty) {
      return TextSpan(text: text, style: baseStyle);
    }
    if (cursor < text.length) {
      children.add(TextSpan(text: text.substring(cursor), style: baseStyle));
    }
    return TextSpan(style: baseStyle, children: children);
  }

  static final RegExp _bareDomainPattern = RegExp(
    r'^[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}(?::\d{1,5})?(?:[/?#].*)?$',
  );

  /// Normalizes an AI-extracted URL or bare domain for external launching.
  ///
  /// Strips surrounding brackets/quotes and trailing punctuation (preserving
  /// balanced parentheses in URLs such as Wikipedia links), prepends `https://`
  /// when the scheme is omitted (e.g. `www.example.com`), and only allows
  /// `http`, `https`, `mailto`, and `tel` URIs.
  static Uri? normalizeExternalUri(String raw) {
    var cleaned = raw.trim();
    if (cleaned.isEmpty) return null;

    // Strip common wrappers and trailing sentence punctuation while keeping
    // balanced parentheses/brackets that belong to the URL itself.
    cleaned = cleaned.replaceFirst(RegExp(r'^[<("\x27\[]+'), '');
    while (cleaned.isNotEmpty) {
      final last = cleaned[cleaned.length - 1];
      final isSentencePunct = '.,;:!?"\'>'.contains(last);
      final isUnmatchedParen =
          last == ')' && '('.allMatches(cleaned).length < ')'.allMatches(cleaned).length;
      final isUnmatchedBracket =
          last == ']' && '['.allMatches(cleaned).length < ']'.allMatches(cleaned).length;
      if (isSentencePunct || isUnmatchedParen || isUnmatchedBracket) {
        cleaned = cleaned.substring(0, cleaned.length - 1);
      } else {
        break;
      }
    }
    if (cleaned.isEmpty || RegExp(r'\s').hasMatch(cleaned)) return null;

    final hasSchemeWithSlashes =
        RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(cleaned);
    final isContactScheme =
        RegExp(r'^(?:mailto|tel):', caseSensitive: false).hasMatch(cleaned);

    if (!hasSchemeWithSlashes && !isContactScheme) {
      if (!_bareDomainPattern.hasMatch(cleaned)) return null;
      cleaned = 'https://$cleaned';
    }

    final uri = Uri.tryParse(cleaned);
    if (uri == null) return null;

    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'http' || scheme == 'https') {
      if (uri.host.isEmpty || !uri.host.contains('.')) return null;
      return uri;
    }
    if (scheme == 'mailto' || scheme == 'tel') {
      return uri.path.trim().isNotEmpty ? uri : null;
    }
    return null;
  }

  /// Formats OCR or AI-extracted text into clean reader Markdown without
  /// adding, removing, or paraphrasing body words.
  ///
  /// - Extracts a visible source domain (e.g. `infoq.com`) separately so the
  ///   reader can place it on its own meta line below the title rule.
  /// - Preserves existing Markdown headings, bullet lists, code fences, and
  ///   blank-line paragraph breaks while merging wrapped lines within a single
  ///   sentence.
  /// - Breaks legacy flat single-block text into short paragraphs, diagram
  ///   label bullet lists, and colon-introduced bullet lists.
  static ({String markdown, String? sourceDomain, String? sourceUrl})
      formatExtractedTextForReader(
    String raw, {
    String? pageTitle,
    List<String> extractedUrls = const [],
  }) {
    var text = cleanExtractedImageText(raw);
    if (text.isEmpty) {
      return (markdown: '', sourceDomain: null, sourceUrl: null);
    }

    String? sourceUrl;
    String? sourceDomain;
    for (final candidate in extractedUrls) {
      final uri = normalizeExternalUri(candidate);
      if (uri != null &&
          (uri.scheme == 'http' || uri.scheme == 'https') &&
          uri.host.isNotEmpty) {
        sourceUrl = uri.toString();
        sourceDomain = uri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
        break;
      }
    }

    // 1. If the text already has structured Markdown/blocks, preserve blocks
    //    and merge only wrapped lines belonging to the same sentence.
    final hasStructure = text.contains('\n\n') ||
        RegExp(r'^(?:#{1,6}\s+|[-*•]\s+|\d+\.\s+|```)', multiLine: true)
            .hasMatch(text);
    if (hasStructure) {
      final blocks = text.split(RegExp(r'\n\s*\n+'));
      final keptBlocks = <String>[];
      var firstContentSeen = false;
      final normPageTitle = _normalize(pageTitle ?? '');

      for (final rawBlock in blocks) {
        final lines = rawBlock
            .split('\n')
            .map((l) => l.trimRight())
            .where((l) => l.trim().isNotEmpty)
            .toList();
        if (lines.isEmpty) continue;

        final joined = lines.map((l) => l.trim()).join('\n');
        // Keep fenced code blocks completely untouched.
        if (lines.first.trimLeft().startsWith('```')) {
          keptBlocks.add(joined);
          firstContentSeen = true;
          continue;
        }

        // Remove duplicate top-level heading matching the reader page title.
        if (!firstContentSeen && lines.length == 1) {
          final hMatch = RegExp(r'^#{1,3}\s+(.+)$').firstMatch(lines.first.trim());
          if (hMatch != null &&
              normPageTitle.isNotEmpty &&
              _normalize(hMatch.group(1)!) == normPageTitle) {
            continue;
          }
        }

        // Extract standalone source domain line (e.g. "infoq.com" or "Source: infoq.com").
        if (lines.length == 1) {
          final candidate = lines.first
              .trim()
              .replaceFirst(RegExp(r'^(?:source|via|from)\s*:\s*', caseSensitive: false), '');
          final maybeUri = _bareDomainPattern.hasMatch(candidate) ||
                  RegExp(r'^https?://', caseSensitive: false).hasMatch(candidate)
              ? normalizeExternalUri(candidate)
              : null;
          if (maybeUri != null &&
              maybeUri.host.isNotEmpty &&
              !keptBlocks.any((b) => !b.startsWith('#'))) {
            sourceDomain ??=
                maybeUri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
            sourceUrl ??= maybeUri.toString();
            continue;
          }
        }

        // Keep heading / list blocks line-by-line; merge soft line wraps inside prose blocks.
        final isListOrHeading = lines.every(
          (l) => RegExp(r'^(?:#{1,6}\s+|[-*•]\s+|\d+[.)]\s+)').hasMatch(l.trim()),
        );
        if (isListOrHeading) {
          keptBlocks.add(
            lines.map((l) => _cleanListMarker(l.trim())).join('\n'),
          );
        } else {
          keptBlocks.add(_mergeWrappedLines(lines));
        }
        firstContentSeen = true;
      }

      return (
        markdown: keptBlocks.join('\n\n'),
        sourceDomain: sourceDomain,
        sourceUrl: sourceUrl,
      );
    }

    // 2. Legacy flat single-block text: strip leading browser-bar domain stub
    //    into the meta line so it does not pollute the first paragraph.
    if (sourceDomain != null) {
      final escaped = RegExp.escape(sourceDomain);
      final leadPattern = RegExp(
        '^.{0,48}?(?:www\\.)?$escaped[.,;:\\s]*',
        caseSensitive: false,
      );
      final match = leadPattern.firstMatch(text);
      if (match != null && match.start == 0) {
        final remainder = text.substring(match.end).trim();
        if (remainder.length > 20) {
          text = remainder;
        }
      }
    } else {
      final leadDomain = RegExp(
        r'^([a-zA-Z0-9-]+\.(?:com|org|net|io|dev|ai|co|edu|gov|in|app|info|me|news|blog))(?:\.[a-z]{2})?\s*[.,;:\s]+',
        caseSensitive: false,
      ).firstMatch(text);
      if (leadDomain != null && leadDomain.start == 0) {
        final maybeUri = normalizeExternalUri(leadDomain.group(1)!);
        if (maybeUri != null) {
          sourceDomain =
              maybeUri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
          sourceUrl = maybeUri.toString();
          text = text.substring(leadDomain.end).trim();
        }
      }
    }

    // Collapse accidental internal single newlines inside a flat OCR blob.
    text = text.replaceAll(RegExp(r'\s*\n\s*'), ' ').replaceAll(RegExp(r'\s{2,}'), ' ').trim();

    // Split sentences without breaking version numbers such as "5.5".
    final sentences = text
        .split(RegExp(r'(?<=[.!?])\s+(?=[A-Z0-9"\u201C])'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final blocks = <String>[];
    final proseBuffer = <String>[];

    void flushProse() {
      if (proseBuffer.isEmpty) return;
      blocks.add(proseBuffer.join(' '));
      proseBuffer.clear();
    }

    for (final sentence in sentences) {
      // Check for colon-introduced list sentence (e.g. "The five patterns ... are: a, b, c.").
      final colonIdx = sentence.indexOf(': ');
      if (colonIdx >= 12) {
        final rhs = sentence.substring(colonIdx + 2).trim();
        final rhsItems = _splitCommaList(rhs);
        if (rhsItems.length >= 3) {
          flushProse();
          blocks.add(sentence.substring(0, colonIdx + 1).trim());
          blocks.add(rhsItems.map((item) => '- $item').join('\n'));
          continue;
        }
      }

      // Check for comma-separated diagram/label run (5+ short capitalized items).
      final labelItems = _splitCommaList(sentence);
      if (_looksLikeLabelList(labelItems)) {
        flushProse();
        blocks.add(labelItems.map((item) => '- $item').join('\n'));
        continue;
      }

      proseBuffer.add(sentence);
      if (proseBuffer.length >= 2 || sentence.length > 240) {
        flushProse();
      }
    }
    flushProse();

    return (
      markdown: blocks.join('\n\n'),
      sourceDomain: sourceDomain,
      sourceUrl: sourceUrl,
    );
  }

  static String _cleanListMarker(String line) {
    // Strip redundant bullet before an explicit number, e.g. "- 10) Item" -> "10. Item".
    final bulletNum =
        RegExp(r'^[-*•]\s+(\d+)[.)]\s+(.+)$').firstMatch(line);
    if (bulletNum != null) {
      return '${bulletNum.group(1)}. ${bulletNum.group(2)}';
    }
    final parenNum = RegExp(r'^(\d+)\)\s+(.+)$').firstMatch(line);
    if (parenNum != null) {
      return '${parenNum.group(1)}. ${parenNum.group(2)}';
    }
    return line.replaceFirst(RegExp(r'^•\s*'), '- ');
  }

  static String _mergeWrappedLines(List<String> lines) {
    final out = <String>[];
    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (out.isEmpty) {
        out.add(line);
        continue;
      }
      final prev = out.last;
      final prevEndsSentence = RegExp(r'[.!?:]$').hasMatch(prev);
      final isListOrHeading =
          RegExp(r'^(?:#{1,6}\s+|[-*•]\s+|\d+\.\s+)').hasMatch(line);
      if (prevEndsSentence || isListOrHeading) {
        out.add(line.replaceFirst(RegExp(r'^•\s*'), '- '));
      } else {
        out[out.length - 1] = '$prev $line';
      }
    }
    return out.join('\n\n');
  }

  static List<String> _splitCommaList(String text) {
    final clean = text.trim().replaceFirst(RegExp(r'\.$'), '');
    return clean
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  static bool _looksLikeLabelList(List<String> items) {
    if (items.length < 5) return false;
    var capShortCount = 0;
    for (final item in items) {
      final words = item.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
      final startsUpper = RegExp(r'^[A-Z]').hasMatch(item);
      if (startsUpper && words <= 5) {
        capShortCount++;
      }
    }
    return capShortCount / items.length >= 0.75;
  }

  static final RegExp _socialTokenPattern = RegExp(
    r'^(?:[\d,.]+[KMBkmb]?|follow|following|subscribe|subscribed|like|liked|likes|comment|comments|share|shares|save|saved|remix|reply|repost|more|\.{2,}\s*more|interested|not\s+interested|add\s+(?:a\s+)?comment\.{0,3}|write\s+(?:a\s+)?comment\.{0,3}|send\s+message)$',
    caseSensitive: false,
  );

  static final RegExp _standaloneChromeLine = RegExp(
    r'^(?:follow|following|subscribe|subscribed|like|liked|comment|comments|share|save|saved|remix|reply|repost|more|\.{2,}\s*more|see\s+more|show\s+more|interested|not\s+interested|add\s+(?:a\s+)?comment\.{0,3}|write\s+(?:a\s+)?comment\.{0,3}|send\s+message|message|[\d,.]+[KMBkmb]|\d{1,2}:\d{2}(?:\s?[AP]M)?|\d{1,3}%|[♪♫].*|d\s+20\d{2}\).*)$',
    caseSensitive: false,
  );

  // Matches a social handle + "•"-delimited counter/action run accidentally
  // glued to the end of content text, e.g.:
  //   "...who can fly.daynebarkley•222K•7,173•6,995•160K•13.5K•Follow•d 2025) Haddaway - V"
  static final RegExp _trailingGluedSocialChrome = RegExp(
    r'(?:(?<=[\.\!\?\u2026])|\s+)(?:@?[a-zA-Z0-9._-]{2,32}\s*)?[•·]\s*(?:[\d,.]+[KMBkmb]?|follow|following|subscribe|subscribed|like|liked|comment|share|save|remix|reply|interested|not\s+interested)(?:\s*[•·]\s*[^\n]*)+$',
    caseSensitive: false,
  );

  // Variant where the handle is directly glued right after punctuation,
  // followed immediately by "•222K•...".
  static final RegExp _trailingGluedHandleChrome = RegExp(
    r'(?<=[\.\!\?\u2026])@?[a-zA-Z0-9._]{2,32}\s*[•·]\s*(?:[\d,.]+[KMBkmb]?|follow|following|subscribe|subscribed|interested|not\s+interested)\s*[•·].*$',
    caseSensitive: false,
  );

  /// Strips unmistakable OS/social-media UI chrome (engagement counters,
  /// Follow/Subscribe/Add comment buttons, truncated audio tickers, and glued
  /// `handle•222K•7,173•Follow` chains) while leaving real content untouched.
  static String cleanExtractedImageText(String raw) {
    var text = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
    if (text.isEmpty) return '';

    final cleanedLines = <String>[];
    for (final rawLine in text.split('\n')) {
      var line = rawLine.trimRight();
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        cleanedLines.add('');
        continue;
      }

      // Skip standalone UI-chrome lines (e.g., "Follow", "222K", "Add comment...").
      if (_standaloneChromeLine.hasMatch(trimmed)) {
        continue;
      }

      // Skip whole lines consisting mostly of "•"-separated social tokens.
      if (trimmed.contains('•') || trimmed.contains('·')) {
        final parts = trimmed
            .split(RegExp(r'\s*[•·]\s*'))
            .map((p) => p.trim())
            .where((p) => p.isNotEmpty)
            .toList();
        if (parts.length >= 2) {
          final chromeCount =
              parts.where((p) => _socialTokenPattern.hasMatch(p)).length;
          if (chromeCount >= 2 && chromeCount >= parts.length - 1) {
            continue;
          }
        }
      }

      // Trim trailing glued social chrome off an otherwise real sentence.
      if (trimmed.contains('•') || trimmed.contains('·')) {
        var stripped = trimmed;
        if (_trailingGluedHandleChrome.hasMatch(stripped)) {
          stripped = stripped.replaceFirst(_trailingGluedHandleChrome, '');
        } else if (_trailingGluedSocialChrome.hasMatch(stripped)) {
          // Only strip when at least 2 bullet segments look like social chrome.
          final match = _trailingGluedSocialChrome.firstMatch(stripped);
          if (match != null) {
            final tail = match.group(0) ?? '';
            final tailParts = tail
                .split(RegExp(r'\s*[•·]\s*'))
                .map((p) => p.trim())
                .where((p) => p.isNotEmpty)
                .toList();
            final chromeHits =
                tailParts.where((p) => _socialTokenPattern.hasMatch(p)).length;
            if (chromeHits >= 2) {
              stripped = stripped.substring(0, match.start);
            }
          }
        }
        line = stripped.trimRight();
        if (line.trim().isEmpty) continue;
      }

      cleanedLines.add(line);
    }

    // Collapse runs of 3+ blank lines down to a single blank line and trim edges.
    return cleanedLines
        .join('\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  /// Detects screenshot files from common Android/iOS naming & folder patterns.
  static bool looksLikeScreenshot(String path) {
    final lower = path.toLowerCase();
    return lower.contains('screenshot') ||
        lower.contains('screencap') ||
        lower.contains('screen_shot') ||
        lower.contains('screen-shot') ||
        lower.contains('scrnshot') ||
        lower.contains('/screenshots/');
  }

  static String _firstLine(String input) {
    for (final line in input.split('\n')) {
      final clean = line.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (clean.isNotEmpty) return clean;
    }
    return '';
  }

  static String _shorten(String text, {required int maxWords, required int maxChars}) {
    final words = text.split(' ').where((w) => w.isNotEmpty).toList();
    var result = words.length > maxWords ? words.take(maxWords).join(' ') : text;
    if (result.length > maxChars) {
      result = result.substring(0, maxChars).trim();
      final lastSpace = result.lastIndexOf(' ');
      if (lastSpace > maxChars ~/ 2) {
        result = result.substring(0, lastSpace).trim();
      }
      result = result.replaceFirst(RegExp(r'[.,;:!?\-]+$'), '').trim();
    }
    return result;
  }

  static String _normalize(String s) {
    return s
        .toLowerCase()
        .replaceAll('...', '')
        .replaceAll(RegExp(r'[^a-z0-9\s]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
