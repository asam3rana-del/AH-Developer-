/// BILL MEIN WAPSI DIKHANA: partial return ke baad `sale_items` mein sirf bacha hua maal rehta hai (wapas line
/// ghat jati / mit jati hai), is liye bill "khud hi chhota" dikhta tha. Dukaandar chahta hai: bill POORA dikhe
/// (jaisa becha tha) aur neeche wapsi minus ho kar net bane.
///
/// `returns` table (reference = invoice, type = 'sale') se: har barcode ki wapas qty + raqam. PURE — test mein.
library;

import 'package:sqflite/sqflite.dart' show DatabaseExecutor;

class BillLine {
  const BillLine({
    required this.barcode,
    required this.product,
    required this.qty,
    required this.unit,
    required this.unitPrice,
    required this.amount,
  });
  final String barcode;
  final String product;
  final double qty;
  final String unit;
  final double unitPrice;
  final double amount;
}

class ReturnedLine {
  const ReturnedLine({required this.product, required this.qty, required this.unit, required this.amount});
  final String product;
  final double qty;
  final String unit;

  /// Wapsi ki raqam (bill ke discount ke hisaab se — jo customer ke baqaye se kati).
  final double amount;
}

class ReturnRow {
  const ReturnRow(this.barcode, this.qty, this.amount);
  final String barcode;
  final double qty;
  final double amount;
}

/// [remaining]: bill ki maujooda lines; [returns]: us bill ki wapsi rows; [products]: barcode => (naam, unit)
/// un lines ke liye jo poori wapas ho kar bill se mit gayin.
/// Wapis: (poora bill jaisa becha tha, wapas lines). Wapsi na ho to (remaining, []).
(List<BillLine>, List<ReturnedLine>) withReturnsShown(
  List<BillLine> remaining,
  List<ReturnRow> returns, {
  Map<String, (String, String)> products = const {},
}) {
  if (returns.isEmpty) return (remaining, const []);
  final byCode = <String, (double, double)>{};
  for (final r in returns) {
    final p = byCode[r.barcode] ?? (0.0, 0.0);
    byCode[r.barcode] = (p.$1 + r.qty, p.$2 + r.amount);
  }
  final full = <BillLine>[];
  final back = <ReturnedLine>[];
  for (final l in remaining) {
    final r = byCode.remove(l.barcode);
    if (r == null) {
      full.add(l);
      continue;
    }
    full.add(BillLine(
      barcode: l.barcode,
      product: l.product,
      qty: l.qty + r.$1,
      unit: l.unit,
      unitPrice: l.unitPrice,
      amount: l.amount + r.$1 * l.unitPrice,
    ));
    back.add(ReturnedLine(product: l.product, qty: r.$1, unit: l.unit, amount: r.$2));
  }
  // Poori wapas ho kar bill se mit chuki lines.
  for (final e in byCode.entries) {
    final (name, unit) = products[e.key] ?? (e.key, '');
    final (qty, amount) = e.value;
    full.add(BillLine(
      barcode: e.key,
      product: name,
      qty: qty,
      unit: unit,
      unitPrice: qty > 0 ? amount / qty : amount,
      amount: amount,
    ));
    back.add(ReturnedLine(product: name, qty: qty, unit: unit, amount: amount));
  }
  return (full, back);
}

/// [invoices] ki sale wapsi rows + mit chuki lines ke naam (products se).
Future<(Map<String, List<ReturnRow>>, Map<String, (String, String)>)> loadSaleReturns(
  DatabaseExecutor db,
  Iterable<String> invoices,
) async {
  final list = invoices.toSet().toList();
  final byInvoice = <String, List<ReturnRow>>{};
  final codes = <String>{};
  for (var i = 0; i < list.length; i += 400) {
    final chunk = list.sublist(i, i + 400 > list.length ? list.length : i + 400);
    final rows = await db.rawQuery(
      "SELECT reference, barcode, qty, amount FROM returns WHERE type = 'sale' AND reference IN "
      '(${List.filled(chunk.length, '?').join(',')}) ORDER BY id',
      chunk,
    );
    for (final r in rows) {
      final code = (r['barcode'] as String?) ?? '';
      codes.add(code);
      (byInvoice[(r['reference'] as String?) ?? ''] ??= []).add(ReturnRow(
        code,
        (r['qty'] as num?)?.toDouble() ?? 0,
        (r['amount'] as num?)?.toDouble() ?? 0,
      ));
    }
  }
  final products = <String, (String, String)>{};
  final cl = codes.toList();
  for (var i = 0; i < cl.length; i += 400) {
    final chunk = cl.sublist(i, i + 400 > cl.length ? cl.length : i + 400);
    final rows = await db.rawQuery(
      'SELECT barcode, name, unit FROM products WHERE barcode IN (${List.filled(chunk.length, '?').join(',')})',
      chunk,
    );
    for (final r in rows) {
      products[(r['barcode'] as String?) ?? ''] = ((r['name'] as String?) ?? '', (r['unit'] as String?) ?? '');
    }
  }
  return (byInvoice, products);
}
