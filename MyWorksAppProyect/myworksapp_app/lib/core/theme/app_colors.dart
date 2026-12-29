import 'package:flutter/material.dart';

import 'generated_brand_colors.dart';

/// Sistema de colores del Design System v4 Nacional (OKLCH 60-30-10).
///
/// - 60 % Superficies luminosas cálidas (#FFFFFF, #FAF8F5, #F3EFE8)
/// - 30 % Estructura azul marino (#0B2239, degradado #0F2D4A → #091C30)
/// - 10 % Acento cobre bruñido (#B9440A)
class AppColors {
  AppColors._();

  // ========== TOKENS V4 CANÓNICOS (DESIGN-TOKENS-V4.md) ==========

  static const Color bg = Color(0xFFFFFFFF);
  static const Color alabaster = Color(0xFFFAF8F5);
  static const Color limestone = Color(0xFFF3EFE8);
  static const Color navy = Color(0xFF0B2239);
  static const Color navyTop = Color(0xFF0F2D4A);
  static const Color navyBottom = Color(0xFF091C30);
  static const Color copper = Color(0xFFB9440A);
  static const Color copperHover = Color(0xFFA8410F);
  static const Color copperPressed = Color(0xFF963D13);
  static const Color brandCopperLight = Color(0xFFE8763A);
  static const Color brandMarkBg = Color(0xFF163A61);
  static const Color ink = Color(0xFF0B2239);
  static const Color muted = Color(0xFF3E4C5E);
  static const Color green = Color(0xFF0D5C39);

  static const Color hairlinePhoto = Color(0x120B2239);
  static const Color sealBorder = Color(0x170B2239);
  static const Color line = Color(0x1A0B2239);
  static const Color lineStrong = Color(0x240B2239);
  static const Color inputBorder = Color(0x380B2239);
  static const Color radioBorder = Color(0x610B2239);
  static const Color comunaBg = Color(0x12FFFFFF);
  static const Color comunaBorder = Color(0x4CFFFFFF);

  static const LinearGradient headerGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [navyTop, navyBottom],
    stops: [0.0, 1.0],
  );

  // ========== BRAND & ACCENT (10% - FOCO DE ACCIÓN) ==========

  static const Color brandOrange = GeneratedBrandColors.brandOrange;
  static const Color brandOrangeVibrant = GeneratedBrandColors.brandOrangeVibrant;
  static const Color brandOrangeDark = copperPressed;
  static const Color brandOrangeSoft = Color(0x1FB9440A);

  static const Color brandBlueSoft = brandOrangeSoft;
  static const Color brandTeal = brandOrange;

  // ========== ESTRUCTURA & CONFIANZA (30% - MARINO) ==========

  static const Color brandNavy = GeneratedBrandColors.brandNavy;
  static const Color brandSlate = muted;

  // ========== PRIMARY ALIASES (compatibilidad) ==========

  static const Color primaryLight = brandOrange;
  static const Color primaryDark = brandOrangeDark;
  static const Color secondary = brandNavy;

  // ========== SEMANTIC STATUS ==========

  static const Color success = GeneratedBrandColors.emerald;
  static const Color successSoft = Color(0x240D5C39);
  static const Color emerald = GeneratedBrandColors.emerald;

  static const Color error = GeneratedBrandColors.crimsonError;
  static const Color errorSoft = Color(0x24C82820);
  static const Color crimson = error;

  static const Color warning = Color(0xFFB37A00);
  static const Color warningSoft = Color(0x24B37A00);

  static const Color info = Color(0xFF163A61);
  static const Color infoSoft = Color(0x1F163A61);

  // ========== NEUTRALS & TEXT (60% - CANVAS & TYPOGRAPHY) ==========

  static const Color white = Color(0xFFFFFFFF);
  static const Color black = Color(0xFF000000);

  static const Color textPrimary = ink;
  static const Color textSecondary = muted;
  static const Color textTertiary = Color(0xFF6B7785);

  static const Color grayLight = alabaster;
  static const Color grayMedium = muted;
  static const Color grayDark = navy;
  static const Color grayBorder = Color(0xFFD8DEE6);

  // ========== SYSTEM BACKGROUNDS (LAYERS) ==========

  static const Color backgroundLight = bg;
  static const Color grayBackground = alabaster;

  static const Color backgroundDark = GeneratedBrandColors.bgCanvasDarkAlt;
  static const Color surfaceLight = bg;
  static const Color surfaceDark = GeneratedBrandColors.bgSurfaceDark;
  static const Color surfaceDarkElevated = GeneratedBrandColors.bgElevatedDark;

  // ========== TRANSLUCENCY ==========

  static Color glassBackgroundLight = const Color(0xFFFFFFFF).withValues(alpha: 0.92);
  static Color glassBackgroundDark = GeneratedBrandColors.bgSurfaceDark.withValues(alpha: 0.90);
  static Color glassBorderLight = line;
  static Color glassBorderDark = const Color(0xFFFFFFFF).withValues(alpha: 0.14);

  // ========== HELPER METHODS ==========

  static Color onCanvas(Brightness brightness) {
    return brightness == Brightness.dark ? white : textPrimary;
  }

  static Color headlineOnScreen(BuildContext context) {
    final theme = Theme.of(context);
    final canvasLuminance = theme.scaffoldBackgroundColor.computeLuminance();
    if (theme.brightness == Brightness.dark || canvasLuminance < 0.4) {
      return white;
    }
    return textPrimary;
  }

  static Color onCanvasMuted(Brightness brightness) {
    return brightness == Brightness.dark
        ? GeneratedBrandColors.textMutedDark
        : textSecondary;
  }

  static Color decorOnCanvas(Brightness brightness, {bool structural = false}) {
    if (brightness == Brightness.dark) {
      return brandCopperLight.withValues(alpha: 0.45);
    }
    return (structural ? navy : copper).withValues(alpha: 0.25);
  }

  static Color getTextColorForBackground(Color backgroundColor) {
    final luminance = backgroundColor.computeLuminance();
    return luminance > 0.5 ? textPrimary : white;
  }

  static Color getSurfaceColor(bool isDarkMode) {
    return isDarkMode ? surfaceDark : surfaceLight;
  }

  static Color getBackgroundColor(bool isDarkMode) {
    return isDarkMode ? backgroundDark : backgroundLight;
  }

  static Color surfaceOf(BuildContext context) {
    return getSurfaceColor(Theme.of(context).brightness == Brightness.dark);
  }

  static Color surfaceElevatedOf(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? surfaceDarkElevated : alabaster;
  }

  static Color hairlineOf(BuildContext context, {Color? accent}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (accent != null) {
      return accent.withValues(alpha: isDark ? 0.28 : 0.22);
    }
    return isDark ? white.withValues(alpha: 0.14) : line;
  }

  static Color fieldFillOf(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? white.withValues(alpha: 0.08) : alabaster;
  }
}
