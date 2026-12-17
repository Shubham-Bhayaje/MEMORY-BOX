import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Archival Slate & Teal design system for Memory Box.
/// Calm stone paper canvas, deep slate ink, one teal signal accent,
/// editorial serif titles (Newsreader) paired with Inter UI copy.
class AppTheme {
  AppTheme._();

  // ───── RADII ─────
  static const double radiusXs = 4.0;
  static const double radiusSm = 8.0;
  static const double radiusMd = 12.0;
  static const double radiusLg = 14.0;
  static const double radiusXl = 22.0;
  static const double radiusFull = 9999.0;

  // ───── SPACING ─────
  static const double unit = 8.0;
  static const double gutter = 16.0;
  static const double containerPadding = 20.0;
  static const double chatSpacing = 12.0;
  static const double memoryCardGap = 16.0;

  // ───── COLORS (Archival Slate & Teal Palette) ─────
  // Primary ink (headings, strong text, primary buttons)
  static const Color primary = Color(0xFF14212B);
  static const Color primaryContainer = Color(0xFF243644);
  static const Color primaryFixed = Color(0xFFDCE4EA);
  static const Color primaryFixedDim = Color(0xFFB7C6D2);
  static const Color onPrimary = Color(0xFFFFFFFF);
  static const Color onPrimaryContainer = Color(0xFFCFDCE5);
  static const Color onPrimaryFixed = Color(0xFF0D171E);

  // Signal accent (deep archival teal — reserved for active controls & capture)
  static const Color secondary = Color(0xFF0E6F64);
  static const Color secondaryContainer = Color(0xFF0E6F64);
  static const Color secondaryFixed = Color(0xFFD6ECE9);
  static const Color secondaryFixedDim = Color(0xFF9ACFC8);
  static const Color onSecondary = Color(0xFFFFFFFF);
  static const Color onSecondaryContainer = Color(0xFFFFFFFF);

  // Quiet supporting slate-teal
  static const Color tertiary = Color(0xFF1B4D5C);
  static const Color tertiaryContainer = Color(0xFF1B4D5C);
  static const Color tertiaryFixed = Color(0xFFD8E8ED);
  static const Color tertiaryFixedDim = Color(0xFF9CC1CD);
  static const Color onTertiary = Color(0xFFFFFFFF);
  static const Color onTertiaryContainer = Color(0xFF1B4D5C);

  // Paper surfaces
  static const Color surface = Color(0xFFF4F5F2);
  static const Color surfaceDim = Color(0xFFE0E3DD);
  static const Color surfaceBright = Color(0xFFF9FAF8);
  static const Color surfaceContainer = Color(0xFFE7EAE4);
  static const Color surfaceContainerLow = Color(0xFFECEEE9);
  static const Color surfaceContainerHigh = Color(0xFFE0E4DC);
  static const Color surfaceContainerHighest = Color(0xFFD7DBD3);
  static const Color surfaceContainerLowest = Color(0xFFFFFFFF);
  static const Color surfaceVariant = Color(0xFFE0E4DC);
  static const Color surfaceTint = Color(0xFF0E6F64);

  // Inks & hairlines
  static const Color onSurface = Color(0xFF14212B);
  static const Color onSurfaceVariant = Color(0xFF525E67);
  static const Color onBackground = Color(0xFF14212B);
  static const Color inverseSurface = Color(0xFF14212B);
  static const Color inverseOnSurface = Color(0xFFF4F5F2);
  static const Color inversePrimary = Color(0xFF9ACFC8);

  static const Color outline = Color(0xFF66727B);
  static const Color outlineVariant = Color(0xFFD4D8D2);

  // Semantic feedback
  static const Color error = Color(0xFFB42318);
  static const Color errorContainer = Color(0xFFFEE4E2);
  static const Color onError = Color(0xFFFFFFFF);
  static const Color onErrorContainer = Color(0xFF7A271A);

  // Legacy aliases
  static const Color background = surface;
  static const Color textPrimary = onSurface;
  static const Color textSecondary = onSurfaceVariant;
  static const Color textTertiary = outline;
  static const Color border = outlineVariant;
  static const Color borderLight = surfaceVariant;
  static const Color surfaceAlt = surfaceContainerLow;
  static const Color success = Color(0xFF0E6F64);
  static const Color warning = Color(0xFFB45309);
  static const Color accent = Color(0xFFB45309);
  static const Color primaryLight = primaryFixedDim;
  static const Color primaryDark = primaryContainer;
  static const Color secondaryLight = secondaryFixedDim;

  // ───── DISTINCT MEMORY TYPE ACCENTS ─────
  static const Color typeText = Color(0xFF14212B); // Deep slate ink
  static const Color typeVoice = Color(0xFFB45309); // Warm amber
  static const Color typePhoto = Color(0xFF0E6F64); // Archival teal
  static const Color typeScreenshot = Color(0xFF3B5BDB); // Cobalt ink

