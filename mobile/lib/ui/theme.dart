import 'package:flutter/material.dart';

/// Couleurs de la charte WakaJam.
class WakaColors {
  static const foret = Color(0xFF0E5A3A);
  static const laterite = Color(0xFFC4521C);
  static const balise = Color(0xFFF2B705);
  static const asphalte = Color(0xFF1D2321);
  static const brume = Color(0xFFF6F4EE);
  static const grisRoute = Color(0xFF5B625F);
}

/// Sora pour les titres et les chiffres, Inter pour le texte (polices embarquées : aucune connexion nécessaire).
ThemeData buildWakaTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: dark ? WakaColors.balise : WakaColors.foret,
    onPrimary: dark ? WakaColors.asphalte : Colors.white,
    primaryContainer: dark ? const Color(0xFF14432F) : const Color(0xFFD6E8DE),
    onPrimaryContainer: dark ? WakaColors.brume : WakaColors.foret,
    secondary: WakaColors.laterite,
    onSecondary: Colors.white,
    secondaryContainer: dark ? const Color(0xFF4A2412) : const Color(0xFFF7DCCD),
    onSecondaryContainer: dark ? const Color(0xFFFFDCC8) : const Color(0xFF5A2208),
    tertiary: WakaColors.balise,
    onTertiary: WakaColors.asphalte,
    error: WakaColors.laterite,
    onError: Colors.white,
    surface: dark ? WakaColors.asphalte : WakaColors.brume,
    onSurface: dark ? WakaColors.brume : WakaColors.asphalte,
    onSurfaceVariant: dark ? const Color(0xFFB9C0BC) : WakaColors.grisRoute,
    outline: dark ? const Color(0xFF4A5450) : const Color(0xFFD9D6CC),
    outlineVariant: dark ? const Color(0xFF4A5450) : const Color(0xFFD9D6CC),
  );

  final base = ThemeData(colorScheme: scheme, useMaterial3: true, fontFamily: 'Inter');
  final t = base.textTheme;
  TextStyle? sora(TextStyle? s, FontWeight w) => s?.copyWith(fontFamily: 'Sora', fontWeight: w);

  return base.copyWith(
    textTheme: t.copyWith(
      displayLarge: sora(t.displayLarge, FontWeight.w800),
      displayMedium: sora(t.displayMedium, FontWeight.w800),
      displaySmall: sora(t.displaySmall, FontWeight.w800),
      headlineLarge: sora(t.headlineLarge, FontWeight.w800),
      headlineMedium: sora(t.headlineMedium, FontWeight.w700),
      headlineSmall: sora(t.headlineSmall, FontWeight.w700),
      titleLarge: sora(t.titleLarge, FontWeight.w700),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? WakaColors.asphalte : WakaColors.foret,
      foregroundColor: WakaColors.brume,
      titleTextStyle: const TextStyle(fontFamily: 'Sora', fontWeight: FontWeight.w700, fontSize: 20),
    ),
  );
}
