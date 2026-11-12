import 'package:flutter/material.dart';

/// Tema escuro do app. Cores centralizadas aqui (no futuro viram "design tokens"
/// compartilhados com o app webOS — ver shared/design-tokens no planejamento).
class AppColors {
  static const background = Color(0xFF0E0F13);
  static const surface = Color(0xFF171920);
  static const surfaceHigh = Color(0xFF21242D);
  static const accent = Color(0xFF8B7CFF);
  static const textPrimary = Color(0xFFF2F3F7);
  static const textSecondary = Color(0xFFA3A8B8);
  static const danger = Color(0xFFFF6B6B);
  static const warning = Color(0xFFFFC857);
  static const success = Color(0xFF4ADE80);
}

ThemeData buildDarkTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.accent,
    brightness: Brightness.dark,
  ).copyWith(
    surface: AppColors.surface,
    primary: AppColors.accent,
    error: AppColors.danger,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.background,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.background,
      elevation: 0,
      centerTitle: false,
    ),
    cardTheme: const CardThemeData(
      color: AppColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surfaceHigh,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppColors.accent, width: 2),
      ),
    ),
    // Foco bem visível: navegação por teclado (e, no futuro, controle remoto da TV).
    focusColor: AppColors.accent.withValues(alpha: 0.18),
  );
}

/// dd/MM/aaaa no horário local (sem dependência extra).
String formatDate(DateTime d) {
  final l = d.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)}/${l.year}';
}

/// dd/MM às HH:mm no horário local (ex.: "12/11 às 14:05").
String formatDateTime(DateTime d) {
  final l = d.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)} às ${two(l.hour)}:${two(l.minute)}';
}
