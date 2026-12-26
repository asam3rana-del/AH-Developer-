import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/backup/backup_helper.dart';
import 'package:ah_developer_kiryana_store/backup/backup_password_store.dart';
import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/party_repository.dart';
import 'package:ah_developer_kiryana_store/db/payment_repository.dart';
import 'package:ah_developer_kiryana_store/db/product_repository.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/db/sync_conflict_check.dart';
import 'package:ah_developer_kiryana_store/db/customer_order_repository.dart';
import 'package:ah_developer_kiryana_store/models/misc_entities.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/sync/branch_config_store.dart';
import 'package:ah_developer_kiryana_store/sync/clock_check.dart';
import 'package:ah_developer_kiryana_store/sync/device_tag.dart';
import 'package:ah_developer_kiryana_store/sync/sync_queue_helper.dart';
import 'package:ah_developer_kiryana_store/sync/sync_repository.dart';

import 'memory_cloud.dart';

/// Dec 26 (production assessment, khatra 1): DO devices ek hi dukaan — asli repositories, asli sync
/// (push -> pull -> apply), sirf cloud memory mein. Har manzar ke baad dono devices ka hisaab BARABAR hona
/// chahiye: customer balance, stock, payments (koi dohri nahi), sales, galla.
class Device {
  Device(this.name, this.dir);
  final String name;
  final String dir;
  Map<String, Object> prefs = {};
}

late MemoryCloud cloud;
late Device a, b;
Device? _active;

Future<void> use(Device d) async {
  if (identical(_active, d)) return;
  final cur = _active;
  if (cur != null) {
    final p = await SharedPreferences.getInstance();
    cur.prefs = {for (final k in p.getKeys()) k: p.get(k)!};
  }
  await AppDatabase.instance.close();
  await databaseFactory.setDatabasesPath(d.dir);
  SharedPreferences.setMockInitialValues(d.prefs.isEmpty ? {DeviceTag.prefsKey: d.name, BranchConfigStore.keyBranchId: 'test-branch'} : d.prefs);
  await DeviceTag.init();
  await BranchConfigStore.init();
  _active = d;
}

Future<void> sync(Device d) async {
  await use(d);
  final r = await SyncRepository.syncNow();
  expect(r.error, isNull, reason: '${d.name} sync: ${r.error}');
}

/// Dono devices ko do dafa sync (A, B, A, B) — sab kuch dono taraf pohanch jaye.
Future<void> syncAll() async {
  for (var i = 0; i < 2; i++) {
    await sync(a);
    await sync(b);
  }
}

Future<Map<String, Object?>> snapshot(Device d) async {
  await use(d);
  final db = await AppDatabase.instance.database;
  Future<List<String>> rows(String sql) async => [for (final r in await db.rawQuery(sql)) r.values.join('|')];
  return {
    'customers': await rows('SELECT name, ROUND(balance, 2), ROUND(openingBalance, 2) FROM customers ORDER BY name'),
    'stock': await rows('SELECT barcode, ROUND(stock, 3) FROM products ORDER BY barcode'),
    'payments': await rows('SELECT reference, ROUND(amount, 2) FROM payments ORDER BY reference'),
    'sales': await rows("SELECT invoice, ROUND(total, 2), ROUND(paid, 2), status FROM sales ORDER BY invoice"),
    'cash': await rows("SELECT type, ROUND(SUM(amount), 2) FROM cash_transactions GROUP BY type ORDER BY type"),
  };
}

Future<void> expectSame(String why) async {
  final sa = await snapshot(a);
  final sb = await snapshot(b);
  for (final k in sa.keys) {
    expect(sb[k], sa[k], reason: '$why — "$k" dono devices par alag');
  }
}

Future<int> customerId(String name) async {
  final db = await AppDatabase.instance.database;
  return (await db.query('customers', where: 'name = ?', whereArgs: [name])).single['id'] as int;
}

