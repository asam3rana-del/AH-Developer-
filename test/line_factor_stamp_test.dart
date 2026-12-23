import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/line_factor_stamp.dart';
import 'package:ah_developer_kiryana_store/db/product_repository.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/utils/stock_touch_policy.dart';
import 'package:ah_developer_kiryana_store/models/sale.dart';

/// Dec 24 — units badalne ka andha kona (نسوار555): pehle Bag = 41 Pkt, phir pcs juri (Bag = 41 Pkt = 492 pcs).
const _twoTier = Product(
    barcode: 'n555', name: 'Naswar 555', unit: 'Bag', secondaryUnit: 'Pkt', secondaryUnitQty: 41,
    stock: 82, cost: 10700, salePrice: 12300); // 2 Bag = 82 Pkt
final _threeTier = _twoTier.copyWith(tertiaryUnit: 'pcs', tertiaryUnitQty: 12);

void main() {
  group('pure', () {
    test('ladderRatio: pcs juri => 12; na badli => 1', () {
      expect(ladderRatio(_twoTier, _threeTier), closeTo(12, 1e-9));
      expect(ladderRatio(_threeTier, _threeTier), 1.0);
      expect(ladderRatio(_threeTier, _twoTier), closeTo(1 / 12, 1e-9));
    });

    test('staleFactorFix: unit ladder mein aur factor alag => ladder wala', () {
      expect(staleFactorFix(_threeTier, 'Bag', 41), 492);
      expect(staleFactorFix(_threeTier, 'Pkt', 1), 12);
      expect(staleFactorFix(_threeTier, 'Bag', 492), isNull); // theek hai
      expect(staleFactorFix(_threeTier, 'Peti', 41), isNull); // unit ab nahi
      expect(staleFactorFix(_threeTier, 'Bag', 0), isNull); // purani row
      expect(staleFactorFix(_threeTier, '', 41), 492); // khali = primary
    });

    test('restamp ke baad purane bill ki wapsi utna hi stock jitna rescale ne maana', () {
      // 1 Bag becha (factor 41 Pkt). Ladder badli: stock 82 Pkt => 2 Bag => 984 pcs.
      final r = rescaleStockForLadderChange(_twoTier, _threeTier);
      expect(r.stock, 984);
      final f = 41 * ladderRatio(_twoTier, _threeTier);
      final item = SaleItem(invoice: 'i', barcode: 'n555', product: 'N', qty: 1, unit: 'Bag', unitPrice: 12300,
          cost: 10700, amount: 12300, conversionFactor: f);
      expect(saleItemSmallestQty(item, _threeTier), 492); // 1 Bag = 492 pcs, 41 nahi
    });
  });

  group('DB', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    late Directory tempDir;
    late Database db;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      tempDir = await Directory.systemTemp.createTemp('ah_lfs_');
      await AppDatabase.instance.close();
      await databaseFactory.setDatabasesPath(tempDir.path);
      db = await AppDatabase.instance.database;
      Session.username = 'lfs-admin';
      Session.role = 'admin';
    });

    tearDown(() async {
      await AppDatabase.instance.close();
      await tempDir.delete(recursive: true);
    });

    Future<void> seedLines(double bagFactor, double pktFactor) async {
      await db.insert('sale_items', {
        'invoice': 'S1', 'barcode': 'n555', 'product': 'N', 'qty': 1.0, 'unit': 'Bag', 'unitPrice': 12300.0,
        'cost': 10700.0, 'amount': 12300.0, 'conversionFactor': bagFactor,
      });
      await db.insert('sale_items', {
        'invoice': 'S1', 'barcode': 'n555', 'product': 'N', 'qty': 2.0, 'unit': 'Pkt', 'unitPrice': 300.0,
        'cost': 520.0, 'amount': 600.0, 'conversionFactor': pktFactor,
      });
      await db.insert('returns', {
        'reference': 'S1', 'type': 'sale', 'barcode': 'n555', 'qty': 1.0, 'amount': 12300.0, 'createdAt': 1,
        'unit': 'Bag', 'lineFactor': bagFactor,
      });
    }

    Future<List<double>> factors() async => [
          for (final r in await db.query('sale_items', orderBy: 'id')) (r['conversionFactor'] as num).toDouble(),
          for (final r in await db.query('returns')) (r['lineFactor'] as num).toDouble(),
        ];

    test('item ki ladder badli => purane bills ke factor usi nisbat se', () async {
      await db.insert('products', _twoTier.toMap());
      await seedLines(41, 1);
      await ProductRepository.instance.upsert(_threeTier);
      expect(await factors(), [492, 12, 492]);
      final p = await db.query('products', where: 'barcode = ?', whereArgs: ['n555']);
      expect((p.first['stock'] as num).toDouble(), 984);
    });

    test('v47 repair: pehle se bigre factor ladder par, sahi wale jaise', () async {
      await db.insert('products', _threeTier.copyWith(stock: 984).toMap());
      await seedLines(41, 12); // Bag bigra, Pkt sahi
      expect(await repairStaleLineFactors(db), 2); // Bag sale line + return
      expect(await factors(), [492, 12, 492]);
      expect(await repairStaleLineFactors(db), 0); // dobara chalao => kuch nahi
    });
  });
}
