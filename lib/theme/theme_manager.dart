import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Mirrors ThemeManager.kt — poori app ka ek hi palette (light, dark ya premium).
/// Saari screens/widgets `ThemeManager.palette` se rang leti hain (Step 2 migration poori).
/// `AppColors` mein ab sirf `fade()` / `fadeDark()` helpers bache hain.
@immutable
class AppPalette {
  final Color bg, cardWhite, navy, teal, red, textDark, textMuted, border, amber, fieldFill;
  // AppColors se migrate hue extra rang. `navyInk` = navy jab text/icon/border ke tor par use ho (dark mode mein saaf dikhe);
  // `navy` sirf header/button jaisi surfaces ke liye.
  final Color navyInk, navyLight, tealDark, redDark, blue, orange, purple;
  final Color headerSubtitleColor, headerBadgeOverlay, savedHighlightBg;

  // Flat-minimal design system: har category ka soft "chip" background + matching icon/text rang.
  final Color flatPurpleBg, flatPurpleFg, flatCoralBg, flatCoralFg, flatBlueBg, flatBlueFg;
  final Color flatPinkBg, flatPinkFg, flatTealBg, flatTealFg, flatAmberBg, flatAmberFg;

  /// Khaas (brand) rang — Dashboard ka "Nayi Sale" button, dukaan ka naam, tabs ki lakeer, badges.
  /// [onAccent] = us ke upar likhai ka rang. Premium mein sona (gold), light mein navy.
  final Color accent, onAccent;

  /// Sunehre icon ke peeche ka narm dabba (Dashboard tiles / shortcuts).
  final Color accentSoft;

  /// Premium (Executive) theme — gehra navy-kala + sona. Kuch widgets (filled button) isi par apna rang lete hain.
  final bool premium;

  const AppPalette({
    required this.bg, required this.cardWhite, required this.navy, required this.teal, required this.red,
    required this.textDark, required this.textMuted, required this.border, required this.amber,
    required this.fieldFill, required this.headerSubtitleColor, required this.headerBadgeOverlay,
    required this.savedHighlightBg,
    required this.navyInk, required this.navyLight, required this.tealDark, required this.redDark,
    required this.blue, required this.orange, required this.purple,
    required this.flatPurpleBg, required this.flatPurpleFg, required this.flatCoralBg, required this.flatCoralFg,
    required this.flatBlueBg, required this.flatBlueFg, required this.flatPinkBg, required this.flatPinkFg,
    required this.flatTealBg, required this.flatTealFg, required this.flatAmberBg, required this.flatAmberFg,
    this.accent = const Color(0xFF0B2545), this.onAccent = const Color(0xFFFFFFFF), this.premium = false,
    this.accentSoft = const Color(0xFF1A2133),
  });
}

class ThemeManager {
  ThemeManager._();

  static const _keyDarkMode = 'dark_mode';

  // Sirf DO theme — dono "Executive Premium" (user ki farmaish, Dec 2026): navy + sona.
  //  * LIGHT: halka ivory zameen, safed card, gehra navy header, gehra sona (safed par bhi parha jaye).
  //  * DARK : gehra navy-kala zameen, champagne sona (pehle "Premium" kehlata tha).
  // Har likhai / chip ka contrast 4.5:1 se upar — test/theme_mode_test.dart.
  static const light = AppPalette(
    bg: Color(0xFFF6F4EF), cardWhite: Color(0xFFFFFFFF), navy: Color(0xFF0B1426), teal: Color(0xFF0E7C5F),
    red: Color(0xFFD33D45), textDark: Color(0xFF151A2B), textMuted: Color(0xFF5E6678), border: Color(0xFFE6E1D3),
    amber: Color(0xFFC27C0E), fieldFill: Color(0xFFF3F0E8), headerSubtitleColor: Color(0xFFC9B98A),
    headerBadgeOverlay: Color(0x33E2C27D), savedHighlightBg: Color(0xFFEAF5EE),
    navyInk: Color(0xFF0B1F3F), navyLight: Color(0xFF1C2742), tealDark: Color(0xFF0A6B52), redDark: Color(0xFFB3343B),
    blue: Color(0xFF2F6FD6), orange: Color(0xFFD48A1E), purple: Color(0xFF6D4FD1),
    flatPurpleBg: Color(0xFFEEEBFA), flatPurpleFg: Color(0xFF3C2F96),
    flatCoralBg: Color(0xFFFBEDE6), flatCoralFg: Color(0xFFA8400F),
    flatBlueBg: Color(0xFFE8EFFC), flatBlueFg: Color(0xFF1C4FB0),
    flatPinkBg: Color(0xFFFAEDF2), flatPinkFg: Color(0xFF8E2F50),
    flatTealBg: Color(0xFFE3F4EC), flatTealFg: Color(0xFF0B6B43),
    flatAmberBg: Color(0xFFFBF1DE), flatAmberFg: Color(0xFF8A5400),
    accent: Color(0xFF85661D), onAccent: Color(0xFFFFFFFF), premium: true, accentSoft: Color(0xFFF4ECD8),
  );

