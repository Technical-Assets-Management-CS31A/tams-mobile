import 'package:material_ui/material_ui.dart';

import 'brand.dart';

class AppTheme {
  /// Brand blue and red as the scheme's primary and error, so widgets that
  /// fall back to the theme (spinners, pull to refresh, snackbars) match
  /// the screens styled with [BrandColors].
  static final light = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: BrandColors.primary,
      primary: BrandColors.primary,
      error: BrandColors.error,
      surface: Colors.white,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: BrandColors.primary,
    ),
    // Rounded ink cards floating over the content, Inter text.
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: BrandColors.ink,
      contentTextStyle: brandText(14, color: Colors.white),
      actionTextColor: const Color(0xFF93B4FF),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
}
