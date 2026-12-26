import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/models/misc_entities.dart';
import 'package:ah_developer_kiryana_store/sync/sync_apply.dart';
import 'package:ah_developer_kiryana_store/sync/sync_pull_plan.dart';
import 'package:ah_developer_kiryana_store/sync/sync_push_plan.dart';
import 'package:ah_developer_kiryana_store/sync/sync_queue_dao.dart';
import 'package:ah_developer_kiryana_store/sync/sync_queue_helper.dart';
import 'package:ah_developer_kiryana_store/sync/clock_check.dart';
import 'package:ah_developer_kiryana_store/sync/sync_repository.dart';
import 'package:ah_developer_kiryana_store/sync/sync_restore.dart';
import 'package:ah_developer_kiryana_store/sync/sync_types.dart';

/// Backup restore + sync: do phone aur ek cloud. Restore ke baad (purana backup, naya phone, 40 din purana, chalti sync)
/// dono phone aur cloud ka stock / udhaar ek jaisa aur SAHI rahe — koi bikri dobara na lage, koi record sirf ek phone par na rahe.
Future<String> _fakeHash(String p) async => 'hash($p)';

const _sync = 'updatedAt INTEGER NOT NULL DEFAULT 0, dirty INTEGER NOT NULL DEFAULT 1';

