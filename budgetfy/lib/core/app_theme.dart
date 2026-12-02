import 'package:flutter/material.dart';

/// Paleta dependiente del tema. Los getters cambian según [setDark]; las
/// pantallas se reconstruyen al notificar SettingsProvider.
class AppColors {
  static bool _dark = true;
  static void setDark(bool value) => _dark = value;
  static bool get isDark => _dark;

  // ── Marca (logo kawaii de Mi presupuesto) ──────────────────────────────
  // Verde lima del "mi", rosa del cerdito, azul marino de "presupuesto" y el
  // dorado de la moneda.
  static const brandLime = Color(0xFF7DC73D);
  static const brandPink = Color(0xFFF59AAE);
  static const brandNavy = Color(0xFF13203B);
  static const brandGold = Color(0xFFF5B623);

  /// Color principal (botones, selección). Se llama así por compatibilidad:
  /// ahora es el verde lima de la marca. Sobre él va [onPrimary].
  static Color get primaryPurple => _dark ? brandLime : const Color(0xFF5FAE22);
  static Color get primary => primaryPurple;

  /// Texto e íconos sobre el color principal (marino: se lee bien sobre lima).
  static Color get onPrimary => brandNavy;

  /// Acento (íconos destacados, enlaces). Por compatibilidad conserva el
  /// nombre anterior; ahora es el rosa del cerdito.
  static Color get lightPurple =>
      _dark ? const Color(0xFFF5A3B5) : const Color(0xFFC9445F);
  static Color get accent => lightPurple;
  static Color get mintGreen =>
      _dark ? const Color(0xFF92E3A9) : const Color(0xFF1F9D57);
  static Color get darkBg =>
      _dark ? const Color(0xFF0E1424) : const Color(0xFFF4F7F1);
  static Color get surfaceBg =>
      _dark ? const Color(0xFF131B2E) : const Color(0xFFFFFFFF);
  static Color get cardBg =>
      _dark ? const Color(0xFF1A2439) : const Color(0xFFFFFFFF);

  // ── Tarjeta principal de balance ("hero") ───────────────────────────────
  // Oscuro: marino con brillo verde. Claro: lima muy pálido con texto marino.
  static List<Color> get heroGradient =>
      _dark
          ? const [Color(0xFF24452A), Color(0xFF13203B)]
          : const [Color(0xFFE3F4D2), Color(0xFFFFFFFF)];
  static Color get heroText => _dark ? Colors.white : brandNavy;
  static Color get heroMuted =>
      _dark ? Colors.white70 : const Color(0xFF3F4A60);
  static Color get heroFaint =>
      _dark ? Colors.white38 : const Color(0xFF6A7488);
  static Color get heroPill => _dark ? Colors.black26 : const Color(0xB3FFFFFF);
  static Color get heroPillSelected => _dark ? Colors.black45 : Colors.white;
  static Color get heroBorder =>
      _dark ? Colors.transparent : const Color(0xFFD5E8C2);

  static Color get incomeGreen =>
      _dark ? const Color(0xFF92E3A9) : const Color(0xFF1F9D57);
  static Color get expenseRed =>
      _dark ? const Color(0xFFFF6B6B) : const Color(0xFFD64545);

  /// Deuda saldada con dinero de un ingreso.
  static Color get settledBlue =>
      _dark ? const Color(0xFF7A8CFF) : const Color(0xFF3F55D6);

  /// Ingreso del que ya se tomó una parte para pagar.
  static Color get partialCyan =>
      _dark ? const Color(0xFF4DD9E8) : const Color(0xFF00838F);
  static Color get savingsBlue =>
      _dark ? const Color(0xFF5AB0FF) : const Color(0xFF2F7FD6);
  static Color get textPrimary => _dark ? const Color(0xFFFFFFFF) : brandNavy;
  static Color get textSecondary =>
      _dark ? const Color(0xFFAFB8CC) : const Color(0xFF5A6478);
  static Color get divider =>
      _dark ? const Color(0xFF2A3550) : const Color(0xFFDDE3D6);
}

class AppTheme {
  static ThemeData get dark => _build(Brightness.dark);
  static ThemeData get light => _build(Brightness.light);

  static ThemeData _build(Brightness brightness) => ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.primaryPurple,
      brightness: brightness,
      primary: AppColors.primaryPurple,
      onPrimary: AppColors.onPrimary,
      secondary: AppColors.accent,
      onSecondary: AppColors.brandNavy,
      surface: AppColors.surfaceBg,
    ),
    scaffoldBackgroundColor: AppColors.darkBg,
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.darkBg,
      foregroundColor: AppColors.textPrimary,
      elevation: 0,
      centerTitle: false,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.cardBg,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      labelStyle: TextStyle(color: AppColors.textSecondary),
    ),
  );
}
