import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../models/misc_entities.dart';
import 'sync_push_plan.dart';
import 'sync_queue_dao.dart';
import 'sync_queue_helper.dart';
import 'sync_types.dart';

/// Backup restore ke baad ki pehli sync. (Dec 26: Hanna Agency se liya.)
///
/// Masla: backup ke andar us waqt ki `sync_queue` bhi hoti hai. Backup ke baad wo entries cloud par ja chuki hon to
/// restore ke baad dobara jati thin: naye phone par (device tag alag) ya 30 din baad (appliedOps saaf) wahi bikri / udhaar
/// cloud par DOOSRI dafa lag jata tha. Is liye restore ke baad pehle cloud ka POORA data aata hai (pull 0), us se
/// milaan hota hai, phir baqi entries jati hain.
class SyncRestore {
  SyncRestore._();

  static const String prefsKey = 'sync_prefs.restored_at';

  /// Is se purani entry ka appliedOps nishan cloud se saaf ho chuka ho sakta hai (30 din), 2 din ki gunjaish.
  static const int _opMemoryMs = 28 * 24 * 60 * 60 * 1000;

  /// Ek hi bill ki entries (bill + stock + udhaar) itne waqt ke andar banti hain.
  static const int _sameBillMs = 5000;

  static Future<void> mark(int nowMs) async => (await SharedPreferences.getInstance()).setInt(prefsKey, nowMs);
  static Future<int?> restoredAt() async => (await SharedPreferences.getInstance()).getInt(prefsKey);
  static Future<void> clear() async => (await SharedPreferences.getInstance()).remove(prefsKey);

  static Map<String, List<SyncDoc>> _collections(PullResult c) => {
        'customer': c.customers,
        'supplier': c.suppliers,
        'product': c.products,
        'sale': c.sales,
        'purchase': c.purchases,
        'payment': c.payments,
        'expense': c.expenses,
        'cash_transaction': c.cashTransactions,
        'return': c.returns,
        'stock_movement': c.stockMovements,
      };

  static String? _docId(String type, SyncDoc d) {
    final sid = d['serverId'];
    if (sid is String && sid.isNotEmpty) return sid;
    return switch (type) {
      'product' => d['barcode'] as String?,
      'sale' => d['invoice'] == null ? null : 'sale:${d['invoice']}',
      'purchase' => d['billNo'] == null ? null : 'purchase:${d['billNo']}',
      _ => null,
    };
  }

  static Map<String, Map<String, SyncDoc>> _index(PullResult c) => {
        for (final e in _collections(c).entries)
          e.key: {
            for (final d in e.value)
              if (_docId(e.key, d) case final id?) id: d,
          },
      };

  static const _counters = {'customer', 'supplier', 'product'};

  /// Record likhne ki clock. Stock / udhaar wale docs ka `updatedAt` har bill se barhta hai, wahan sirf `upsertAt`.
  static int? _writeClock(String type, SyncDoc d) =>
      asMillis(d['upsertAt']) ?? (_counters.contains(type) ? null : asMillis(d['updatedAt']));

  /// Backup ki un entries ko "ja chuki" nishan do jo cloud par pehle se hain. Wapas: kitni.
  static Future<int> settleQueue(Database db, PullResult cloud, {required int restoredAt, required int nowMs}) async {
    final rows = await db.query('sync_queue', where: 'syncedAt IS NULL AND createdAt <= ?', whereArgs: [restoredAt], orderBy: 'createdAt, id');
    if (rows.isEmpty) return 0;
    final entries = rows.map(SyncQueueEntry.fromMap).toList();
    final index = _index(cloud);

    /// Entry ka likha hua (ya us se naya) record cloud par hai?
    bool written(SyncQueueEntry e) {
      final d = index[e.entityType]?[e.entityId];
      if (d == null) return false;
      final mine = asMillis(_payload(e)['updatedAt']) ?? e.createdAt;
      final c = asMillis(d['upsertAt']) ?? asMillis(d['updatedAt']) ?? 0;
      return c >= mine;
    }

    final bills = [
      for (final e in entries)
        if (e.operation == 'upsert' && index.containsKey(e.entityType) && !_counters.contains(e.entityType)) e,
    ];

    bool alreadySent(SyncQueueEntry e) {
      final d = index[e.entityType]?[e.entityId];
      if (d == null) return false; // cloud par hai hi nahi: bhejo
      final changedAfter = (asMillis(d['updatedAt']) ?? 0) > e.createdAt;
      switch (e.operation) {
        case 'increment_stock':
        case 'increment_balance':
          if (d['_deleted'] == true) return changedAfter; // hata hua record dobara zinda na ho
          final ops = d['appliedOps'];
          final applied = ops is Map ? ops : const {};
          if (hasAppliedOp(applied.keys.cast<String>(), e.id, e.createdAt)) return true;
          if (nowMs - e.createdAt < _opMemoryMs && applied.length < 999) return false; // nishan nahi = gayi nahi
          // Nishan saaf ho chuka ho sakta hai: usi bill se faisla.
          final same = [for (final b in bills) if ((b.createdAt - e.createdAt).abs() <= _sameBillMs) b];
          return same.isEmpty ? changedAfter : same.any(written);
        case 'set_stock':
          return changedAfter; // poora stock likhne wali purani entry naye cloud stock ko na mitaye
        case 'delete':
          final c = _writeClock(e.entityType, d);
          return d['_deleted'] == true || (c != null && c > e.createdAt);
        case 'upsert':
          final mine = asMillis(_payload(e)['updatedAt']) ?? e.createdAt;
          final c = _writeClock(e.entityType, d);
          return c != null && c > mine;
        default:
          return false;
      }
    }

    final sent = [for (final e in entries) if (alreadySent(e)) e.id!];
    final batch = db.batch();
    for (final id in sent) {
      batch.update('sync_queue', {'syncedAt': nowMs, 'lastError': 'restore: pehle se cloud par'}, where: 'id = ?', whereArgs: [id]);
    }
    await batch.commit(noResult: true);
    return sent.length;
  }

