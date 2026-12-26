import 'dart:convert';

import '../services/session.dart';
import '../sync/sync_queue_helper.dart';
import 'app_database.dart';
import 'party_repository.dart';

/// Dec 26 (Agency se, Hanna POS mein bhi pakka kiya — test/sync_e2e/two_devices_test.dart): do devices net ke baghair
/// ek hi cheez chhooein to sync ke baad hisaab mein do farq reh sakte hain. Offline mein rokna mumkin nahi, is liye
/// PAKAR KAR dikhate hain (Admin / Manager ko dashboard par laal patti, "Hisaab ki janch" screen):
///  1. ORDER KE 2 BILL: dono devices ne ek hi customer order ka bill banaya (stock + udhaar do dafa).
///     Har bill banne par synced nishan `customer_order:<id>#bill:<invoice>` (order ki value nahi badalti — LWW mein
///     ek bill ka number ghum nahi hota). Ek order ke 2+ zinda (return na hue) bill = farq.
///  2. BILL KA PAID ≠ PAYMENTS: ek device ne bill wali payment mitayi, doosre ne offline wahi payment badli =>
///     payment hat gayi magar bill par paid reh gaya. Bill ka paid = bill ke waqt ka cash ("Sale" cash rows) + bill se
///     juri payments. Return wale bill chhor diye; sirf pichle 90 din mein badle bill (purane / Kotlin bills par ghalat chetawni na aaye).
class OrderDoubleBill {
  const OrderDoubleBill({required this.orderId, required this.customer, required this.bills});
  final String orderId;
  final String customer;

  /// (invoice, total)
  final List<(String, double)> bills;
}

class BillPaidGap {
  const BillPaidGap(
      {required this.invoice, required this.customerId, required this.customer, required this.total, required this.paid, required this.expected});
  final String invoice;
  final int? customerId;
  final String customer;
  final double total, paid, expected;
}

class SyncConflictCheck {
  SyncConflictCheck._();
  static final SyncConflictCheck instance = SyncConflictCheck._();

  static String orderBillKey(String orderId, String invoice) => '${SyncQueueHelper.customerOrderKeyPrefix}$orderId#bill:$invoice';

  /// (orderId, invoice) — PURE, test ke liye.
  static (String, String)? parseOrderBillKey(String key) {
    const p = SyncQueueHelper.customerOrderKeyPrefix;
    if (!key.startsWith(p)) return null;
    final rest = key.substring(p.length);
    final i = rest.indexOf('#bill:');
    if (i <= 0) return null;
    final inv = rest.substring(i + 6);
    return inv.isEmpty ? null : (rest.substring(0, i), inv);
  }

  /// Bill ka sahi paid (bill total se ziada nahi). PURE.
  static double expectedPaid({required double total, required double atSale, required double linked}) {
    final e = atSale + linked;
    return e > total ? total : (e < 0 ? 0 : e);
  }

  Future<List<OrderDoubleBill>> orderDoubleBills() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('app_settings',
        columns: ['key'], where: "key LIKE ?", whereArgs: ['${SyncQueueHelper.customerOrderKeyPrefix}%#bill:%']);
    final byOrder = <String, List<String>>{};
    for (final r in rows) {
      final k = parseOrderBillKey('${r['key']}');
      if (k != null) byOrder.putIfAbsent(k.$1, () => []).add(k.$2);
    }
    final out = <OrderDoubleBill>[];
    for (final e in byOrder.entries) {
      if (e.value.length < 2) continue;
      final marks = List.filled(e.value.length, '?').join(',');
      final live = await db.rawQuery(
          "SELECT s.invoice, s.total, COALESCE(c.name, '') AS name FROM sales s LEFT JOIN customers c ON c.id = s.customerId "
          "WHERE s.invoice IN ($marks) AND s.status != 'returned' ORDER BY s.createdAt",
          e.value);
      if (live.length < 2) continue;
      out.add(OrderDoubleBill(
        orderId: e.key,
        customer: '${live.first['name']}',
        bills: [for (final r in live) ('${r['invoice']}', (r['total'] as num).toDouble())],
      ));
    }
    return out;
  }

  Future<List<BillPaidGap>> billPaidGaps() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery('''
      SELECT s.invoice, s.customerId, s.total, s.paid, COALESCE(c.name, '') AS name,
        COALESCE((SELECT SUM(amount) FROM cash_transactions t
                  WHERE t.reference = s.invoice AND UPPER(t.type) = 'IN' AND t.reason = 'Sale'), 0) AS atSale,
        COALESCE((SELECT SUM(amount) FROM payments p WHERE p.billReference = s.invoice AND p.reference != s.invoice), 0) AS linked
      FROM sales s LEFT JOIN customers c ON c.id = s.customerId
      WHERE s.status != 'returned' AND s.customerId IS NOT NULL
        AND NOT EXISTS (SELECT 1 FROM returns r WHERE r.reference = s.invoice)
        AND s.updatedAt >= ?
    ''', [DateTime.now().subtract(const Duration(days: 90)).millisecondsSinceEpoch]);
    final out = <BillPaidGap>[];
    for (final r in rows) {
      final total = (r['total'] as num).toDouble();
      final paid = (r['paid'] as num).toDouble();
      final expected = expectedPaid(total: total, atSale: (r['atSale'] as num).toDouble(), linked: (r['linked'] as num).toDouble());
      if ((paid - expected).abs() < 1) continue;
      out.add(BillPaidGap(
          invoice: '${r['invoice']}', customerId: r['customerId'] as int?, customer: '${r['name']}', total: total, paid: paid, expected: expected));
    }
    return out;
  }

  /// Sab farq (Admin / Manager ke dashboard ke liye): (order ke 2 bill, bill paid farq).
  Future<(int, int)> counts() async {
    if (!Session.isAdminOrManager) return (0, 0);
    return ((await orderDoubleBills()).length, (await billPaidGaps()).length);
  }

  /// Admin: bill ka paid = payments ka jor, phir customer balance dobara hisaab (Recalculate — balance bill ke paid se
  /// banta hai; is liye seedha delta nahi, ledger se). Dono sync hote hain.
  Future<void> fixBillPaid(BillPaidGap g) async {
    if (!Session.isAdmin) throw StateError('Sirf Admin ye action kar sakta hai');
    final db = await AppDatabase.instance.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final cur = await txn.query('sales', where: 'invoice = ?', whereArgs: [g.invoice], limit: 1);
      if (cur.isEmpty) return;
      if (((cur.first['paid'] as num).toDouble() - g.expected).abs() < 0.01) return;
      await txn.update('sales', {'paid': g.expected, 'updatedAt': now, 'dirty': 1}, where: 'invoice = ?', whereArgs: [g.invoice]);
      await SyncQueueHelper.enqueueSale(txn, g.invoice);
    });
    await PartyRepository.instance.recalculateBalances();
  }

  /// Order se bill bana (CustomerOrderRepository.markDelivered) => synced nishan.
  static String orderBillValue(String orderId, String invoice, int at) => jsonEncode({'orderId': orderId, 'invoice': invoice, 'at': at});
}
