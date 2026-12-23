import 'package:sqflite/sqflite.dart';

import '../models/product.dart';

/// Dec 24 — UNITS BADALNE KA ANDHA KONA. Bill ki har line (sale_items / purchase_items .conversionFactor,
/// returns.lineFactor) par "is unit ki 1 = kitni SMALLEST" jama hota hai, taa ke baad mein delete / wapsi utna hi
/// stock lautaye jitna kaata tha. Magar item ki unit ladder badalne par product ka stock BARI (primary) unit ke
/// hisaab se naye smallest mein badal jata hai (rescaleStockForLadderChange: 6 Bag 6 Bag hi rehte hain) — aur
/// purane bills ke factor purani smallest unit mein reh jate the. نسوار555: pehle Bag = 41 Pkt (factor 41), phir
/// pcs juri (Bag = 492 pcs) => purane bill ki wapsi 41 pcs lautati (12 guna kam), cost 12 guna.
///
///  * Aage se: ladder badalte hi us item ke sab purane factor usi nisbat se ([ladderRatio]) — [restampLineFactors]
///    (ProductRepository.upsert + sync se aayi product edit).
///  * Pehle se bigre: DB v47 mein ek dafa [repairStaleLineFactors] — jo unit aaj bhi ladder mein hai us ka factor
///    ladder wala ([staleFactorFix]).

/// Ladder badalne par purane smallest => naye smallest ki nisbat (stock rescale jaisi). Na badli => 1. PURE.
double ladderRatio(Product before, Product after) {
  if (!rescaleStockForLadderChange(before, after).changed) return 1.0;
  final a = before.smallestUnitFactor(), b = after.smallestUnitFactor();
  if (a <= 0 || b <= 0 || !a.isFinite || !b.isFinite) return 1.0;
  return b / a;
}

/// Bigra hua factor? Unit aaj bhi ladder mein ho aur jama factor ladder se alag => ladder wala; warna null. PURE.
double? staleFactorFix(Product p, String unit, double stored) {
  if (stored <= 0) return null;
  final u = unit.trim().isEmpty ? p.unit : unit;
  if (!p.hasUnit(u)) return null;
  final f = p.smallestPerUnitOf(u);
  if (f <= 0 || (f - stored).abs() < 1e-9) return null;
  return f;
}

const _lineTables = [
  ('sale_items', 'conversionFactor'),
  ('purchase_items', 'conversionFactor'),
  ('returns', 'lineFactor'),
];

/// Ek item ke sab bills ke factor [ratio] guna (ladder badalte hi, isi transaction mein).
Future<void> restampLineFactors(DatabaseExecutor db, String barcode, double ratio) async {
  if (!ratio.isFinite || ratio <= 0 || (ratio - 1).abs() < 1e-9) return;
  for (final (t, c) in _lineTables) {
    await db.rawUpdate('UPDATE $t SET $c = $c * ? WHERE barcode = ? AND $c > 0', [ratio, barcode]);
  }
}

/// DB v47: pehle se bigre factor theek (sirf kai-unit wale items). Wapas: kitni lines badlin.
Future<int> repairStaleLineFactors(DatabaseExecutor db) async {
  final rows = await db.query('products', where: "TRIM(COALESCE(secondaryUnit, '')) != '' AND secondaryUnitQty > 0");
  var fixed = 0;
  for (final r in rows) {
    final p = Product.fromMap(r);
    for (final (t, c) in _lineTables) {
      final lines = await db.query(t, columns: ['id', 'unit', c], where: 'barcode = ? AND $c > 0', whereArgs: [p.barcode]);
      for (final l in lines) {
        final f = staleFactorFix(p, (l['unit'] as String?) ?? '', (l[c] as num?)?.toDouble() ?? 0);
        if (f == null) continue;
        await db.update(t, {c: f}, where: 'id = ?', whereArgs: [l['id']]);
        fixed++;
      }
    }
  }
  return fixed;
}
