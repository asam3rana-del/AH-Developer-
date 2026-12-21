import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/db/bill_cost_repair_repository.dart';
import 'package:ah_developer_kiryana_store/db/cost_check_repository.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';

void main() {
  group('isSuspiciousLineCost', () {
    test('cost sale se bohat zyada = shak', () {
      expect(isSuspiciousLineCost(194000, 45786), isTrue);
    });
    test('normal margin = theek', () {
      expect(isSuspiciousLineCost(900, 1000), isFalse);
      expect(isSuspiciousLineCost(1000, 1000), isFalse);
    });
    test('thora loss (1.5x se kam) shak nahi', () {
      expect(isSuspiciousLineCost(1400, 1000), isFalse);
    });
    test('chhoti raqam par rounding shor nahi', () {
      expect(isSuspiciousLineCost(30, 10), isFalse);
    });
    test('cost 0 ya nan shak nahi', () {
      expect(isSuspiciousLineCost(0, 100), isFalse);
      expect(isSuspiciousLineCost(double.nan, 100), isFalse);
    });
  });

  group('repairedLineCost', () {
    // Outer (primary) = 10 dabbi; cost per outer Rs 2360.
    final p = Product(
      barcode: 'c',
      name: 'Capstan',
      stock: 0,
      cost: 2360,
      salePrice: 2500,
      unit: 'outer',
      secondaryUnit: 'dabbi',
      secondaryUnitQty: 10,
    );

    test('1 outer = poori cost', () {
      expect(repairedLineCost(p, 1, 'outer', 10), 2360);
    });
    test('3 dabbi = 3/10 cost', () {
      expect(repairedLineCost(p, 3, 'dabbi', 1), 708);
    });
    test('stored factor 0 ho to ladder se', () {
      expect(repairedLineCost(p, 1, 'outer', 0), 2360);
    });
  });

  group('Dec 21: baad mein nayi chhoti unit (pcs) juri — purana factor 12 guna na kare', () {
    // نسوار555: pehle Bag = 41 Pkt (factor 41, smallest Pkt), ab Bag = 41 Pkt = 492 pcs.
    const naswar = Product(
      barcode: 'n',
      name: 'Naswar 555',
      unit: 'Bag',
      secondaryUnit: 'Pkt',
      secondaryUnitQty: 41,
      tertiaryUnit: 'pcs',
      tertiaryUnitQty: 12,
      stock: 0,
      cost: 10700,
    );
    test('purchase rate per Bag (purana factor 41) => 10700, 128400 nahi', () {
      expect(purchaseRateToPrimary(naswar, 10700, 'Bag', 41), closeTo(10700, 0.01));
    });
    test('unit ab item mein na ho to jama factor hi', () {
      expect(purchaseRateToPrimary(naswar, 100, 'Peti', 246), closeTo(200, 0.01));
    });
    test('1 Pkt ki cost (purana factor 1) => ~261, 3132 nahi', () {
      expect(repairedLineCost(naswar, 1, 'Pkt', 1), closeTo(260.98, 0.01));
    });
  });
}