  static Map<String, Object?> _payload(SyncQueueEntry e) {
    try {
      return decodePayload(e.payloadJson);
    } catch (_) {
      return const {};
    }
  }

  /// Jo record is device par hai magar cloud par kabhi gaya hi nahi: bhejne ki list mein (warna sirf isi device par rehta).
  /// Hifazat: kisi qism ke zyada tar record cloud se na milein to (doosri dukaan ka backup / khali cloud) kuch nahi bhejta.
  static Future<int> queueMissing(Database db, PullResult cloud) async {
    final index = _index(cloud);
    var queued = 0;
    Future<void> check(String type, String table, String key, String Function(Object) id, Future<void> Function(DatabaseExecutor, Map<String, Object?>) send) async {
      final docs = index[type]!;
      if (docs.isEmpty) return;
      final waiting = {
        for (final r in await db.query('sync_queue',
            columns: ['entityId'], where: 'syncedAt IS NULL AND entityType = ?', whereArgs: [type]))
          r['entityId'],
      };
      final missing = <Map<String, Object?>>[];
      var present = 0;
      for (final r in await db.query(table)) {
        final k = r[key];
        if (k == null || '$k'.trim().isEmpty) continue; // pehchan nahi: dohra na ban jaye
        if (docs.containsKey(id(k))) {
          present++;
        } else if (!waiting.contains(id(k))) {
          missing.add(r);
        }
      }
      if (missing.isEmpty || missing.length > present) return;
      await db.transaction((txn) async {
        for (final r in missing) {
          await send(txn, r);
        }
      });
      queued += missing.length;
    }

    String same(Object k) => '$k';
    double num0(Object? v) => v is num ? v.toDouble() : 0;
    await check('customer', 'customers', 'serverId', same, (t, r) async {
      await SyncQueueHelper.enqueueCustomer(t, r['id'] as int);
      if (num0(r['balance']) != 0) {
        await SyncQueueHelper.enqueueBalanceDelta(t, customer: true, partyId: r['id'] as int, delta: num0(r['balance']));
      }
    });
    await check('supplier', 'suppliers', 'serverId', same, (t, r) async {
      await SyncQueueHelper.enqueueSupplier(t, r['id'] as int);
      if (num0(r['balance']) != 0) {
        await SyncQueueHelper.enqueueBalanceDelta(t, customer: false, partyId: r['id'] as int, delta: num0(r['balance']));
      }
    });
    await check('product', 'products', 'barcode', same, (t, r) async {
      await SyncQueueHelper.enqueueProduct(t, r['barcode'] as String);
      if (num0(r['stock']) != 0) await SyncQueueHelper.enqueueStockDelta(t, r['barcode'] as String, num0(r['stock']));
    });
    await check('sale', 'sales', 'invoice', (k) => 'sale:$k', (t, r) => SyncQueueHelper.enqueueSale(t, r['invoice'] as String));
    await check('purchase', 'purchases', 'billNo', (k) => 'purchase:$k', (t, r) => SyncQueueHelper.enqueuePurchase(t, r['billNo'] as String));
    await check('payment', 'payments', 'serverId', same, (t, r) => SyncQueueHelper.enqueuePayment(t, r['id'] as int));
    await check('expense', 'expenses', 'serverId', same, (t, r) => SyncQueueHelper.enqueueExpense(t, r['id'] as int));
    await check('cash_transaction', 'cash_transactions', 'serverId', same, (t, r) => SyncQueueHelper.enqueueCashTransaction(t, r['id'] as int));
    await check('return', 'returns', 'serverId', same, (t, r) => SyncQueueHelper.enqueueReturn(t, r['id'] as int));
    await check('stock_movement', 'stock_movements', 'serverId', same, (t, r) => SyncQueueHelper.enqueueStockMovement(t, r['id'] as int));
    return queued;
  }

  /// Abhi tak cloud par na gayi entries.
  static Future<int> unsent(DatabaseExecutor db) => SyncQueueDao(db).pendingCount();
}