  static const dark = AppPalette(
    bg: Color(0xFF0A0F1C), cardWhite: Color(0xFF121829), navy: Color(0xFF0B1426), teal: Color(0xFF1D9673),
    red: Color(0xFFF0707A), textDark: Color(0xFFF3F1EA), textMuted: Color(0xFF9AA3B5), border: Color(0xFF232B3E),
    amber: Color(0xFFE2A54C), fieldFill: Color(0xFF161D2E), headerSubtitleColor: Color(0xFFC9B98A),
    headerBadgeOverlay: Color(0x33E2C27D), savedHighlightBg: Color(0xFF1C2A24),
    navyInk: Color(0xFFE9D9AE), navyLight: Color(0xFF1C2742), tealDark: Color(0xFF18805F), redDark: Color(0xFFD45C64),
    blue: Color(0xFF7CB3F2), orange: Color(0xFFE8B05A), purple: Color(0xFFB6A2F5),
    flatPurpleBg: Color(0xFF1E2236), flatPurpleFg: Color(0xFFC9CDF2),
    flatCoralBg: Color(0xFF2E1F1A), flatCoralFg: Color(0xFFF2B08F),
    flatBlueBg: Color(0xFF16263D), flatBlueFg: Color(0xFF9CC6F2),
    flatPinkBg: Color(0xFF2D1C26), flatPinkFg: Color(0xFFEBB3CB),
    flatTealBg: Color(0xFF14291F), flatTealFg: Color(0xFF8ED9B2),
    flatAmberBg: Color(0xFF2E2614), flatAmberFg: Color(0xFFE9CB86),
    accent: Color(0xFFE2C27D), onAccent: Color(0xFF1A1406), premium: true, accentSoft: Color(0xFF1A2133),
  );

  static const _keyThemeMode = 'theme_mode';

  /// 'light' | 'dark'. MaterialApp is par (aur [isDark] par) listen karta hai — badalne par poori app dobara banti hai.
  static final ValueNotifier<String> mode = ValueNotifier<String>(lightMode); // load() asal setting deta hai (tests mein Light)

  /// Dark => true.
  static final ValueNotifier<bool> isDark = ValueNotifier<bool>(false);

  static const lightMode = 'light', darkMode = 'dark';

  /// Purani saved setting "premium" (ab alag theme nahi) => Dark.
  static const legacyPremiumMode = 'premium';

  static AppPalette get palette => paletteFor(mode.value);

  /// PURE — test/theme_mode_test.dart.
  static AppPalette paletteFor(String m) => m == lightMode ? light : dark;

  /// PURE: saved setting => theme. "light" => Light; "dark" / purana "premium" / pehli dafa => Dark (executive).
  /// [legacyDark] (purana `dark_mode` switch) ab farq nahi dalta — pehle bhi bina `theme_mode` sab ko andheri theme milti thi.
  static String resolveMode(String? saved, bool? legacyDark) => saved == lightMode ? lightMode : darkMode;

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _apply(resolveMode(p.getString(_keyThemeMode), p.getBool(_keyDarkMode)));
  }

  static void _apply(String m) {
    isDark.value = m != lightMode;
    mode.value = m;
  }

  static Future<void> setMode(String m) async {
    final v = resolveMode(m, null);
    final p = await SharedPreferences.getInstance();
    await p.setString(_keyThemeMode, v);
    await p.setBool(_keyDarkMode, v == darkMode);
    _apply(v);
  }

  static Future<void> setDarkMode(bool enabled) => setMode(enabled ? darkMode : lightMode);

  /// Current setting ulat kar naya value wapas deta hai.
  static Future<bool> toggleDarkMode() async {
    final v = !isDark.value;
    await setDarkMode(v);
    return v;
  }
}