  // ───── GRADIENTS (Restrained flat/tonal fills) ─────
  static const LinearGradient primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF0E6F64), Color(0xFF0B5C53)],
  );

  static const LinearGradient fabGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF0E6F64), Color(0xFF0B5C53)],
  );

  static const LinearGradient headerGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF14212B), Color(0xFF1D313D)],
  );

  static const LinearGradient cardShimmer = LinearGradient(
    colors: [Color(0xFFECEEE9), Color(0xFFF4F5F2)],
  );

  // ───── SHADOWS (Minimal — structure comes from hairlines) ─────
  static List<BoxShadow> get softShadow => [
        BoxShadow(
          color: const Color(0xFF14212B).withValues(alpha: 0.06),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
      ];

  static List<BoxShadow> get mediumShadow => [
        BoxShadow(
          color: const Color(0xFF14212B).withValues(alpha: 0.08),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ];

  static List<BoxShadow> coloredShadow(Color color) => [
        BoxShadow(
          color: color.withValues(alpha: 0.18),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ];

  static List<BoxShadow> get cardShadow => [
        BoxShadow(
          color: const Color(0xFF14212B).withValues(alpha: 0.03),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
      ];

  static List<BoxShadow> get navShadow => [
        BoxShadow(
          color: const Color(0xFF14212B).withValues(alpha: 0.04),
          blurRadius: 10,
          offset: const Offset(0, -2),
        ),
      ];

  static List<BoxShadow> get fabShadow => [
        BoxShadow(
          color: const Color(0xFF0E6F64).withValues(alpha: 0.24),
          blurRadius: 16,
          offset: const Offset(0, 4),
        ),
      ];

  // ───── ARCHIVAL CARD HELPERS (flat paper + crisp hairline border) ─────
  static BoxDecoration glassDecoration({
    double opacity = 1.0,
    double borderOpacity = 1.0,
    double radius = 12.0,
  }) {
    return BoxDecoration(
      color: surfaceContainerLowest,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: outlineVariant.withValues(alpha: borderOpacity < 0.2 ? 0.9 : borderOpacity),
        width: 1.0,
      ),
      boxShadow: [
        BoxShadow(
          color: const Color(0xFF14212B).withValues(alpha: 0.025),
          blurRadius: 6,
          offset: const Offset(0, 1),
        ),
      ],
    );
  }

  static Widget glassContainer({
    required Widget child,
    double opacity = 1.0,
    double blur = 0.0,
    double radius = 10.0,
    EdgeInsetsGeometry padding = const EdgeInsets.all(16),
  }) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: surfaceContainerLow,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: outlineVariant.withValues(alpha: 0.85)),
      ),
      child: child,
    );
  }

  // ───── MEMORY TYPE HELPERS ─────
  static Color getMemoryTypeColor(String type) {
    switch (type.toLowerCase()) {
      case 'text':
        return typeText;
      case 'voice':
        return typeVoice;
      case 'photo':
        return typePhoto;
      case 'screenshot':
        return typeScreenshot;
      default:
        return primary;
    }
  }

  static IconData getMemoryTypeIcon(String type) {
    switch (type.toLowerCase()) {
      case 'text':
        return Icons.notes_rounded;
      case 'voice':
        return Icons.mic_rounded;
      case 'photo':
        return Icons.photo_camera_rounded;
      case 'screenshot':
        return Icons.screenshot_rounded;
      default:
        return Icons.bookmark_outline_rounded;
    }
  }

  static String getMemoryTypeLabel(String type) {
    switch (type.toLowerCase()) {
      case 'text':
        return 'Note';
      case 'voice':
        return 'Voice';
      case 'photo':
        return 'Photo';
      case 'screenshot':
        return 'Screenshot';
      default:
        return 'Memory';
    }
  }

  // ───── TYPOGRAPHY (Newsreader with lining tabular numerals) ─────
  static const List<FontFeature> _liningNumerals = [
    FontFeature.liningFigures(),
    FontFeature.tabularFigures(),
  ];

  static TextStyle get displayLg => GoogleFonts.newsreader(
        fontSize: 42,
        fontWeight: FontWeight.w600,
        height: 48 / 42,
        letterSpacing: -0.6,
        color: onSurface,
      ).copyWith(fontFeatures: _liningNumerals);

  static TextStyle get headlineMd => GoogleFonts.newsreader(
        fontSize: 28,
        fontWeight: FontWeight.w600,
        height: 34 / 28,
        letterSpacing: -0.3,
        color: onSurface,
      ).copyWith(fontFeatures: _liningNumerals);

  static TextStyle get headlineMdMobile => GoogleFonts.newsreader(
        fontSize: 26,
        fontWeight: FontWeight.w600,
        height: 32 / 26,
        letterSpacing: -0.25,
        color: onSurface,
      ).copyWith(fontFeatures: _liningNumerals);

  static TextStyle get titleSm => GoogleFonts.newsreader(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        height: 26 / 20,
        letterSpacing: -0.15,
        color: onSurface,
      ).copyWith(fontFeatures: _liningNumerals);

  static TextStyle get bodyLg => GoogleFonts.newsreader(
        fontSize: 17,
        fontWeight: FontWeight.w400,
        height: 26 / 17,
        color: onSurface,
      ).copyWith(fontFeatures: _liningNumerals);

  static TextStyle get bodyMd => GoogleFonts.newsreader(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 22 / 15,
        color: onSurface,
      ).copyWith(fontFeatures: _liningNumerals);

  static TextStyle get chatBubble => GoogleFonts.newsreader(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 22 / 15,
      ).copyWith(fontFeatures: _liningNumerals);

  static TextStyle get labelCaps => GoogleFonts.newsreader(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        height: 16 / 12,
        letterSpacing: 0.0,
        color: onSurfaceVariant,
      ).copyWith(fontFeatures: _liningNumerals);

  // ───── THEME DATA ─────
  static ThemeData get theme {
    final baseTextTheme = GoogleFonts.newsreaderTextTheme();
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: GoogleFonts.newsreader().fontFamily,
      scaffoldBackgroundColor: surface,
      colorScheme: const ColorScheme.light(
        primary: primary,
        primaryContainer: primaryContainer,
        onPrimary: onPrimary,
        onPrimaryContainer: onPrimaryContainer,
        secondary: secondary,
        secondaryContainer: secondaryContainer,
        onSecondary: onSecondary,
        onSecondaryContainer: onSecondaryContainer,
        tertiary: tertiary,
        tertiaryContainer: tertiaryContainer,
        onTertiary: onTertiary,
        onTertiaryContainer: onTertiaryContainer,
        surface: surface,
        onSurface: onSurface,
        surfaceContainerHighest: surfaceContainerHighest,
        error: error,
        errorContainer: errorContainer,
        onError: onError,
        onErrorContainer: onErrorContainer,
        outline: outline,
        outlineVariant: outlineVariant,
        inverseSurface: inverseSurface,
        onInverseSurface: inverseOnSurface,
        inversePrimary: inversePrimary,
        surfaceTint: Colors.transparent,
      ),
      textTheme: baseTextTheme.copyWith(
        displayLarge: displayLg,
        headlineMedium: headlineMd,
        titleSmall: titleSm,
        bodyLarge: bodyLg,
        bodyMedium: bodyMd,
        labelSmall: labelCaps,
      ),
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        foregroundColor: primary,
        titleTextStyle: GoogleFonts.newsreader(
          fontSize: 21,
          fontWeight: FontWeight.w600,
          color: primary,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: const BorderSide(color: outlineVariant),
        ),
        margin: EdgeInsets.zero,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: 2,
        highlightElevation: 4,
        backgroundColor: secondary,
        foregroundColor: onSecondary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusFull),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceContainerLowest,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        hintStyle: GoogleFonts.newsreader(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          color: outline,
        ),
        border: OutlineInputBorder(
          borderSide: const BorderSide(color: outlineVariant),
          borderRadius: BorderRadius.circular(radiusSm),
        ),
        enabledBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: outlineVariant),
          borderRadius: BorderRadius.circular(radiusSm),
        ),
        focusedBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: secondary, width: 1.5),
          borderRadius: BorderRadius.circular(radiusSm),
        ),
        errorBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: error, width: 1.5),
          borderRadius: BorderRadius.circular(radiusSm),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: secondary,
          foregroundColor: onSecondary,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSm),
          ),
          textStyle: GoogleFonts.newsreader(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: const BorderSide(color: outlineVariant),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSm),
          ),
          textStyle: GoogleFonts.newsreader(
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: secondary,
          textStyle: GoogleFonts.newsreader(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        elevation: 0,
        backgroundColor: surfaceContainerLowest,
        indicatorColor: secondaryFixed,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return GoogleFonts.newsreader(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: secondary,
            );
          }
          return GoogleFonts.newsreader(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: onSurfaceVariant,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const IconThemeData(color: secondary, size: 22);
          }
          return const IconThemeData(color: onSurfaceVariant, size: 22);
        }),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surfaceContainerLow,
        selectedColor: secondaryFixed,
        labelStyle: GoogleFonts.newsreader(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: onSurface,
        ),
        side: const BorderSide(color: outlineVariant),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusSm),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: inverseSurface,
        contentTextStyle: GoogleFonts.newsreader(
          color: inverseOnSurface,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusSm),
        ),
        behavior: SnackBarBehavior.floating,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        modalBackgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: outlineVariant),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: outlineVariant,
        thickness: 1,
        space: 1,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return onPrimary;
          return surfaceContainerLowest;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return secondary;
          return surfaceContainerHighest;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.transparent;
          return outline;
        }),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: const BorderSide(color: outlineVariant),
        ),
        textStyle: GoogleFonts.newsreader(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: onSurface,
        ),
      ),
    );
  }
}
