import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dashboard ki chhoti settings (sirf is device par — har counter ki apni marzi).
class DashboardPrefs {
  DashboardPrefs._();

  static const _keyHide = 'dash_hide_amounts';
  static const _keyBoard = 'dash_board_style';

  /// Dashboard ka design (Dec 24): 'new' = Garments jaisa board (cards + chart + live sales), 'old' = pehle wala.
  /// null = khud: tablet / PC par naya, phone par pehle wala.
  static final ValueNotifier<String?> boardStyle = ValueNotifier<String?>(null);

  /// Is chaurai par naya board dikhana hai? (tablet / PC = 700+)
  static bool useBoard(double width) => switch (boardStyle.value) {
        'new' => true,
        'old' => false,
        _ => width >= 700,
      };

  static Future<void> setBoardStyle(String v) async {
    boardStyle.value = v;
    final p = await SharedPreferences.getInstance();
    await p.setString(_keyBoard, v);
  }

  /// true (default) => Aaj ki sale, Munafa, Lene hain, Dene hain "Rs ••••"; card tap karne par dikhte hain.
  /// Gahak counter ke saamne khara ho to dukaan ka hisaab nazar na aaye.
  static final ValueNotifier<bool> hideAmounts = ValueNotifier<bool>(true);

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    hideAmounts.value = p.getBool(_keyHide) ?? true;
    boardStyle.value = p.getString(_keyBoard);
  }

  static Future<void> setHideAmounts(bool v) async {
    hideAmounts.value = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_keyHide, v);
  }
}