Future<Database> _memDb() async {
  final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath, options: OpenDatabaseOptions(singleInstance: false));
  Future<void> x(String sql) => db.execute(sql);
  await x('''CREATE TABLE customers (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
    phone TEXT NOT NULL DEFAULT '', creditLimit REAL NOT NULL DEFAULT 0, openingBalance REAL NOT NULL DEFAULT 0,
    balance REAL NOT NULL DEFAULT 0, stuckBalance REAL NOT NULL DEFAULT 0, serverId TEXT, $_sync)''');
  await x('''CREATE TABLE suppliers (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
    phone TEXT NOT NULL DEFAULT '', openingBalance REAL NOT NULL DEFAULT 0, balance REAL NOT NULL DEFAULT 0,
    serverId TEXT, $_sync)''');
  await x('''CREATE TABLE products (barcode TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT '', cost REAL NOT NULL DEFAULT 0, salePrice REAL NOT NULL DEFAULT 0,
    stock REAL NOT NULL DEFAULT 0, reorderLevel REAL NOT NULL DEFAULT 0, expiry TEXT NOT NULL DEFAULT '',
    unit TEXT NOT NULL DEFAULT 'pcs', unitSize INTEGER NOT NULL DEFAULT 1, unitNote TEXT NOT NULL DEFAULT '',
    secondaryUnit TEXT NOT NULL DEFAULT '', secondaryUnitQty REAL NOT NULL DEFAULT 0,
    wholesalePrice REAL NOT NULL DEFAULT 0, openingStock REAL NOT NULL DEFAULT 0,
    tertiaryUnit TEXT NOT NULL DEFAULT '', tertiaryUnitQty REAL NOT NULL DEFAULT 0,
    $_sync, searchTag TEXT NOT NULL DEFAULT '',
    defaultUnitIndex INTEGER NOT NULL DEFAULT -1, quickSaleDefaultUnitIndex INTEGER NOT NULL DEFAULT -1)''');
  await x('''CREATE TABLE users (username TEXT PRIMARY KEY NOT NULL, displayName TEXT NOT NULL,
    role TEXT NOT NULL, passwordHash TEXT NOT NULL, active INTEGER NOT NULL DEFAULT 1,
    phone TEXT NOT NULL DEFAULT '', permissions TEXT NOT NULL DEFAULT '')''');
  await x('''CREATE TABLE audit (id INTEGER PRIMARY KEY AUTOINCREMENT, username TEXT NOT NULL,
    action TEXT NOT NULL, reference TEXT NOT NULL DEFAULT '', details TEXT NOT NULL DEFAULT '',
    createdAt INTEGER NOT NULL)''');
  await x('''CREATE TABLE sync_queue (id INTEGER PRIMARY KEY AUTOINCREMENT, entityType TEXT NOT NULL,
    entityId TEXT NOT NULL, operation TEXT NOT NULL, payloadJson TEXT NOT NULL, createdAt INTEGER NOT NULL,
    syncedAt INTEGER, retryCount INTEGER NOT NULL DEFAULT 0, lastError TEXT)''');
  await x('''CREATE TABLE sales (invoice TEXT PRIMARY KEY NOT NULL, customerId INTEGER, subtotal REAL NOT NULL,
    discount REAL NOT NULL, tax REAL NOT NULL, total REAL NOT NULL, paid REAL NOT NULL,
    paymentMethod TEXT NOT NULL, saleType TEXT NOT NULL DEFAULT 'retail', createdAt INTEGER NOT NULL,
    status TEXT NOT NULL DEFAULT 'active', $_sync, dueDate INTEGER NOT NULL DEFAULT 0, customerServerId TEXT)''');
  await x('''CREATE TABLE sale_items (id INTEGER PRIMARY KEY AUTOINCREMENT, invoice TEXT NOT NULL,
    barcode TEXT NOT NULL, product TEXT NOT NULL, qty REAL NOT NULL, unit TEXT NOT NULL DEFAULT '',
    unitPrice REAL NOT NULL, cost REAL NOT NULL, amount REAL NOT NULL, conversionFactor REAL NOT NULL DEFAULT 0,
    pendingQty REAL NOT NULL DEFAULT 0, pendingEst REAL NOT NULL DEFAULT 0, backfillLog TEXT NOT NULL DEFAULT '')''');
  await x('''CREATE TABLE purchases (billNo TEXT PRIMARY KEY NOT NULL, supplierId INTEGER, total REAL NOT NULL,
    paid REAL NOT NULL, createdAt INTEGER NOT NULL, subtotal REAL NOT NULL DEFAULT 0,
    discount REAL NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'active', $_sync,
    dueDate INTEGER NOT NULL DEFAULT 0, supplierInvoiceNo TEXT NOT NULL DEFAULT '', supplierServerId TEXT)''');
  await x('''CREATE TABLE purchase_items (id INTEGER PRIMARY KEY AUTOINCREMENT, billNo TEXT NOT NULL,
    barcode TEXT NOT NULL, qty REAL NOT NULL, unitCost REAL NOT NULL, amount REAL NOT NULL,
    unit TEXT NOT NULL DEFAULT '', conversionFactor REAL NOT NULL DEFAULT 0, itemName TEXT NOT NULL DEFAULT '',
    retailRate REAL NOT NULL DEFAULT 0, wholesaleRate REAL NOT NULL DEFAULT 0,
    shopkeeperRate REAL NOT NULL DEFAULT 0)''');
  await x('''CREATE TABLE payments (id INTEGER PRIMARY KEY AUTOINCREMENT, reference TEXT NOT NULL,
    partyType TEXT NOT NULL, partyId INTEGER, amount REAL NOT NULL, method TEXT NOT NULL,
    note TEXT NOT NULL DEFAULT '', createdAt INTEGER NOT NULL, serverId TEXT, $_sync,
    billReference TEXT NOT NULL DEFAULT '', partyServerId TEXT)''');
  await x('''CREATE TABLE expenses (id INTEGER PRIMARY KEY AUTOINCREMENT, category TEXT NOT NULL,
    description TEXT NOT NULL, amount REAL NOT NULL, method TEXT NOT NULL DEFAULT 'cash',
    createdAt INTEGER NOT NULL, serverId TEXT, $_sync)''');
  await x('''CREATE TABLE cash_transactions (id INTEGER PRIMARY KEY AUTOINCREMENT, type TEXT NOT NULL,
    method TEXT NOT NULL, amount REAL NOT NULL, reason TEXT NOT NULL DEFAULT '',
    reference TEXT NOT NULL DEFAULT '', createdAt INTEGER NOT NULL, serverId TEXT, $_sync)''');
  await x('CREATE TABLE units (name TEXT PRIMARY KEY NOT NULL)');
  await x('CREATE TABLE categories (name TEXT PRIMARY KEY NOT NULL)');
  await x('''CREATE TABLE returns (id INTEGER PRIMARY KEY AUTOINCREMENT, reference TEXT NOT NULL,
    type TEXT NOT NULL, barcode TEXT NOT NULL, qty REAL NOT NULL, amount REAL NOT NULL,
    createdAt INTEGER NOT NULL, serverId TEXT, $_sync)''');
  await x('''CREATE TABLE stock_movements (id INTEGER PRIMARY KEY AUTOINCREMENT, barcode TEXT NOT NULL,
    type TEXT NOT NULL, qty REAL NOT NULL, unit TEXT NOT NULL DEFAULT '', cost REAL NOT NULL DEFAULT 0,
    reference TEXT NOT NULL DEFAULT '', note TEXT NOT NULL DEFAULT '', createdAt INTEGER NOT NULL,
    serverId TEXT, $_sync)''');
  await x('''CREATE TABLE zakat_years (id INTEGER PRIMARY KEY AUTOINCREMENT, startDate INTEGER NOT NULL,
    endDate INTEGER NOT NULL, assetsSnapshot REAL NOT NULL, totalPayable REAL NOT NULL,
    currency TEXT NOT NULL DEFAULT 'Rs', calendarType TEXT NOT NULL DEFAULT 'islamic',
    createdAt INTEGER NOT NULL, serverId TEXT, $_sync)''');
  await x('''CREATE TABLE zakat_payments (id INTEGER PRIMARY KEY AUTOINCREMENT, zakatYearId INTEGER NOT NULL,
    amount REAL NOT NULL, method TEXT NOT NULL DEFAULT 'cash', note TEXT NOT NULL DEFAULT '',
    category TEXT NOT NULL DEFAULT '', paymentDate INTEGER NOT NULL, createdAt INTEGER NOT NULL,
    serverId TEXT, $_sync)''');
  await x('''CREATE TABLE shell_customers (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
    phone TEXT NOT NULL DEFAULT '', shellsOwed INTEGER NOT NULL DEFAULT 0, createdAt INTEGER NOT NULL,
    serverId TEXT, $_sync)''');
  await x('''CREATE TABLE shell_transactions (id INTEGER PRIMARY KEY AUTOINCREMENT, customerId INTEGER NOT NULL,
    type TEXT NOT NULL, qty INTEGER NOT NULL, note TEXT NOT NULL DEFAULT '', createdAt INTEGER NOT NULL,
    serverId TEXT, $_sync)''');
  await x('''CREATE TABLE shop_empty_shell_log (id INTEGER PRIMARY KEY AUTOINCREMENT, delta INTEGER NOT NULL,
    reason TEXT NOT NULL, note TEXT NOT NULL DEFAULT '', createdAt INTEGER NOT NULL, serverId TEXT, $_sync)''');
  await x('''CREATE TABLE shop_rents (id INTEGER PRIMARY KEY AUTOINCREMENT, shopName TEXT NOT NULL,
    landlord TEXT NOT NULL DEFAULT '', phone TEXT NOT NULL DEFAULT '', dueDay INTEGER NOT NULL DEFAULT 1,
    startYm TEXT NOT NULL, autoApply INTEGER NOT NULL DEFAULT 1, active INTEGER NOT NULL DEFAULT 1,
    note TEXT NOT NULL DEFAULT '', createdAt INTEGER NOT NULL DEFAULT 0, serverId TEXT,
    updatedAt INTEGER NOT NULL DEFAULT 0)''');
  await x('''CREATE TABLE shop_rent_terms (shopId INTEGER NOT NULL, fromYm TEXT NOT NULL,
    monthlyRent REAL NOT NULL, PRIMARY KEY (shopId, fromYm))''');
  await x('''CREATE TABLE shop_rent_ledger (id INTEGER PRIMARY KEY AUTOINCREMENT, shopId INTEGER NOT NULL,
    kind TEXT NOT NULL, ym TEXT NOT NULL DEFAULT '', amount REAL NOT NULL, method TEXT NOT NULL DEFAULT 'cash',
    note TEXT NOT NULL DEFAULT '', expenseId INTEGER, cashId INTEGER, createdAt INTEGER NOT NULL DEFAULT 0,
    serverId TEXT, expenseServerId TEXT, cashServerId TEXT, updatedAt INTEGER NOT NULL DEFAULT 0)''');
  await x("CREATE UNIQUE INDEX index_shop_rent_charge ON shop_rent_ledger (shopId, ym) WHERE kind = 'charge'");
  await x('CREATE TABLE app_settings (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)');
  await x('''CREATE TABLE cash_register (date TEXT PRIMARY KEY NOT NULL, openingCash REAL NOT NULL DEFAULT 0,
    closingCash REAL NOT NULL DEFAULT 0, openingBank REAL NOT NULL DEFAULT 0,
    closingBank REAL NOT NULL DEFAULT 0, closed INTEGER NOT NULL DEFAULT 0)''');
  return db;
}

