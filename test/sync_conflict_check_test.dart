import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/db/sync_conflict_check.dart';

void main() {
  test('order bill nishan: banana / parhna', () {
    final k = SyncConflictCheck.orderBillKey('AAAA-17', 'INV-9');
    expect(k, 'customer_order:AAAA-17#bill:INV-9');
    expect(SyncConflictCheck.parseOrderBillKey(k), ('AAAA-17', 'INV-9'));
    expect(SyncConflictCheck.parseOrderBillKey('customer_order:AAAA-17'), isNull, reason: 'order khud, bill nahi');
    expect(SyncConflictCheck.parseOrderBillKey('shop_name'), isNull);
  });

  test('bill ka sahi paid: cash + juri payments, total se ziada nahi', () {
    expect(SyncConflictCheck.expectedPaid(total: 300, atSale: 100, linked: 50), 150);
    expect(SyncConflictCheck.expectedPaid(total: 300, atSale: 300, linked: 50), 300);
    expect(SyncConflictCheck.expectedPaid(total: 300, atSale: 0, linked: 0), 0);
  });
}
