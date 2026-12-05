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
  });
}

class ThemeManager {
  ThemeManager._();

  static const _keyDarkMode = 'dark_mode';

  // Hanna Software Series brand: navy #0B2545 (app icon jaisa) + teal/amber accents.
  static const light = AppPalette(
    bg: Color(0xFFF4F6FA), cardWhite: Color(0xFFFFFFFF), navy: Color(0xFF0B2545), teal: Color(0xFF0F9B8E),
    red: Color(0xFFE5484D), textDark: Color(0xFF14162B), textMuted: Color(0xFF7C8798), border: Color(0xFFE7E9F2),
    amber: Color(0xFFFF8A00), fieldFill: Color(0xFFF4F5F9), headerSubtitleColor: Color(0xFFAEB8E0),
    headerBadgeOverlay: Color(0x33FFFFFF), savedHighlightBg: Color(0xFFE9FBF9),
    navyInk: Color(0xFF0B2545), navyLight: Color(0xFF173863), tealDark: Color(0xFF0C8F8A), redDark: Color(0xFFC93B40),
    blue: Color(0xFF3B82F6), orange: Color(0xFFF5A524), purple: Color(0xFF8B5CF6),
    flatPurpleBg: Color(0xFFE7E9FB), flatPurpleFg: Color(0xFF2D3796),
    flatCoralBg: Color(0xFFFDEAE3), flatCoralFg: Color(0xFFC1440E),
    flatBlueBg: Color(0xFFE3ECFE), flatBlueFg: Color(0xFF1450C7),
    flatPinkBg: Color(0xFFFBEAF0), flatPinkFg: Color(0xFF993556),
    flatTealBg: Color(0xFFDFF6EC), flatTealFg: Color(0xFF0A8A4E),
    flatAmberBg: Color(0xFFFFEFD9), flatAmberFg: Color(0xFFB85C00),
  );

  static const dark = AppPalette(
    bg: Color(0xFF0B0F1E), cardWhite: Color(0xFF161B2E), navy: Color(0xFF0B2545), teal: Color(0xFF14B8A6),
    red: Color(0xFFF0666B), textDark: Color(0xFFEAEFF7), textMuted: Color(0xFF8B95A8), border: Color(0xFF262C42),
    amber: Color(0xFFFF9E33), fieldFill: Color(0xFF161D2C), headerSubtitleColor: Color(0xFFAEB8E0),
    headerBadgeOverlay: Color(0x33FFFFFF), savedHighlightBg: Color(0xFF12332F),
    navyInk: Color(0xFFB8C8EC), navyLight: Color(0xFF1D3F6E), tealDark: Color(0xFF0F9F94), redDark: Color(0xFFD9575C),
    blue: Color(0xFF60A5FA), orange: Color(0xFFFFB44D), purple: Color(0xFFA78BFA),
    flatPurpleBg: Color(0xFF2C2F7A), flatPurpleFg: Color(0xFFC7CBF6),
    flatCoralBg: Color(0xFF6E2E10), flatCoralFg: Color(0xFFF6C4A9),
    flatBlueBg: Color(0xFF0E3A78), flatBlueFg: Color(0xFFBAD3F8),
    flatPinkBg: Color(0xFF72243E), flatPinkFg: Color(0xFFF4C0D1),
    flatTealBg: Color(0xFF0A4A34), flatTealFg: Color(0xFF8FE7C0),
    flatAmberBg: Color(0xFF5C3A05), flatAmberFg: Color(0xFFFFC26A),
    accent: Color(0xFFF5B841), onAccent: Color(0xFF1A1406),
  );

  /// PREMIUM (Executive): gehra navy-kala zameen, sunehri (champagne gold) lakeerein / icon, narm rang ke chips.
  /// Text ka contrast har jagah 4.5:1 se upar (textDark / textMuted on bg aur cardWhite).
  static const premium = AppPalette(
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
    accent: Color(0xFFE2C27D), onAccent: Color(0xFF1A1406), premium: true,
  );

  static const _keyThemeMode = 'theme_mode';

  /// 'light' | 'dark' | 'premium'. MaterialApp is par (aur [isDark] par) listen karta hai — badalne par poori app
  /// dobara banti hai.
  static final ValueNotifier<String> mode = ValueNotifier<String>(lightMode); // load() asal setting deta hai

  /// Purana code (party screen, menu row) — Dark ya Premium dono andheri themes hain => true.
  static final ValueNotifier<bool> isDark = ValueNotifier<bool>(false);

  static const lightMode = 'light', darkMode = 'dark', premiumMode = 'premium';

  static AppPalette get palette => paletteFor(mode.value);

  /// PURE — test/theme_mode_test.dart.
  static AppPalette paletteFor(String m) => m == premiumMode ? premium : (m == darkMode ? dark : light);

  /// PURE: saved setting => theme. Naya `theme_mode` na ho to purana `dark_mode` switch: ON => dark; warna
  /// (pehli dafa / light) => PREMIUM — naya executive look sab ko, Settings > Appearance se Light wapas.
  static String resolveMode(String? saved, bool? legacyDark) {
    if (saved == lightMode || saved == darkMode || saved == premiumMode) return saved!;
    return legacyDark == true ? darkMode : premiumMode;
  }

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