/// Virtual clock (ms). Every sync moves it forward one minute, so the pull overlap window re-delivers recent
/// documents on later syncs exactly like production does (apply must be idempotent).
int _clock = 2000000000000;

/// One in-memory cloud shared by all phones.
class FakeCloud {
  final Map<String, Map<String, Map<String, Object?>>> docs = {};
  static const branch = 'b1';

  void seed(String collection, String id, Map<String, Object?> doc) {
    docs.putIfAbsent(collection, () => {})[id] = {...doc, 'updatedAt': _clock, 'branchId': branch, '_deleted': false};
  }

  Map<String, Object?>? doc(String collection, String id) => docs[collection]?[id];
  double number(String collection, String id, String field) => (doc(collection, id)![field] as num).toDouble();
}

class Phone {
  final String tag;
  final Database db;
  int checkpoint = 0;
  bool online = true;
  bool loseNextReply = false;
  bool pushDown = false; // pushes fail, pulls still work
  Phone(this.tag, this.db);
}

class PhoneBackend implements SyncBackend {
  final FakeCloud cloud;
  final Phone phone;
  PhoneBackend(this.cloud, this.phone);

  @override
  Future<bool> push(SyncQueueEntry entry) async {
    if (!phone.online || phone.pushDown) throw const SyncOfflineException('no internet');
    final collection = collectionFor(entry.entityType);
    if (collection == null) throw SyncPushException('Unknown entity type: ${entry.entityType}');
    final col = cloud.docs.putIfAbsent(collection, () => {});
    final snap = col[entry.entityId];
    final ts = _clock;
    switch (entry.operation) {
      case 'increment_stock':
      case 'increment_balance':
        final delta = (decodePayload(entry.payloadJson)['delta'] as num).toDouble();
        final plan = planIncrement(
          exists: snap != null,
          data: snap,
          operation: entry.operation,
          delta: delta,
          updatedAtValue: ts,
          branchId: FakeCloud.branch,
          opId: buildOpId(phone.tag, entry.id, entry.createdAt),
          nowTs: ts,
          entityId: entry.entityId,
          seedFields: const {},
        );
        if (!plan.skip) {
          final cur = (snap?[plan.incrementField] as num?)?.toDouble() ?? 0.0;
          col[entry.entityId] = {...?snap, plan.incrementField: cur + plan.delta, ...plan.otherFields, 'pushedAt': ts};
        }
      case 'upsert':
        final st = stampPayload(decodePayload(entry.payloadJson), FakeCloud.branch, ts);
        if (shouldApplyUpsert(st.incomingUpdatedAt, upsertClock(snap))) {
          col[entry.entityId] = {...?snap, ...st.map, 'upsertAt': st.incomingUpdatedAt, 'pushedAt': ts};
        }
      case 'delete':
        if (shouldApplyDelete(ts, asMillis(snap?['updatedAt']))) {
          col[entry.entityId] = {...?snap, ...tombstone(entry.entityId, ts, FakeCloud.branch), 'pushedAt': ts};
        }
      default:
        return false;
    }
    if (phone.loseNextReply) {
      phone.loseNextReply = false;
      // The cloud APPLIED it, but the phone never heard back (dropped connection after the write).
      throw TimeoutException('reply lost');
    }
    return true;
  }

