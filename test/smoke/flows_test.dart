@Tags(['smoke'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/screens/about_screen.dart';
import 'package:ah_developer_kiryana_store/screens/ai_assistant_screen.dart';
import 'package:ah_developer_kiryana_store/screens/party_transaction_screen.dart';
import 'package:ah_developer_kiryana_store/screens/sale_screen.dart';
import 'package:ah_developer_kiryana_store/screens/stock_taking_screen.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/theme/app_theme.dart';
import 'package:ah_developer_kiryana_store/theme/theme_manager.dart';
import 'package:ah_developer_kiryana_store/utils/command_parse.dart';

/// FLOWS (Dec 24): screen KHOL KAR KAAM karna aur nateeja dekhna — sirf "khulti hai" nahi. Har test is hafte
/// dukaan par pakri gayi ek ghalti ki hifazat hai (opening balance chhupa, stock taking smallest unit, AI bill,
/// AI => Sale, aazmaishi update switch).
const _pan = Product(
  barcode: 'PAN',
  name: 'Pan',
  category: 'General',
  unit: 'Kg',
  secondaryUnit: 'Quarter',
  secondaryUnitQty: 4,
  tertiaryUnit: 'Gram',
  tertiaryUnitQty: 250,
  cost: 3500,
  salePrice: 3785,
  stock: 1500, // 1 Kg 2 Quarter
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Session.username = 'flow-admin';
    Session.role = 'admin';
  });

  tearDown(() async {
    Session.username = null;
    Session.role = 'cashier';
  });

  Future<void> openDb(WidgetTester tester) => tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('ah_flow_');
        await AppDatabase.instance.close();
        await databaseFactory.setDatabasesPath(tempDir.path);
        final db = await AppDatabase.instance.database;
        await db.insert('customers', {
          'id': 1,
          'name': 'Ali',
          'phone': '',
          'creditLimit': 0.0,
          'openingBalance': 500.0,
          'balance': 500.0,
          'stuckBalance': 0.0,
          'updatedAt': 0,
          'dirty': 1,
        });
        await db.insert(
            'products',
            const Product(barcode: 'P1', name: 'Sugar', category: 'General', unit: 'pcs', cost: 100, salePrice: 120, stock: 10)
                .toMap());
        await db.insert('products', _pan.toMap());
      });

  Future<void> closeDb(WidgetTester tester) => tester.runAsync(() async {
        await AppDatabase.instance.close();
        try {
          await tempDir.delete(recursive: true);
        } catch (e) {
          // temp folder — koi baat nahi
        }
      });

  /// DB ke async kaam ko asal waqt do.
  Future<void> settle(WidgetTester tester, {int rounds = 10}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester tester, Widget screen, {double widthDp = 1280}) async {
    tester.view.devicePixelRatio = 2.0;
    tester.view.physicalSize = Size(widthDp * 2.0, 1000 * 2.0);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await openDb(tester);
    final previous = FlutterError.onError;
    FlutterError.onError = (e) {
      if (!e.exceptionAsString().contains('overflowed')) previous?.call(e);
    };
    addTearDown(() => FlutterError.onError = previous);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(ThemeManager.palette, false),
      home: screen,
    ));
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    await closeDb(tester);
  }

  testWidgets('Party Details: opening balance, Hisaab aur Ledger nazar aate hain', (t) async {
    await open(t, const PartyTransactionScreen(partyId: 1, partyName: 'Ali', isCustomer: true));
    expect(find.text('Opening Balance'), findsWidgets);
    expect(find.textContaining('Opening 500'), findsOneWidget); // Hisaab: Opening 500 + Sales 0 − Paid 0 = Rs 500
    expect(find.textContaining('= Rs 500'), findsOneWidget);
    await t.tap(find.text('Ledger'));
    await settle(t);
    expect(find.text('Old balance'), findsOneWidget); // ledger ki pehli line
    expect(find.text('Balance now'), findsOneWidget);
    await close(t);
  });

  testWidgets('Stock Taking: har unit ka khana — 1 Kg + 3 Quarter = 1750 Gram', (t) async {
    await open(t, const StockTakingScreen());
    Future<void> type(String unit, String digits) async {
      final field = find.descendant(
          of: find.ancestor(of: find.text(unit), matching: find.byType(Column)).first, matching: find.byType(TextField));
      await t.ensureVisible(field);
      await t.tap(field);
      await settle(t, rounds: 3);
      final sheet = find.byType(BottomSheet);
      for (final d in digits.split('')) {
        await t.tap(find.descendant(of: sheet, matching: find.text(d)));
        await t.pump();
      }
      await t.tap(find.descendant(of: sheet, matching: find.textContaining('Done')));
      await settle(t, rounds: 3);
    }

    expect(find.text('Kg'), findsWidgets);
    expect(find.text('Quarter'), findsOneWidget);
    expect(find.text('Gram'), findsOneWidget);
    await type('Kg', '1');
    await type('Quarter', '3');
    expect(find.textContaining('1750 Gram'), findsOneWidget); // pehle "1" = 1 Gram ban jata tha
    expect(find.textContaining('+250 Gram'), findsOneWidget);
    await close(t);
  });

  testWidgets('Hanna AI qadam ba qadam: Walk-in => "2 kilo pan" bill mein 2 Kg', (t) async {
    await open(t, const AiAssistantScreen());
    await t.tap(find.text('Walk-in'));
    await settle(t, rounds: 3);
    await t.enterText(find.byType(TextField).last, '2 kilo pan');
    await t.testTextInput.receiveAction(TextInputAction.send);
    await settle(t);
    expect(find.text('2 Kg'), findsOneWidget);
    expect(find.textContaining('Open in Sale (1)'), findsOneWidget);
    await close(t);
  });

  testWidgets('AI ka bill Sale screen mein: customer + 2 Kg line', (t) async {
    await open(
        t,
        SaleScreen(
          initialCustomer: 'Ali',
          aiItems: [CmdItem(_pan, 2, 'Kg', null, 'pan')],
        ));
    await settle(t);
    expect(find.textContaining('2 Kg'), findsWidgets);
    expect(find.text('Pan'), findsWidgets);
    await close(t);
  });

  testWidgets('About: aazmaishi dukaan ka switch yaad rehta hai', (t) async {
    await open(t, const AboutScreen(), widthDp: 415);
    final sw = find.byType(SwitchListTile);
    await t.ensureVisible(sw);
    await settle(t, rounds: 3);
    await t.tap(sw);
    await settle(t, rounds: 3);
    final on = await t.runAsync(() async => (await SharedPreferences.getInstance()).getBool('update_test_shop'));
    expect(on, isTrue);
    await close(t);
  });
}
