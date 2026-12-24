import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/dashboard_board_repository.dart';
import 'package:ah_developer_kiryana_store/db/expense_repository.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/db/stock_ledger.dart';
import 'package:ah_developer_kiryana_store/db/user_repository.dart';
import 'package:ah_developer_kiryana_store/desktop/desktop_prefs.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/screens/dashboard_screen.dart';
import 'package:ah_developer_kiryana_store/services/dashboard_prefs.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/theme/app_theme.dart';
import 'package:ah_developer_kiryana_store/theme/theme_manager.dart';
import 'package:ah_developer_kiryana_store/utils/loc.dart';
import 'package:ah_developer_kiryana_store/widgets/dash_board.dart';

/// Naya dashboard (Dec 24): muddat / chart ke nuqte, figures (wapas bill bahar, kharcha, munafa), top maal,
/// live sales; aur screen phone / tablet / PC par khule (Naya / Pehle wala setting ke saath).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  final board = DashboardBoardRepository.instance;

  Future<void> open(String role) async {
    SharedPreferences.setMockInitialValues({});
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('dash_')).path);
    Session.username = 'malik';
    Session.role = 'admin';
    final db = await AppDatabase.instance.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final (code, name, cost, price) in const [('cheeni', 'Cheeni 1kg', 140.0, 160.0), ('ghee', 'Ghee 1kg', 500.0, 560.0)]) {
      final p = Product(barcode: code, name: name, category: 'General', unit: 'pcs', cost: cost, salePrice: price, stock: 500, openingStock: 500);
      await db.insert('products', p.toMap());
      await StockLedger.logOpeningStock(db, code, 500, unitCost: cost, now: now);
    }
    // Dukaan ka naam ho — warna admin ko pehli dafa Setup screen khulti (dashboard dhak jata).
    await UserRepository.instance.setSetting('shop_name', 'IBTISAAM Kiryana');
    Session.role = role;
  }

  Future<String> sell(String code, double qty, int daysAgo, {double? paid}) async {
    final (name, cost, price) = code == 'cheeni' ? ('Cheeni 1kg', 140.0, 160.0) : ('Ghee 1kg', 500.0, 560.0);
    final now = DateTime.now();
    final total = qty * price;
    final role = Session.role;
    Session.role = 'admin';
    try {
      return await SaleRepository.instance.saveSale(
        lines: [SaleLine(itemName: name, barcode: code, qty: qty, unit: 'pcs', unitPrice: price, cost: qty * cost, amount: total)],
        customerName: '',
        discountInput: 0,
        paidInput: paid ?? total,
        saleType: 'retail',
        saleDateMillis: (daysAgo == 0 ? now : DateTime(now.year, now.month, now.day - daysAgo, 12)).millisecondsSinceEpoch,
        overrideCreditLimit: true,
      );
    } finally {
      Session.role = role;
    }
  }

  tearDown(() {
    DesktopPrefs.debugIsDesktop = null;
    DashboardPrefs.boardStyle.value = null;
    Loc.language.value = 'en';
    Session.username = null;
    Session.role = 'cashier';
  });

  test('muddat aur chart ke nuqte: koi din na chhute, na dohra gina jaye', () {
    final now = DateTime(2026, 3, 31, 15);
    for (final (p, n) in const [(DashPeriod.days30, 30), (DashPeriod.months3, 13), (DashPeriod.year, 12)]) {
      final s = DashSpan.of(p, now);
      expect(s.buckets.length, n);
      expect(s.buckets.first, s.start, reason: '$p');
      final days = <String, double>{};
      for (var d = s.start; d.isBefore(s.end); d = DateTime(d.year, d.month, d.day + 1)) {
        days[d.toIso8601String().substring(0, 10)] = 1;
      }
      expect(bucketTotals(s.buckets, days).fold(0.0, (a, b) => a + b), days.length, reason: '$p');
    }
    expect(percentChange(150, 100), 50);
    expect(percentChange(50, 0), isNull);
    expect([dashShort(950), dashShort(1500), dashShort(250000)], ['950', '1.5k', '2.5L']);
    expect(dashRs(-1200), '-Rs 1,200');
  });

  test('admin: figures, wapas bill bahar, kharcha, munafa aur top maal (Rs se)', () async {
    await open('admin');
    await sell('cheeni', 5, 0); // 800
    await sell('ghee', 2, 3); // 1120
    await sell('cheeni', 1, 40); // pichhli muddat 160
    final back = await sell('ghee', 9, 1);
    await (await AppDatabase.instance.database).update('sales', {'status': 'returned'}, where: 'invoice=?', whereArgs: [back]);
    await ExpenseRepository.instance.save(category: 'Rent', amount: 300, method: 'cash');
    final d = await board.load(DashPeriod.days30);
    expect([d.now.sale, d.now.bills, d.now.expenses], [1920, 2, 300]);
    expect(d.now.profit, 1920 - (5 * 140 + 2 * 500) - 300);
    expect(d.before.sale, 160);
    expect(d.saleLine.last, 800);
    expect(d.top.map((x) => (x.name, x.sale)), [('Ghee 1kg', 1120.0), ('Cheeni 1kg', 800.0)]);
    expect(d.live.where((x) => x.returned).single.invoice, back);
  });

  test('cashier ko sirf aaj; manager ko munafa nahi', () async {
    await open('cashier');
    await sell('cheeni', 1, 0);
    await sell('cheeni', 1, 5);
    final d = await board.load(DashPeriod.year);
    expect([d.period, d.now.sale, d.now.profit, d.now.expenses], [DashPeriod.today, 160, null, null]);
    Session.role = 'manager';
    final m = await board.load(DashPeriod.days30);
    expect(m.now.sale, 320);
    expect(m.now.profit, isNull);
  });

  test('setting: khud = tablet / PC naya, phone pehle wala; chuna hua sab par', () {
    expect([DashboardPrefs.useBoard(400), DashboardPrefs.useBoard(800)], [false, true]);
    DashboardPrefs.boardStyle.value = 'old';
    expect(DashboardPrefs.useBoard(1200), isFalse);
    DashboardPrefs.boardStyle.value = 'new';
    expect(DashboardPrefs.useBoard(360), isTrue);
  });

  Future<void> wait(WidgetTester t, [int n = 14]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  for (final (name, w, h, desktop, role, style, board) in const [
    ('tablet khara', 800.0, 2600.0, false, 'admin', null, true),
    ('tablet leta', 1280.0, 2200.0, false, 'manager', null, true),
    ('pc', 1240.0, 2200.0, true, 'admin', null, true),
    ('phone naya', 380.0, 4200.0, false, 'admin', 'new', true),
    ('tablet pehle wala', 800.0, 2600.0, false, 'admin', 'old', false),
    ('cashier tablet', 800.0, 2600.0, false, 'cashier', null, true),
  ]) {
    testWidgets('dashboard: $name', (t) async {
      t.view.physicalSize = Size(w, h);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      DesktopPrefs.debugIsDesktop = desktop;
      DashboardPrefs.boardStyle.value = style;
      await t.runAsync(() async {
        await open(role);
        for (var i = 0; i < 30; i += 2) {
          await sell(i % 3 == 0 ? 'ghee' : 'cheeni', 1 + (i * 7 % 4), i);
        }
        await ExpenseRepository.instance.save(category: 'Rent', amount: 350, method: 'cash');
      });
      final errors = <FlutterErrorDetails>[];
      final previous = FlutterError.onError;
      FlutterError.onError = errors.add;
      try {
        await t.pumpWidget(MaterialApp(
            theme: AppTheme.build(ThemeManager.palette, false), debugShowCheckedModeBanner: false, home: const DashboardScreen()));
        await wait(t, 30);
        if (find.byType(AlertDialog).evaluate().isNotEmpty) {
          await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextButton)).first);
          await wait(t, 6);
        }
      } finally {
        FlutterError.onError = previous;
      }
      final real = errors.where((e) => !e.exceptionAsString().contains('overflowed')).toList();
      expect(real, isEmpty, reason: real.map((e) => e.toString()).join('\n\n'));
      final seesPeriods = role != 'cashier';
      expect(find.byType(DashChart), board && seesPeriods ? findsOneWidget : findsNothing);
      expect(find.byType(DashStatCard), board ? findsNWidgets(4) : findsNothing);
      if (board && seesPeriods) {
        await t.tap(find.text('Year').first);
        await wait(t, 8);
        await t.tapAt(t.getCenter(find.byType(DashChart)));
        await t.pump();
        expect(find.textContaining('  •  Sale Rs'), findsOneWidget);
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 10));
    });
  }
}