  @override
  Future<PullResult> pull(int since) async {
    if (!phone.online) throw const SyncOfflineException('no internet');
    final byCollection = <String, List<SyncDoc>>{};
    cloud.docs.forEach((collection, rows) {
      final overlap = stockPullCollections.contains(collection) ? stockPullOverlapMs : pullOverlapMs;
      for (final d in rows.values) {
        final t = asMillis(d['updatedAt']) ?? 0;
        if (t > since - overlap) byCollection.putIfAbsent(collection, () => []).add({...d});
      }
    });
    return assemblePullResult(byCollection, since, nowMs: _clock);
  }

  @override
  Future<void> applyServerChanges(Database db, PullResult changes) =>
      applyServerChangesToDb(db, changes, hashPassword: _fakeHash, nowMs: () => _clock);

  @override
  bool isPermissionDenied(Object e) => false;

  @override
  String permissionDeniedMessage() => 'denied';
}

Future<SyncResult> _syncPhone(FakeCloud cloud, Phone p) async {
  _clock += 60000;
  SyncRepository.openDb = () async => p.db;
  SyncRepository.backend = PhoneBackend(cloud, p);
  await SyncRepository.resetSyncCheckpoint(p.checkpoint);
  final r = await SyncRepository.syncNow();
  p.checkpoint = await SyncRepository.lastSyncTime();
  return r;
}

