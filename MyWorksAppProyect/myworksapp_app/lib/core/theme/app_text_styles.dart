import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Estilos de texto del Design System (fuente local/sistema, sin fetch en runtime).
class AppTextStyles {
  AppTextStyles._();

  static TextStyle _getTextStyle({
    required double fontSize,
    required FontWeight fontWeight,
    required Color color,
    double? letterSpacing,
    double? height,
    String fontFamily = 'DM Sans',
    List<FontFeature> fontFeatures = const [FontFeature.tabularFigures()],
  }) {
    return TextStyle(
      fontFamily: fontFamily,
      fontFeatures: fontFeatures,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
    );
  }

  static TextStyle displayLarge({Color? color}) => _getTextStyle(
        fontFamily: 'Plus Jakarta Sans',
        fontSize: 32,
        fontWeight: FontWeight.w800,
        color: color ?? AppColors.grayDark,
        letterSpacing: -1,
        height: 1.2,
      );

  static TextStyle displayMedium({Color? color}) => _getTextStyle(
        fontFamily: 'Plus Jakarta Sans',
        fontSize: 28,
        fontWeight: FontWeight.w800,
        color: color ?? AppColors.grayDark,
        letterSpacing: -0.5,
        height: 1.2,
      );

  static TextStyle displaySmall({Color? color}) => _getTextStyle(
        fontFamily: 'Plus Jakarta Sans',
        fontSize: 24,
        fontWeight: FontWeight.w700,
        color: color ?? AppColors.grayDark,
        letterSpacing: -0.5,
        height: 1.3,
      );

  static TextStyle headlineLarge({Color? color}) => _getTextStyle(
        fontFamily: 'Plus Jakarta Sans',
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: color ?? AppColors.grayDark,
        letterSpacing: -0.5,
        height: 1.3,
      );

  static TextStyle headlineMedium({Color? color}) => _getTextStyle(
        fontFamily: 'Plus Jakarta Sans',
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: color ?? AppColors.grayDark,
        letterSpacing: -0.5,
        height: 1.3,
      );

  static TextStyle headlineSmall({Color? color}) => _getTextStyle(
        fontFamily: 'Plus Jakarta Sans',
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: color ?? AppColors.grayDark,
        height: 1.4,
      );

  static TextStyle titleLarge({Color? color}) => _getTextStyle(
        fontFamily: 'Plus Jakarta Sans',
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: color ?? AppColors.grayDark,
        height: 1.4,
      );

  static TextStyle titleMedium({Color? color}) => _getTextStyle(
        fontFamily: 'Plus Jakarta Sans',
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: color ?? AppColors.grayDark,
        height: 1.4,
      );

  static TextStyle titleSmall({Color? color}) => _getTextStyle(
        fontFamily: 'Plus Jakarta Sans',
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: color ?? AppColors.grayDark,
        height: 1.4,
      );

  static TextStyle bodyLarge({Color? color}) => _getTextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        color: color ?? AppColors.grayDark,
        height: 1.5,
      );

  static TextStyle bodyMedium({Color? color}) => _getTextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        color: color ?? AppColors.grayDark,
        height: 1.5,
      );

  static TextStyle bodySmall({Color? color}) => _getTextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w400,
        color: color ?? AppColors.grayMedium,
        height: 1.4,
      );

  static TextStyle labelLarge({Color? color}) => _getTextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: color ?? AppColors.grayDark,
        letterSpacing: 0.1,
      );

  static TextStyle labelMedium({Color? color}) => _getTextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: color ?? AppColors.grayDark,
        letterSpacing: 0.1,
      );

  static TextStyle labelSmall({Color? color}) => _getTextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: color ?? AppColors.grayMedium,
        letterSpacing: 0.1,
      );

  static TextStyle buttonPrimary({Color? color}) => _getTextStyle(
        fontFamily: 'Plus Jakarta Sans',
        fontSize: 16,
        fontWeight: FontWeight.w700,
        color: color ?? AppColors.white,
        letterSpacing: 0.3,
      );

  static TextStyle buttonSecondary({Color? color}) => _getTextStyle(
        fontFamily: 'Plus Jakarta Sans',
        fontSize: 16,
        fontWeight: FontWeight.w700,
        color: color ?? AppColors.primaryLight,
        letterSpacing: 0.3,
      );

  static TextStyle price({Color? color}) => _getTextStyle(
        fontFamily: 'Plus Jakarta Sans',
        fontSize: 20,
        fontWeight: FontWeight.w800,
        color: color ?? AppColors.navy,
        letterSpacing: -0.3,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static TextStyle numeric({Color? color}) => _getTextStyle(
        fontFamily: 'DM Sans',
        fontSize: 16,
        fontWeight: FontWeight.w400,
        color: color ?? AppColors.textPrimary,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static TextStyle inputLabel({Color? color}) => _getTextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: color ?? AppColors.grayMedium,
      );

  static TextStyle inputHint({Color? color}) => _getTextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        color: color ?? AppColors.grayMedium,
      );
}


/// Alias y utilidades tipográficas v4 (DESIGN-TOKENS-V4.md).
abstract final class AppTypography {
  static const String displayFont = 'Plus Jakarta Sans';
  static const String bodyFont = 'DM Sans';
  static const List<FontFeature> tabularFigures = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  static TextStyle price({double fontSize = 20, Color color = AppColors.navy}) =>
      TextStyle(
        fontFamily: displayFont,
        fontSize: fontSize,
        fontWeight: FontWeight.w800,
        color: color,
        letterSpacing: fontSize * -0.015,
        fontFeatures: tabularFigures,
      );

  static TextStyle greeting() => const TextStyle(
        fontFamily: displayFont,
        fontSize: 23,
        fontWeight: FontWeight.w700,
        height: 1.2,
        letterSpacing: -0.575,
        color: AppColors.white,
      );

  static TextStyle appBarTitle() => const TextStyle(
        fontFamily: displayFont,
        fontSize: 21,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.525,
        color: AppColors.white,
      );
}
