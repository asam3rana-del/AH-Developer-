import 'package:ah_developer_kiryana_store/db/expiry_claim_repository.dart';
import 'package:ah_developer_kiryana_store/db/reports_repository.dart';
import 'package:ah_developer_kiryana_store/db/stock_loss.dart';
import 'package:ah_developer_kiryana_store/models/stock_movement.dart';
import 'package:flutter_test/flutter_test.dart';

StockMovement _mv(String type, double qty, {double cost = 100, String ref = '', String note = ''}) =>
    StockMovement(barcode: 'b', type: type, qty: qty, cost: cost, reference: ref, note: note, createdAt: 1);

void main() {
  test('damage ki lagat nuqsan; claim wapsi (maal + paise) minus; correction / sale shamil nahi', () {
    final s = buildStockLoss([
      _mv(MovementType.damage, -3), // 300
      _mv(MovementType.damage, -12, cost: 120, ref: 'claim:x', note: claimNote('A', 10)), // 12 pcs, carton 12 => 120
      _mv(MovementType.adjustment, 6, cost: 120, ref: 'claim-settle:x', note: settleNote(goodsQty: 6)), // 60
      _mv(MovementType.adjustment, 0, ref: 'claim-settle:y', note: settleNote(cash: 50)), // 50
      _mv(MovementType.adjustment, -5), // recount — nahi
      _mv(MovementType.sale, -2), // nahi
    ], (b) => 1);
    expect(s.damage, 300 + 12 * 120);
    expect(s.recovered, 6 * 120 + 50);
    expect(s.net, s.damage - s.recovered);

    final carton = buildStockLoss([
      _mv(MovementType.damage, -12, cost: 120),
      _mv(MovementType.adjustment, 6, cost: 120, ref: 'claim-settle:x', note: settleNote(goodsQty: 6)),
    ], (b) => 12);
    expect(carton.damage, 120);
    expect(carton.recovered, 60);
  });

  test('net profit se stock nuqsan katta hai', () {
    final pl = buildProfitLoss(sales: 1000, cogs: 700, expenses: 100, otherIncome: 50, stockLoss: 80);
    expect(pl.grossProfit, 300);
    expect(pl.netProfit, 300 + 50 - 100 - 80);
    expect(buildProfitLoss(sales: 1000, cogs: 700, expenses: 100).netProfit, 200); // purana raasta wahi
  });
}
