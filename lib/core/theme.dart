import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Paleta do Sabuflix (modo escuro do protótipo).
abstract final class Sx {
  static const canvas = Color(0xFF080808);
  static const surface = Color(0xFF121212);
  static const elevated = Color(0xFF181818);
  static const hover = Color(0xFF222224);
  static const textPrimary = Color(0xFFF5F5F5);
  static const textSecondary = Color(0xFF9A9A9A);
  static const textMuted = Color(0xFF666668);
  static const hairline = Color(0x14FFFFFF); // 8%
  static const strong = Color(0x2EFFFFFF); // 18%
  static const glass = Color(0x9418181A); // 58%
  static const glassStrong = Color(0xC7121214); // 78%
  static const glassBorder = Color(0x24FFFFFF); // 14%
  static const gold = Color(0xFFE3C16F); // estrela da nota IMDb

  static const display = 'Montserrat';
  static const editorial = 'LibreBaskerville';

  /// Título grande em caixa alta e espaçado (assinatura visual do protótipo).
  static TextStyle title(double size, {FontWeight weight = FontWeight.w300, Color color = textPrimary}) => TextStyle(
    fontFamily: display,
    fontSize: size,
    fontWeight: weight,
    letterSpacing: size * 0.12,
    height: 1.08,
    color: color,
  );

  /// Rótulo pequeno ("EDIÇÃO Nº 042 · SELEÇÃO DA CURADORIA").
  static TextStyle eyebrow({Color color = textSecondary, double size = 10.5}) => TextStyle(
    fontFamily: display,
    fontSize: size,
    fontWeight: FontWeight.w600,
    letterSpacing: size * 0.2,
    color: color,
  );

  /// Texto editorial em serifa (sinopses, ensaios).
  static TextStyle prose({double size = 15, Color color = textPrimary, double height = 1.65, FontStyle? style}) =>
      TextStyle(fontFamily: editorial, fontSize: size, height: height, color: color, fontStyle: style);

  static TextStyle ui({
    double size = 13.5,
    FontWeight weight = FontWeight.w500,
    Color color = textPrimary,
    double? spacing,
  }) => TextStyle(fontFamily: display, fontSize: size, fontWeight: weight, color: color, letterSpacing: spacing);

  static ThemeData theme() {
    const scheme = ColorScheme.dark(
      primary: textPrimary,
      onPrimary: canvas,
      secondary: textSecondary,
      surface: surface,
      onSurface: textPrimary,
      error: Color(0xFFE5484D),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: canvas,
      fontFamily: display,
      splashFactory: InkSparkle.splashFactory,
      highlightColor: Colors.transparent,
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: textPrimary,
        selectionColor: Color(0x55FFFFFF),
        selectionHandleColor: textPrimary,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: textPrimary),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: elevated,
        contentTextStyle: ui(color: textPrimary),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: glassBorder),
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder(backgroundColor: canvas)},
      ),
    );
  }

  static const overlay = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarContrastEnforced: false,
  );
}
