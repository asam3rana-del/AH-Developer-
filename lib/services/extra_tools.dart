import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/loc.dart';

/// Kiryana POS ke "extra" hisse — dukaan ke asal kaam (sale / purchase / khata / stock) se hat kar.
/// Settings > Extra tools se on / off. OFF karne se sirf menu / button chhupta hai — DATA KABHI NAHI MITTA,
/// dobara ON karte hi sab wapas. Har device ki apni pasand (sync nahi hoti).
///
/// Default: sab ON (purani dukaanon par kuch na badle).
enum ExtraTool { amanat, shopRent, workers, utilityBills, zakat, shellLedger }

class ExtraTools {
  ExtraTools._();

  /// Badalne par +1 — screens (Dashboard, Settings, Party) is ko sun kar dobara banti hain.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);
  static final Map<ExtraTool, bool> _on = {for (final t in ExtraTool.values) t: true};

  static String _key(ExtraTool t) => 'extra_tool_${t.name}';

  static bool on(ExtraTool t) => _on[t] ?? true;

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      for (final t in ExtraTool.values) {
        _on[t] = p.getBool(_key(t)) ?? true;
      }
      revision.value++;
    } catch (_) {}
  }

  static Future<void> set(ExtraTool t, bool v) async {
    _on[t] = v;
    revision.value++;
    try {
      (await SharedPreferences.getInstance()).setBool(_key(t), v);
    } catch (_) {}
  }

  /// Test ke liye.
  @visibleForTesting
  static void resetForTest() {
    for (final t in ExtraTool.values) {
      _on[t] = true;
    }
  }

  static String title(ExtraTool t) => switch (t) {
        ExtraTool.amanat => Loc.t('Deposit / Loan', 'امانت / قرض'),
        ExtraTool.shopRent => Loc.t('Shop Rents', 'دکانوں کا کرایہ'),
        ExtraTool.workers => Loc.t('Workers', 'ورکرز'),
        ExtraTool.utilityBills => Loc.t('Utility Bills', 'یوٹیلیٹی بلز'),
        ExtraTool.zakat => Loc.t('Zakat', 'زکوٰۃ'),
        ExtraTool.shellLedger => Loc.t('Shell Ledger', 'شیل لیجر'),
      };
}