/// A bill on this phone: local balance/stock change + the queue entry the app writes for it.
Future<void> _billCustomer(Phone p, double amount) async {
  await p.db.rawUpdate('UPDATE customers SET balance = balance + ? WHERE serverId = ?', [amount, 'C1']);
  await SyncQueueDao(p.db).enqueue(SyncQueueEntry(
    entityType: 'customer',
    entityId: 'C1',
    operation: 'increment_balance',
    payloadJson: jsonEncode({'delta': amount, 'updatedAt': _clock, 'branchId': FakeCloud.branch}),
    createdAt: _clock++,
  ));
}

Future<void> _sellProduct(Phone p, double qty) async {
  await p.db.rawUpdate('UPDATE products SET stock = stock - ? WHERE barcode = ?', [qty, 'P1']);
  await SyncQueueDao(p.db).enqueue(SyncQueueEntry(
    entityType: 'product',
    entityId: 'P1',
    operation: 'increment_stock',
    payloadJson: jsonEncode({'delta': -qty, 'updatedAt': _clock, 'branchId': FakeCloud.branch}),
    createdAt: _clock++,
  ));
}

Future<double> _balance(Phone p) async =>
    ((await p.db.query('customers', where: 'serverId = ?', whereArgs: ['C1'])).single['balance'] as num).toDouble();

Future<double> _stock(Phone p) async =>
    ((await p.db.query('products', where: 'barcode = ?', whereArgs: ['P1'])).single['stock'] as num).toDouble();


