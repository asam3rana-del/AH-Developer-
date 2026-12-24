@Tags(['bench'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/backup/backup_export.dart';
import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// BENCH (Dec 24): bari dukaan ka Full Backup (CSV + PDF) kitna waqt leta hai. CI: Actions > "Bench" workflow
/// (flutter test --tags bench). Har size par collect / CSV / PDF ka waqt aur PDF ka size print hota hai.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  for (final bills in [1000, 5000]) {
    testWidgets('Full backup: $bills sale bills', (t) async {
      await t.runAsync(() async {
        SharedPreferences.setMockInitialValues({});
        Session.username = 'bench';
        Session.role = 'admin';
        final dir = await Directory.systemTemp.createTemp('ah_bench_');
        await AppDatabase.instance.close();
        await databaseFactory.setDatabasesPath(dir.path);
        final db = await AppDatabase.instance.database;
        final now = DateTime(2026, 12, 1).millisecondsSinceEpoch;
        final b = db.batch();
        for (var i = 1; i <= 200; i++) {
          b.insert('customers', {
            'id': i, 'name': i.isEven ? 'کسٹمر نمبر $i' : 'Customer $i', 'phone': '0300$i', 'creditLimit': 0.0,
            'openingBalance': 100.0 * i, 'balance': 100.0 * i, 'stuckBalance': 0.0, 'updatedAt': 0, 'dirty': 1,
          });
        }
        for (var i = 1; i <= 40; i++) {
          b.insert('suppliers', {'id': i, 'name': 'Supplier $i', 'openingBalance': 0.0, 'balance': 0.0});
        }
        for (var i = 1; i <= 600; i++) {
          b.insert('products', {
            'barcode': 'B$i', 'name': i.isEven ? 'آئٹم نمبر $i' : 'Item $i', 'category': 'General', 'unit': 'pcs',
            'cost': 50.0, 'salePrice': 60.0, 'stock': 10.0,
          });
        }
        for (var i = 0; i < bills; i++) {
          b.insert('sales', {
            'invoice': 'S$i', 'customerId': i % 3 == 0 ? null : (i % 200) + 1, 'subtotal': 1000.0, 'discount': 0.0,
            'tax': 0.0, 'total': 1000.0, 'paid': i.isEven ? 1000.0 : 0.0, 'paymentMethod': 'Cash',
            'createdAt': now + i * 60000,
          });
        }
        for (var i = 0; i < bills ~/ 4; i++) {
          b.insert('purchases', {
            'billNo': 'P$i', 'supplierId': (i % 40) + 1, 'total': 5000.0, 'paid': 5000.0, 'createdAt': now + i * 90000,
          });
        }
        for (var i = 0; i < bills ~/ 5; i++) {
          b.insert('expenses', {'category': 'Bijli', 'description': 'bill $i', 'amount': 100.0, 'createdAt': now + i});
        }
        await b.commit(noResult: true);

        final end = DateTime(2027, 12, 31).millisecondsSinceEpoch;
        final sw = Stopwatch()..start();
        final data = await BackupExport.collect(0, end);
        final tCollect = sw.elapsedMilliseconds;
        sw.reset();
        final csv = BackupExport.buildCsv(data);
        final tCsv = sw.elapsedMilliseconds;
        sw.reset();
        final pdf = await BackupExport.buildPdf(data, 0, end);
        final tPdf = sw.elapsedMilliseconds;
        // ignore: avoid_print
        print('[BENCH] bills=$bills collect=${tCollect}ms csv=${tCsv}ms (${csv.length ~/ 1024}KB) '
            'pdf=${tPdf}ms (${pdf.length ~/ 1024}KB)');
        expect(pdf.length, greaterThan(1000));
        await AppDatabase.instance.close();
        await dir.delete(recursive: true);
      });
    }, timeout: const Timeout(Duration(minutes: 20)));
  }
}
