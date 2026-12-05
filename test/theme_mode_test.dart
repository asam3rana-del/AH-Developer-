import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/theme/theme_manager.dart';

/// WCAG contrast ratio (1..21).
double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  group('resolveMode', () {
    test('saved theme_mode jeet-ta hai', () {
      expect(ThemeManager.resolveMode('light', true), 'light');
      expect(ThemeManager.resolveMode('dark', false), 'dark');
      expect(ThemeManager.resolveMode('premium', null), 'premium');
    });
    test('purana dark_mode ON => dark; baqi sab (pehli dafa / light) => premium', () {
      expect(ThemeManager.resolveMode(null, true), 'dark');
      expect(ThemeManager.resolveMode(null, false), 'premium');
      expect(ThemeManager.resolveMode(null, null), 'premium');
      expect(ThemeManager.resolveMode('ajeeb', null), 'premium');
    });
  });

  test('paletteFor', () {
    expect(ThemeManager.paletteFor('premium').premium, isTrue);
    expect(ThemeManager.paletteFor('dark').premium, isFalse);
    expect(ThemeManager.paletteFor('light').bg, ThemeManager.light.bg);
  });

  test('premium: likhai saaf parhi jaye (4.5:1) — bg aur card dono par', () {
    final p = ThemeManager.premium;
    for (final surface in [p.bg, p.cardWhite]) {
      expect(_contrast(p.textDark, surface), greaterThan(4.5));
      expect(_contrast(p.textMuted, surface), greaterThan(4.5));
      expect(_contrast(p.navyInk, surface), greaterThan(4.5));
      expect(_contrast(p.accent, surface), greaterThan(4.5));
    }
    expect(_contrast(p.onAccent, p.accent), greaterThan(4.5));
    for (final (bg, fg) in [
      (p.flatPurpleBg, p.flatPurpleFg),
      (p.flatCoralBg, p.flatCoralFg),
      (p.flatBlueBg, p.flatBlueFg),
      (p.flatPinkBg, p.flatPinkFg),
      (p.flatTealBg, p.flatTealFg),
      (p.flatAmberBg, p.flatAmberFg),
    ]) {
      expect(_contrast(fg, bg), greaterThan(4.5));
    }
  });
}
