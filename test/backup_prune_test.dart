import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/backup/backup_prune.dart';

void main() {
  final now = DateTime(2026, 12, 24, 12);

  test('kam files => kuch nahi mitta', () {
    final f = {for (var i = 0; i < 8; i++) 'b$i': now.subtract(Duration(minutes: 30 * i))};
    expect(BackupPrune.pick(f, now: now), isEmpty);
  });

  test('ek din mein 40 backups => naye 10 rehte, baaqi mitte', () {
    final f = {for (var i = 0; i < 40; i++) 'b$i': now.subtract(Duration(minutes: 10 * i))};
    final del = BackupPrune.pick(f, now: now);
    expect(del.length, 30);
    for (var i = 0; i < 10; i++) {
      expect(del.contains('b$i'), isFalse);
    }
  });

  test('har din ka ek (30 din) rehta, us se purane mitte', () {
    final f = <String, DateTime>{};
    for (var d = 0; d < 60; d++) {
      f['d$d-a'] = now.subtract(Duration(days: d, hours: 1));
      f['d$d-b'] = now.subtract(Duration(days: d, hours: 2));
    }
    final del = BackupPrune.pick(f, now: now).toSet();
    final kept = f.keys.where((k) => !del.contains(k)).toSet();
    // naye 10 (5 din x 2) + din 5..30 ka ek ek
    for (var d = 5; d <= 30; d++) {
      expect(kept.contains('d$d-a'), isTrue, reason: 'din $d');
      expect(kept.contains('d$d-b'), isFalse, reason: 'din $d');
    }
    // 30 din se purane: sirf har mahine ka sab se naya ek
    final nov = kept.where((k) => f[k]!.isBefore(now.subtract(const Duration(days: 31)))).toList();
    for (final k in nov) {
      expect(k.endsWith('-a'), isTrue);
    }
    final months = nov.map((k) => '${f[k]!.year}-${f[k]!.month}').toSet();
    expect(months.length, nov.length, reason: 'ek mahina = ek file');
  });

  test('6 mahine tak har mahine ka ek, us se purana mitta', () {
    final f = {for (var m = 0; m < 12; m++) 'm$m': DateTime(2026, 12 - m, 10)};
    f['new'] = now;
    final del = BackupPrune.pick(f, now: now, latest: 1).toSet();
    for (var m = 1; m <= 6; m++) {
      expect(del.contains('m$m'), isFalse, reason: 'mahina $m');
    }
    for (var m = 7; m < 12; m++) {
      expect(del.contains('m$m'), isTrue, reason: 'mahina $m');
    }
  });

  test('bohat purane backups bhi naye 10 hamesha rehte hain', () {
    final f = {for (var i = 0; i < 15; i++) 'b$i': now.subtract(Duration(days: 100 + i))};
    final del = BackupPrune.pick(f, now: now);
    expect(del.length, 5);
    expect(del.contains('b0'), isFalse);
  });
}
