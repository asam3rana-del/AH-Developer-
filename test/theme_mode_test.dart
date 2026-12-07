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
    test('light => light; dark / purana premium => dark', () {
      expect(ThemeManager.resolveMode('light', true), 'light');
      expect(ThemeManager.resolveMode('dark', false), 'dark');
      expect(ThemeManager.resolveMode('premium', null), 'dark');
    });
    test('pehli dafa / ajeeb value => dark (executive)', () {
      expect(ThemeManager.resolveMode(null, true), 'dark');
      expect(ThemeManager.resolveMode(null, false), 'dark');
      expect(ThemeManager.resolveMode(null, null), 'dark');
      expect(ThemeManager.resolveMode('ajeeb', null), 'dark');
    });
  });

  test('paletteFor: sirf do theme, dono premium', () {
    expect(ThemeManager.paletteFor('light').bg, ThemeManager.light.bg);
    expect(ThemeManager.paletteFor('dark').bg, ThemeManager.dark.bg);
    expect(ThemeManager.paletteFor('premium').bg, ThemeManager.dark.bg);
    expect(ThemeManager.light.premium, isTrue);
    expect(ThemeManager.dark.premium, isTrue);
  });

  for (final (name, p) in [('light', ThemeManager.light), ('dark', ThemeManager.dark)]) {
    test('$name: likhai saaf parhi jaye (4.5:1) — bg aur card dono par', () {
      for (final surface in [p.bg, p.cardWhite]) {
        expect(_contrast(p.textDark, surface), greaterThan(4.5), reason: 'textDark');
        expect(_contrast(p.textMuted, surface), greaterThan(4.5), reason: 'textMuted');
        expect(_contrast(p.navyInk, surface), greaterThan(4.5), reason: 'navyInk');
        expect(_contrast(p.accent, surface), greaterThan(4.5), reason: 'accent');
      }
      expect(_contrast(p.onAccent, p.accent), greaterThan(4.5));
      // Navy header par safed likhai.
      expect(_contrast(const Color(0xFFFFFFFF), p.navy), greaterThan(4.5));
      for (final (bg, fg) in [
        (p.flatPurpleBg, p.flatPurpleFg),
        (p.flatCoralBg, p.flatCoralFg),
        (p.flatBlueBg, p.flatBlueFg),
        (p.flatPinkBg, p.flatPinkFg),
        (p.flatTealBg, p.flatTealFg),
        (p.flatAmberBg, p.flatAmberFg),
      ]) {
        expect(_contrast(fg, bg), greaterThan(4.5), reason: '$fg on $bg');
      }
    });
  }
}
