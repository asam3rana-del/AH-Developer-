import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/party_repository.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// Dec 25 (Bilal walana): ek hi payment (wahi reference) do devices ki wajah se do baar — Parties > Cleanup
/// Payments ek rakhe, cash ki dohri entry bhi hataye, aur balance theek kare.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('dup_pay_')).path);
    Session.username = 'malik';
    Session.role = 'admin';
  });

  test('dohri payment + dohri cash => ek ek reh jati, balance theek (dikhe 0)', () async {
    final db = await AppDatabase.instance.database;
    final t = DateTime(2026, 11, 28, 12).millisecondsSinceEpoch;
    final id = await db.insert('customers', {'name': 'Bilal walana', 'openingBalance': 8220.0, 'balance': -16440.0, 'updatedAt': t});
    for (final sid in ['payment:A-5', 'payment:B-5']) {
      await db.insert('payments', {
        'reference': 'manual-customer-$id-A-$t', 'partyType': 'customer', 'partyId': id, 'amount': 8220.0,
        'method': 'cash', 'createdAt': t, 'updatedAt': t, 'serverId': sid, 'dirty': 0,
      });
    }
    for (final sid in ['cash_transaction:A-2', 'cash_transaction:B-2']) {
      await db.insert('cash_transactions', {
        'type': 'in', 'method': 'cash', 'amount': 8220.0, 'reason': 'Payment', 'reference': 'manual-customer-$id-A-$t',
        'createdAt': t, 'updatedAt': t, 'serverId': sid, 'dirty': 0,
      });
    }
    final groups = await PartyRepository.instance.findDuplicatePayments();
    expect(groups, hasLength(1));
    final r = await PartyRepository.instance.cleanupDuplicatePayments(groups);
    expect(r.paymentsRemoved, 1);
    expect(await db.query('payments'), hasLength(1));
    expect(await db.query('cash_transactions'), hasLength(1));
    final c = (await db.query('customers', where: 'id = ?', whereArgs: [id])).single;
    // Stored balance mein opening shamil nahi (opening + balance = dikhne wala): -16440 => -8220 => dikhe 0.
    expect((c['balance'] as num).toDouble(), closeTo(-8220, 0.01));
    final deletes = await db.query('sync_queue', where: "operation = 'delete'");
    expect(deletes.map((e) => e['entityType']).toSet(), {'payment', 'cash_transaction'});
  });
}