Future<double> balanceOf(String name) async {
  final db = await AppDatabase.instance.database;
  return ((await db.query('customers', where: 'name = ?', whereArgs: [name])).single['balance'] as num).toDouble();
}

Future<double> stockOf(String code) async {
  final db = await AppDatabase.instance.database;
  return ((await db.query('products', where: 'barcode = ?', whereArgs: [code])).single['stock'] as num).toDouble();
}

Future<String> sell(String customer, String code, double qty, {double? paid}) async {
  const price = 100.0, cost = 80.0;
  final total = qty * price;
  return SaleRepository.instance.saveSale(
    lines: [SaleLine(itemName: 'Item $code', barcode: code, qty: qty, unit: 'pcs', unitPrice: price, cost: qty * cost, amount: total)],
    customerName: customer,
    discountInput: 0,
    paidInput: paid ?? total,
    saleType: 'retail',
    saleDateMillis: DateTime.now().millisecondsSinceEpoch,
    overrideCreditLimit: true,
  );
}

Future<void> receive(String customer, double amount) async {
  await PaymentRepository.instance.save(
    isCustomer: true,
    partyId: await customerId(customer),
    partyName: customer,
    amount: amount,
    method: 'cash',
    note: '',
    dateMillis: DateTime.now().millisecondsSinceEpoch,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  const secureChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final secure = <String, String>{};

  setUp(() async {
    final files = await Directory.systemTemp.createTemp('two_dev_files_');
    secure.clear();
    messenger.setMockMethodCallHandler(pathChannel, (call) async => files.path);
    messenger.setMockMethodCallHandler(secureChannel, (call) async {
      final args = (call.arguments as Map?)?.cast<String, Object?>() ?? const {};
      final key = args['key'] as String?;
      switch (call.method) {
        case 'read':
          return secure[key];
        case 'write':
          secure[key!] = args['value'] as String;
          return null;
        case 'delete':
          secure.remove(key);
          return null;
        case 'containsKey':
          return secure.containsKey(key);
        case 'readAll':
          return Map<String, String>.from(secure);
      }
      return null;
    });
    ClockCheck.serverNow = () async => null;
    ClockCheck.resetForTest();
    cloud = MemoryCloud();
    final root = await Directory.systemTemp.createTemp('two_dev_');
    a = Device('AAAA', '${root.path}/a');
    b = Device('BBBB', '${root.path}/b');
    await Directory(a.dir).create();
    await Directory(b.dir).create();
    _active = null;
    SyncRepository.backend = cloud;
    SyncRepository.isCloudReady = () async => true;
    SyncRepository.afterApply = null;
    SyncRepository.openDb = () => AppDatabase.instance.database;
    Session.username = 'malik';
    Session.role = 'admin';
    // Device A par dukaan ka maal + customer; dono devices sync.
    await use(a);
    await ProductRepository.instance.upsert(
        Product(barcode: 'cheeni', name: 'Item cheeni', category: 'General', unit: 'pcs', cost: 80, salePrice: 100, stock: 100, openingStock: 100),
        isNew: true);
    expect(await PartyRepository.instance.addCustomer(name: 'Bilal', phone: '', creditLimit: 0, openingBalance: 500), SavePartyResult.success);
    await syncAll();
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(pathChannel, null);
    messenger.setMockMethodCallHandler(secureChannel, null);
    await AppDatabase.instance.close();
    Session.role = 'cashier';
  });

  test('shuru: maal aur customer dono devices par', () async {
    await use(b);
    expect(await stockOf('cheeni'), 100);
    expect(await balanceOf('Bilal'), 0);
    await expectSame('shuru');
  });

  test('A par udhaar sale, B par payment => dono par wahi balance, payment ek hi', () async {
    await use(a);
    await sell('Bilal', 'cheeni', 3, paid: 0); // 300 udhaar
    await syncAll();
    await use(b);
    expect(await balanceOf('Bilal'), 300);
    await receive('Bilal', 200);
    await syncAll();
    for (final d in [a, b]) {
      await use(d);
      expect(await balanceOf('Bilal'), 100, reason: d.name);
      expect(await stockOf('cheeni'), 97, reason: d.name);
    }
    await expectSame('sale + payment');
  });

  test('dono offline sale karein => wapas online hone par stock dono ka kat jaye', () async {
    cloud.online = false;
    await use(a);
    await sell('', 'cheeni', 2);
    await use(b);
    await sell('', 'cheeni', 5);
    cloud.online = true;
    await syncAll();
    for (final d in [a, b]) {
      await use(d);
      expect(await stockOf('cheeni'), 93, reason: d.name);
    }
    await expectSame('offline sales');
  });

  test('payment A par delete => B se bhi hat jaye, balance wapas', () async {
    await use(a);
    await receive('Bilal', 150);
    await syncAll();
    await use(a);
    final db = await AppDatabase.instance.database;
    final p = Payment.fromMap((await db.query('payments')).single);
    await PaymentRepository.instance.delete(payment: p, isCustomer: true);
    await syncAll();
    for (final d in [a, b]) {
      await use(d);
      final db = await AppDatabase.instance.database;
      expect(await db.query('payments'), isEmpty, reason: d.name);
      expect(await balanceOf('Bilal'), 0, reason: d.name);
    }
    await expectSame('payment delete');
  });

  test('dono devices ek hi waqt payment lein (offline) => dono gini jayein, dohri nahi', () async {
    cloud.online = false;
    await use(a);
    await receive('Bilal', 100);
    await use(b);
    await receive('Bilal', 40);
    cloud.online = true;
    await syncAll();
    for (final d in [a, b]) {
      await use(d);
      final db = await AppDatabase.instance.database;
      expect(await db.query('payments'), hasLength(2), reason: d.name);
      expect(await balanceOf('Bilal'), -140, reason: d.name);
    }
    await expectSame('offline payments');
  });

  test('purana (bina serverId) payment dono devices par — sync ke baad dohri nahi (Bilal walana)', () async {
    // Dono devices par wahi purani payment (restore / Kotlin data): serverId khali, sync queue mein nahi.
    final t = DateTime.now().millisecondsSinceEpoch - 86400000;
    for (final d in [a, b]) {
      await use(d);
      final db = await AppDatabase.instance.database;
      await db.insert('payments', {
        'reference': 'manual-customer-1-OLD-$t', 'partyType': 'customer', 'partyId': await customerId('Bilal'),
        'amount': 500.0, 'method': 'cash', 'note': '', 'billReference': '', 'createdAt': t, 'updatedAt': t, 'dirty': 0,
      });
    }
    // A apna sab data dobara cloud par bhejta hai (Cloud Sync Setup ka "sab bhejo").
    await use(a);
    await SyncQueueHelper.resyncAllLocalData(await AppDatabase.instance.database);
    await syncAll();
    for (final d in [a, b]) {
      await use(d);
      final db = await AppDatabase.instance.database;
      expect(await db.query('payments'), hasLength(1), reason: '${d.name}: payment dohri ho gayi');
    }
  });

  test('A par purana backup restore (sync ke saath) => dono devices phir barabar, koi payment gum / dohri nahi', () async {
    await use(a);
    await receive('Bilal', 100);
    await syncAll();
    await use(a);
    final backup = await BackupHelper.backupNow();
    expect(backup, isNotNull, reason: '${BackupHelper.lastError}');
    await receive('Bilal', 50); // backup ke BAAD
    await syncAll();
    await use(a);
    final ok = await BackupHelper.restore(backup!, pass: await BackupPasswordStore.peek());
    expect(ok, isTrue, reason: '${BackupHelper.lastError}');
    await syncAll();
    for (final d in [a, b]) {
      await use(d);
      final db = await AppDatabase.instance.database;
      expect(await db.query('payments'), hasLength(2), reason: d.name);
      expect(await balanceOf('Bilal'), -150, reason: d.name);
    }
    await expectSame('restore ke baad');
  });

  test('A payment mitaye, B (offline) wahi bill wali payment badle => bill ka paid = payments ka jor (dono par)', () async {
    await use(a);
    final inv = await sell('Bilal', 'cheeni', 3, paid: 0); // 300 udhaar
    await PaymentRepository.instance.save(
      isCustomer: true, partyId: await customerId('Bilal'), partyName: 'Bilal', amount: 100, method: 'cash', note: '',
      dateMillis: DateTime.now().millisecondsSinceEpoch, billRef: inv);
    await syncAll();
    cloud.online = false;
    await use(a);
    var db = await AppDatabase.instance.database;
    await PaymentRepository.instance.delete(payment: Payment.fromMap((await db.query('payments')).single), isCustomer: true);
    await use(b);
    db = await AppDatabase.instance.database;
    final p = Payment.fromMap((await db.query('payments')).single);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await PaymentRepository.instance.update(
      original: p, isCustomer: true, partyName: 'Bilal', newAmount: 150, newMethod: 'cash', newNote: '',
      newDateMillis: p.createdAt, newBillRef: inv);
    cloud.online = true;
    await syncAll();
    // Dec 26: farq pakra jata hai (A par) — Admin "Theek karo" => dono devices barabar.
    await use(a);
    final gaps = await SyncConflictCheck.instance.billPaidGaps();
    expect(gaps.map((g) => (g.invoice, g.paid, g.expected)), [(inv, 150.0, 0.0)]);
    await SyncConflictCheck.instance.fixBillPaid(gaps.single);
    await syncAll();
    for (final d in [a, b]) {
      await use(d);
      expect(await SyncConflictCheck.instance.billPaidGaps(), isEmpty, reason: d.name);
      expect(await balanceOf('Bilal'), 300, reason: '${d.name}: payment nahi => poora udhaar');
    }
    for (final d in [a, b]) {
      await use(d);
      final db = await AppDatabase.instance.database;
      final paid = ((await db.query('sales', where: 'invoice = ?', whereArgs: [inv])).single['paid'] as num).toDouble();
      final sum = ((await db.rawQuery('SELECT COALESCE(SUM(amount),0) s FROM payments WHERE billReference = ?', [inv])).single['s'] as num).toDouble();
      expect(paid, sum, reason: '${d.name}: bill paid $paid, payments $sum');
    }
    await expectSame('payment delete vs edit');
  });

  test('ek order, do devices offline bill banayein => dono par "order ke 2 bill" pakra jata hai; ek return => khatam', () async {
    const orderId = 'AAAA-1';
    cloud.online = false;
    await use(a);
    final inv1 = await sell('Bilal', 'cheeni', 2, paid: 0);
    await CustomerOrderRepository.instance.markDelivered(orderId, inv1);
    await use(b);
    final inv2 = await sell('Bilal', 'cheeni', 2, paid: 0);
    await CustomerOrderRepository.instance.markDelivered(orderId, inv2);
    await use(a);
    expect(await SyncConflictCheck.instance.orderDoubleBills(), isEmpty, reason: 'sync se pehle sirf apna bill');
    cloud.online = true;
    await syncAll();
    for (final d in [a, b]) {
      await use(d);
      final doubles = await SyncConflictCheck.instance.orderDoubleBills();
      expect(doubles, hasLength(1), reason: d.name);
      expect(doubles.single.bills.map((x) => x.$1).toSet(), {inv1, inv2}, reason: d.name);
      expect(doubles.single.customer, 'Bilal');
    }
    await use(a);
    final db = await AppDatabase.instance.database;
    await db.update('sales', {'status': 'returned'}, where: 'invoice = ?', whereArgs: [inv2]);
    expect(await SyncConflictCheck.instance.orderDoubleBills(), isEmpty);
  });
}
