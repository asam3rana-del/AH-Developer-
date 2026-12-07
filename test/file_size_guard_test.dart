import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Step 5 (Dec 2026): bari screen files hisson mein tooti (part files). Yeh pehra-daar hai — koi screen / widget
/// file dobara itni na phoole ke parhna aur badalna mushkil ho. Had se upar ho to us file ka koi hissa
/// (UI builders => `extension ... on _State` part file, alag dialog => apni part file) alag karo.
const _maxLines = 1100;

void main() {
  test('lib/screens aur lib/widgets mein koi file $_maxLines lines se bari nahi', () {
    final big = <String>[];
    for (final dir in ['lib/screens', 'lib/widgets']) {
      for (final f in Directory(dir).listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        final n = f.readAsLinesSync().length;
        if (n > _maxLines) big.add('${f.path}: $n');
      }
    }
    expect(big, isEmpty, reason: 'Bari files: ${big.join(', ')}');
  });
}
