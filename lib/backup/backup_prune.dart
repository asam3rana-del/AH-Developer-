import 'dart:io';

import 'package:path/path.dart' as p;

import '../services/error_log.dart';

/// Dec 24: app folder mein backup files jama hoti ja rahi thin (har din + app band par har 30 min) — koi mitata
/// nahi tha. Ab har naye backup ke baad purani mitti hain:
///  * sab se naye [keepLatest] hamesha rehte hain;
///  * un ke ilawa pichle [keepDays] din mein HAR DIN ka sab se naya ek;
///  * un ke ilawa pichle [keepMonths] mahine mein HAR MAHINE ka sab se naya ek (chupke se aayi galti der se pata chale);
///  * baaqi mita do. Android Downloads copies par bhi yahi usool (tools/android_fix.sh `pickOld`).
/// Sirf hamari `.ibbackup` files ([isOurs]) — user ki koi aur file nahi chhuti.
class BackupPrune {
  BackupPrune._();

  static const keepLatest = 10;
  static const keepDays = 30;
  static const keepMonths = 6;

  /// Kaun si files mitani hain (path list). Pure — test hota hai.
  static List<String> pick(Map<String, DateTime> files, {DateTime? now, int latest = keepLatest, int days = keepDays, int months = keepMonths}) {
    final at = now ?? DateTime.now();
    final sorted = files.keys.toList()..sort((a, b) => files[b]!.compareTo(files[a]!));
    final cutoff = DateTime(at.year, at.month, at.day).subtract(Duration(days: days));
    final monthCutoff = DateTime(at.year, at.month - months, 1);
    final seenDays = <String>{};
    final seenMonths = <String>{};
    final out = <String>[];
    for (var i = 0; i < sorted.length; i++) {
      final t = files[sorted[i]]!;
      final day = '${t.year}-${t.month}-${t.day}';
      final firstOfDay = seenDays.add(day);
      final firstOfMonth = seenMonths.add('${t.year}-${t.month}');
      if (i < latest) continue;
      if (firstOfDay && !t.isBefore(cutoff)) continue;
      if (firstOfMonth && !t.isBefore(monthCutoff)) continue;
      out.add(sorted[i]);
    }
    return out;
  }

  /// [dir] mein purane backups + adhoori temp files (`.snapshot_tmp` / `.verify_tmp`, 1 din purani) mitata hai.
  /// Mitayi gayi files ki ginti. Kabhi throw nahi (backup par asar na ho).
  static Future<int> run(Directory dir, bool Function(String name) isOurs) async {
    var n = 0;
    try {
      final stamps = <String, DateTime>{};
      final old = DateTime.now().subtract(const Duration(days: 1));
      await for (final e in dir.list()) {
        if (e is! File) continue;
        final name = p.basename(e.path);
        final t = await e.lastModified();
        if (isOurs(name)) {
          stamps[e.path] = t;
        } else if ((name.endsWith('.snapshot_tmp') || name.endsWith('.verify_tmp')) && t.isBefore(old)) {
          await e.delete();
          n++;
        }
      }
      for (final path in pick(stamps)) {
        try {
          await File(path).delete();
          n++;
        } catch (e) {
          ErrorLog.note('backup prune delete', e);
        }
      }
    } catch (e) {
      ErrorLog.note('backup prune', e);
    }
    return n;
  }
}