void main() {
  setUp(() {
    ClockCheck.serverNow = () async => null; // network nahi (ghadi check band)
    ClockCheck.resetForTest();
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late FakeCloud cloud;
  late Phone a;
  late Phone b;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _clock = 2000000000000;
    SyncRepository.isCloudReady = () async => true;
    SyncRepository.afterApply = null;
    SyncRepository.nowMs = () => _clock;
    SyncQueueHelper.nowMs = () => _clock;
    cloud = FakeCloud()
      ..seed('customers', 'C1', {'serverId': 'C1', 'name': 'Ali', 'phone': '', 'balance': 1000.0})
      ..seed('products', 'P1', {'serverId': 'P1', 'barcode': 'P1', 'name': 'Rice', 'stock': 10.0});
    a = Phone('AAAA', await _memDb());
    b = Phone('BBBB', await _memDb());
    // Both phones start in sync with the cloud.
    await _syncPhone(cloud, a);
    await _syncPhone(cloud, b);
    expect(await _balance(a), 1000);
    expect(await _balance(b), 1000);
    expect(await _stock(a), 10);
    expect(await _stock(b), 10);
  });

  tearDown(() async {
    SyncRepository.backend = null;
    await a.db.close();
    await b.db.close();
  });


  Future<Map<String, List<Map<String, Object?>>>> backup(Phone p) async => {
        for (final t in ['customers', 'products', 'sync_queue', 'expenses', 'sales'])
          t: [for (final r in await p.db.query(t)) {...r}]
      };

  /// BackupHelper jaisa: DB badla, checkpoint 0, "restore hua" nishan. Nishan prefs mein hai, is liye pehli sync isi phone ki.
  Future<Phone> restore(Map<String, List<Map<String, Object?>>> m, String tag) async {
    final p = Phone(tag, await _memDb());
    addTearDown(p.db.close);
    for (final e in m.entries) {
      for (final r in e.value) {
        await p.db.insert(e.key, r);
      }
    }
    await SyncRestore.mark(_clock);
    final r = await _syncPhone(cloud, p);
    expect(r.pulledOk, isTrue);
    expect(await SyncRestore.restoredAt(), isNull);
    return p;
  }

  Future<void> expectStock(double want, List<Phone> phones) async {
    for (var i = 0; i < 2; i++) {
      for (final p in phones) {
        await _syncPhone(cloud, p);
      }
    }
    expect(cloud.number('products', 'P1', 'stock'), want, reason: 'cloud');
    for (final p in phones) {
      expect(await _stock(p), want, reason: 'phone ${p.tag}');
    }
  }

  /// Ek bill: sale record + stock, jaisa app likhti hai.
  Future<void> sellWithBill(Phone p, String inv, double qty) async {
    await SyncQueueDao(p.db).enqueue(SyncQueueEntry(
      entityType: 'sale',
      entityId: 'sale:$inv',
      operation: 'upsert',
      payloadJson: jsonEncode({'invoice': inv, 'total': 10, 'paid': 10, 'subtotal': 10, 'discount': 0, 'createdAt': _clock, 'updatedAt': _clock}),
      createdAt: _clock,
    ));
    await _sellProduct(p, qty);
  }

  test('purana backup, sab bheja hua: cloud ka naya data wapas aata hai', () async {
    final bk = await backup(a);
    await _sellProduct(a, 2);
    await _sellProduct(b, 3);
    await _syncPhone(cloud, a);
    await _syncPhone(cloud, b);
    await expectStock(5, [await restore(bk, 'AAAA'), b]);
  });

  test('NAYE phone par: backup ki bheji ja chuki bikri aur udhaar dobara nahi lagte', () async {
    await _sellProduct(a, 2);
    await _billCustomer(a, 500);
    final bk = await backup(a);
    await _syncPhone(cloud, a);
    final c = await restore(bk, 'CCCC');
    await expectStock(8, [c, b]);
    expect(cloud.number('customers', 'C1', 'balance'), 1500);
    expect(await _balance(c), 1500);
  });

  test('40 din purana backup (nishan saaf ho chuka): dobara nahi lagta', () async {
    await sellWithBill(a, 'INV1', 2);
    final bk = await backup(a);
    await _syncPhone(cloud, a);
    _clock += 40 * 24 * 3600 * 1000;
    await _sellProduct(b, 1); // is se cloud ke purane nishan saaf hote hain
    await _syncPhone(cloud, b);
    for (final tag in ['AAAA', 'CCCC']) {
      await expectStock(7, [await restore(bk, tag), b]);
    }
  });

  test('phone kho gaya, backup mein asli bina bheji bikri: naye phone se EK dafa jati hai (40 din baad bhi)', () async {
    await sellWithBill(a, 'INV2', 2);
    final bk = await backup(a);
    _clock += 40 * 24 * 3600 * 1000;
    await _sellProduct(b, 1);
    await _syncPhone(cloud, b);
    final c = await restore(bk, 'CCCC');
    await expectStock(7, [c, b]);
    expect(cloud.doc('sales', 'sale:INV2'), isNotNull);
    // Purana phone mil gaya aur wahi entry bhej de: phir bhi ek hi dafa.
    await expectStock(7, [a, b, c]);
  });

  test('purani "poora stock likho" aur "delete" entry naye cloud data ko nahi mitati', () async {
    for (final op in ['set_stock', 'delete']) {
      await SyncQueueDao(a.db).enqueue(SyncQueueEntry(
        entityType: op == 'delete' ? 'sale' : 'product',
        entityId: op == 'delete' ? 'sale:S9' : 'P1',
        operation: op,
        payloadJson: jsonEncode(op == 'delete' ? {} : {'stock': 99}),
        createdAt: _clock++,
      ));
    }
    final bk = await backup(a);
    _clock += 1000;
    cloud.seed('sales', 'sale:S9', {'invoice': 'S9', 'total': 5.0});
    await _sellProduct(b, 1);
    await _syncPhone(cloud, b);
    final m = {...bk};
    final c = await restore(m, 'AAAA');
    await expectStock(9, [c, b]);
    expect(cloud.doc('sales', 'sale:S9')!['_deleted'], isFalse);
  });

  test('sirf backup mein mojood record cloud aur doosre phone par bhi jata hai', () async {
    cloud.seed('expenses', 'E1', {'serverId': 'E1', 'category': 'X', 'description': 'd', 'amount': 5.0, 'createdAt': 1});
    await _syncPhone(cloud, a);
    await _syncPhone(cloud, b);
    await a.db.insert('expenses', {'category': 'Y', 'description': 'd', 'amount': 7, 'createdAt': 2, 'serverId': 'E2'});
    final c = await restore(await backup(a), 'AAAA');
    await _syncPhone(cloud, c);
    await _syncPhone(cloud, b);
    expect((await b.db.query('expenses')).length, 2);
    expect((await c.db.query('expenses')).length, 2);
  });

  test('kisi aur dukaan ka backup: us ke record is cloud par nahi charhte', () async {
    final m = await backup(a);
    m['products'] = [for (var i = 0; i < 5; i++) {'barcode': 'X$i', 'name': 'Doosra $i', 'stock': 3}];
    m['customers'] = [];
    await restore(m, 'DDDD');
    expect(cloud.docs['products']!.keys, ['P1']);
  });

  test('restore ke baad internet na ho: kuch nahi bhejta, nishan baqi rehta hai', () async {
    await _sellProduct(a, 2);
    final bk = await backup(a);
    await _syncPhone(cloud, a);
    final c = Phone('CCCC', await _memDb())..online = false;
    addTearDown(c.db.close);
    for (final e in bk.entries) {
      for (final r in e.value) {
        await c.db.insert(e.key, r);
      }
    }
    await SyncRestore.mark(_clock);
    expect((await _syncPhone(cloud, c)).pulledOk, isFalse);
    expect(await SyncRestore.restoredAt(), isNotNull);
    c.online = true;
    await _syncPhone(cloud, c);
    await expectStock(8, [c, b]);
  });

  test('restore ke dauran sync shuru nahi hoti', () async {
    await SyncRepository.holdForRestore();
    addTearDown(SyncRepository.releaseAfterRestore);
    await _sellProduct(a, 2);
    expect((await _syncPhone(cloud, a)).pulledOk, isFalse);
    expect(cloud.number('products', 'P1', 'stock'), 10);
  });
}
