import 'package:flutter/material.dart';

abstract final class AppColors {
  // Brand
  static const primary = Color(0xFF1B7A8C);
  static const primaryLight = Color(0xFF2A9BB0);
  static const primaryDark = Color(0xFF135E6B);

  static const secondary = Color(0xFFBCBE68);
  static const secondaryLight = Color(0xFFD0D27E);
  static const secondaryDark = Color(0xFF9A9C50);

  // Backgrounds
  static const background = Color(0xFFF3F1ED);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceVariant = Color(0xFFEFEDE9);

  // Text
  static const textPrimary = Color(0xFF1A1A1A);
  static const textSecondary = Color(0xFF6B6B6B);
  // Placeholder and disabled-control grey only (about 2.2:1 on white).
  static const textDisabled = Color(0xFFB0B0B0);
  // Real content that is quieter than textSecondary (4.5:1 on white).
  static const textMuted = Color(0xFF767676);
  static const textOnPrimary = Color(0xFFFFFFFF);

  // Status
  static const success = Color(0xFF2E7D32);
  static const successLight = Color(0xFFE8F5E9);
  static const error = Color(0xFFC62828);
  static const errorLight = Color(0xFFFFEBEE);
  static const warning = Color(0xFFE65100);
  static const warningLight = Color(0xFFFFF3E0);
  static const info = Color(0xFF1565C0);
  static const infoLight = Color(0xFFE3F2FD);

  // UI
  static const divider = Color(0xFFE0DDD8);
  static const border = Color(0xFFD4D1CC);
  static const shadow = Color(0x1A000000);
  static const overlay = Color(0x80000000);
}
