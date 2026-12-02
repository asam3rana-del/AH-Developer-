import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/utils/bill_returns.dart';
import 'package:flutter_test/flutter_test.dart';

BillLine _l(String b, String n, double q, double rate, {String unit = 'pcs'}) =>
    BillLine(barcode: b, product: n, qty: q, unit: unit, unitPrice: rate, amount: q * rate);

void main() {
  test('wapsi nahi => waisa hi', () {
    final lines = [_l('a', 'Ghee', 2, 500)];
    final (full, back) = withReturnsShown(lines, const []);
    expect(full, same(lines));
    expect(back, isEmpty);
  });

  test('aadhi line wapas => bill mein poori qty, neeche wapsi', () {
    // 10 becha, 3 wapas => sale_items mein 7 bacha.
    final (full, back) = withReturnsShown([_l('a', 'Zarda color', 7, 10), _l('b', 'Ghee', 2, 590)], const [ReturnRow('a', 3, 30)]);
    expect(full.first.qty, 10);
    expect(full.first.amount, 100);
    expect(full[1].qty, 2); // baqi line waisi
    expect(back.single.product, 'Zarda color');
    expect(back.single.qty, 3);
    expect(back.single.amount, 30);
  });

  test('poori line wapas (bill se mit gayi) => products se naam, bill mein wapas dikhe', () {
    final (full, back) = withReturnsShown([_l('b', 'Ghee', 2, 590)], const [ReturnRow('x', 2, 1400), ReturnRow('x', 1, 700)],
        products: {'x': ('Coke 1.5', 'Pet')});
    expect(full, hasLength(2));
    expect(full.last.product, 'Coke 1.5');
    expect(full.last.qty, 3);
    expect(full.last.amount, 2100);
    expect(back.single.amount, 2100);
    expect(back.single.unit, 'Pet');
  });

  test('mit chuki line ki unit: bottle wapas => "Bottle", "ctn" nahi', () {
    // 1 ctn = 12 Bottle (secondary). Smallest = Bottle.
    const water = Product(barcode: 'w', name: 'Natural water', unit: 'ctn', secondaryUnit: 'Bottle', secondaryUnitQty: 12);
    expect(soldUnitFor(water, 10, 10), 'Bottle'); // 10 bottle wapas => 10 chhoti
    expect(soldUnitFor(water, 1, 12), 'ctn'); // 1 ctn wapas => 12 chhoti
    expect(soldUnitFor(water, 3, 0), 'ctn'); // stock record na mile => primary
  });
}
