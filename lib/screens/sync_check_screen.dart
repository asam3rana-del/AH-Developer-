import 'package:flutter/material.dart';

import '../db/sync_conflict_check.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/app_ui.dart';
import 'sale_screen.dart';

/// "Hisaab ki janch" (Dec 26): do devices offline ek hi cheez chhooein to sync ke baad ke farq —
/// order ke 2 bill, aur bill ka paid ≠ payments. Dashboard ki laal patti se khulti hai.
class SyncCheckScreen extends StatefulWidget {
  const SyncCheckScreen({super.key});

  @override
  State<SyncCheckScreen> createState() => _SyncCheckScreenState();
}

class _SyncCheckScreenState extends State<SyncCheckScreen> {
  List<OrderDoubleBill>? _orders;
  List<BillPaidGap>? _gaps;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final o = await SyncConflictCheck.instance.orderDoubleBills();
    final g = await SyncConflictCheck.instance.billPaidGaps();
    if (!mounted) return;
    setState(() {
      _orders = o;
      _gaps = g;
    });
  }

  Future<void> _openBill(String invoice) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SaleScreen(editInvoice: invoice)));
    await _load();
  }

  Future<void> _fix(BillPaidGap g) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Fix this bill?', 'یہ بل ٹھیک کریں؟')),
        content: Text(Loc.t(
            'Bill ${g.invoice} (${g.customer}): paid Rs ${g.paid.round()} -> Rs ${g.expected.round()} (payments total). '
                "The customer's balance changes by Rs ${(g.paid - g.expected).round()}.",
            'بل ${g.invoice} (${g.customer}): ادا شدہ Rs ${g.paid.round()} -> Rs ${g.expected.round()} (ادائیگیوں کا جوڑ)۔ '
                'کسٹمر کا بیلنس Rs ${(g.paid - g.expected).round()} بدلے گا۔')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Yes, fix', 'ہاں، ٹھیک کریں'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await SyncConflictCheck.instance.fixBillPaid(g);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final orders = _orders, gaps = _gaps;
    Widget card(Widget child) => Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(12), border: Border.all(color: p.border)),
          child: child,
        );
    Widget head(String t, int n) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
          child: Row(children: [
            Icon(n == 0 ? Icons.check_circle_outline : Icons.error_outline, color: n == 0 ? AppTone.good.fg : AppTone.bad.fg, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text(t, style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark))),
            Text(n == 0 ? Loc.t('OK', 'ٹھیک') : '$n', style: TextStyle(fontWeight: FontWeight.w800, color: n == 0 ? AppTone.good.fg : AppTone.bad.fg)),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: Text(Loc.t('Account check', 'حساب کی جانچ'))),
      body: orders == null || gaps == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.all(14), children: [
                Text(
                    Loc.t('When two devices work offline on the same thing, sync can leave these. Fix them here.',
                        'جب دو ڈیوائسز بغیر نیٹ ایک ہی چیز پر کام کریں تو سنک کے بعد یہ فرق رہ سکتے ہیں۔ یہاں ٹھیک کریں۔'),
                    style: TextStyle(color: p.textMuted, fontSize: 12.5)),
                head(Loc.t('Order with 2 bills', 'آرڈر کے 2 بل'), orders.length),
                for (final o in orders)
                  card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${o.customer.isEmpty ? '-' : o.customer} · ${Loc.t('order', 'آرڈر')} ${o.orderId}',
                        style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
                    const SizedBox(height: 4),
                    Text(Loc.t('Stock and credit were applied twice. Open one bill and Return / Delete it.',
                        'اسٹاک اور ادھار دو دفعہ لگا۔ ایک بل کھول کر ریٹرن / ڈیلیٹ کریں۔'),
                        style: TextStyle(fontSize: 12, color: p.textMuted)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 6, children: [
                      for (final (inv, total) in o.bills)
                        OutlinedButton(onPressed: () => _openBill(inv), child: Text('$inv · Rs ${total.round()}')),
                    ]),
                  ])),
                head(Loc.t("Bill's paid ≠ payments", 'بل کا ادا شدہ ≠ ادائیگیاں'), gaps.length),
                for (final g in gaps)
                  card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${g.invoice} · ${g.customer}', style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
                    const SizedBox(height: 4),
                    Text(
                        Loc.t('Paid on bill: Rs ${g.paid.round()} · Payments total: Rs ${g.expected.round()}',
                            'بل پر ادا شدہ: Rs ${g.paid.round()} · ادائیگیوں کا جوڑ: Rs ${g.expected.round()}'),
                        style: TextStyle(fontSize: 12, color: p.textMuted)),
                    const SizedBox(height: 8),
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      OutlinedButton(onPressed: () => _openBill(g.invoice), child: Text(Loc.t('Open bill', 'بل کھولیں'))),
                      if (Session.isAdmin) ...[
                        const SizedBox(width: 8),
                        FilledButton(
                            onPressed: () => _fix(g),
                            child: Text(Loc.t('Fix (Rs ${g.expected.round()})', 'ٹھیک کریں (Rs ${g.expected.round()})'))),
                      ],
                    ]),
                  ])),
              ]),
            ),
    );
  }
}
