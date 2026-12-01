@Tags(['smoke'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/screens/daily_report_screen.dart';
import 'package:ah_developer_kiryana_store/screens/expiry_claim_screen.dart';
import 'package:ah_developer_kiryana_store/screens/label_print_screen.dart';
import 'package:ah_developer_kiryana_store/screens/purchase_screen.dart';
import 'package:ah_developer_kiryana_store/screens/sale_screen.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// SMOKE: har ahem screen asal (khali + ek product) DB par KHULTI hai — koi exception / laal screen nahi.
/// Sale / Purchase ko part files mein todne (2026-12) ke baad ki hifazat: koi tabdeeli screen tode to yahan pakra jaye.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Session.username = 'smoke-admin';
    Session.role = 'admin';
  });

  tearDown(() async {
    Session.username = null;
    Session.role = 'cashier';
  });

  Future<void> openDb(WidgetTester tester) => tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('ah_smoke_');
        await AppDatabase.instance.close();
        await databaseFactory.setDatabasesPath(tempDir.path);
        final db = await AppDatabase.instance.database;
        await db.insert(
            'products',
            const Product(barcode: 'P1', name: 'Sugar', category: 'General', unit: 'pcs', cost: 100, salePrice: 120, stock: 10)
                .toMap());
      });

  Future<void> closeDb(WidgetTester tester) => tester.runAsync(() async {
        await AppDatabase.instance.close();
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      });

  /// Screen kholo, DB ke async kaam ko asal waqt do, phir dekho koi exception to nahi aaya.
  Future<void> openScreen(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await openDb(tester);
    await tester.pumpWidget(MaterialApp(home: screen));
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    expect(find.byType(Scaffold), findsWidgets);
    // Band karo (dispose: timers / streams) aur draft-save jaise der wale timers nikal jane do.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    await closeDb(tester);
  }

  testWidgets('Sale screen khulti hai', (t) => openScreen(t, const SaleScreen()));
  testWidgets('Purchase screen khulti hai', (t) => openScreen(t, const PurchaseScreen()));
  testWidgets('Expiry Claim screen khulti hai', (t) => openScreen(t, const ExpiryClaimScreen()));
  testWidgets('Stickers screen khulti hai', (t) => openScreen(t, const LabelPrintScreen()));
  testWidgets('Din / Hafta / Mahina report khulti hai', (t) => openScreen(t, const DailyReportScreen()));
}
