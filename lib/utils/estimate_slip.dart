import '../db/estimate_repository.dart';
import 'slip_pdf_data.dart';

/// Estimate ka PDF (wahi premium slip jo bill / payment ke liye) — PURE, test ho sakta hai.
/// Upar "ESTIMATE", neeche saaf likha ke ye bill nahi: rate badal sakte hain, stock / khata par asar nahi.
const String estimateFooter = 'یہ صرف تخمینہ ہے، بل نہیں۔ ریٹ بدل سکتے ہیں۔';

SlipPdfData estimateSlipData(Estimate e, {String shopName = '', String shopPhone = ''}) {
  final t = e.totals;
  return SlipPdfData(
    title: 'ESTIMATE',
    shopName: shopName,
    shopPhone: shopPhone,
    partyName: e.customerName,
    meta: [
      SlipKv('Estimate no', e.number, bold: true),
      SlipKv('Date', slipDateTime(DateTime.fromMillisecondsSinceEpoch(e.createdAt))),
    ],
    blocks: [
      SlipBlock(
        headers: const ['Item', 'Qty', 'Rate', 'Amount'],
        weights: const [3.2, 1.3, 1.1, 1.3],
        rows: [
          for (final l in e.draft.lines)
            [l.itemName, '${slipQty(l.qty)}${l.unit.isEmpty ? '' : ' ${l.unit}'}', slipRate(l.unitPrice), slipMoney(l.amount)],
        ],
        lines: [
          if (t.discount > 0.009) ...[
            SlipKv('Subtotal', slipMoney(t.subtotal)),
            SlipKv('Discount', '- ${slipMoney(t.discount)}'),
          ],
          SlipKv('Estimated total', slipMoney(t.total), bold: true),
        ],
      ),
    ],
    footer: estimateFooter,
  );
}

/// PDF na ban sake to WhatsApp ke liye saada text (clipboard).
String estimateText(Estimate e, {String shopName = ''}) {
  final t = e.totals;
  final b = StringBuffer()
    ..writeln(shopName.trim().isEmpty ? 'ESTIMATE' : '${shopName.trim()} — ESTIMATE')
    ..writeln('${e.number} · ${slipDate(DateTime.fromMillisecondsSinceEpoch(e.createdAt))}');
  if (e.customerName.trim().isNotEmpty) b.writeln(e.customerName.trim());
  b.writeln();
  for (final l in e.draft.lines) {
    b.writeln('${l.itemName}  ${slipQty(l.qty)}${l.unit.isEmpty ? '' : ' ${l.unit}'} × ${slipRate(l.unitPrice)} = ${slipMoney(l.amount)}');
  }
  b.writeln();
  if (t.discount > 0.009) b.writeln('Discount: - ${slipMoney(t.discount)}');
  b
    ..writeln('Estimated total: ${slipMoney(t.total)}')
    ..write(estimateFooter);
  return b.toString();
}
