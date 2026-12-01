import 'package:ah_developer_kiryana_store/services/extra_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('default: sab ON (purani dukaan par kuch na badle)', () async {
    SharedPreferences.setMockInitialValues({});
    await ExtraTools.load();
    for (final t in ExtraTool.values) {
      expect(ExtraTools.on(t), isTrue, reason: t.name);
    }
  });

  test('OFF yaad rehta hai, revision badhta hai', () async {
    SharedPreferences.setMockInitialValues({});
    await ExtraTools.load();
    final r = ExtraTools.revision.value;
    await ExtraTools.set(ExtraTool.zakat, false);
    expect(ExtraTools.on(ExtraTool.zakat), isFalse);
    expect(ExtraTools.revision.value, r + 1);
    ExtraTools.resetForTest();
    await ExtraTools.load();
    expect(ExtraTools.on(ExtraTool.zakat), isFalse);
    expect(ExtraTools.on(ExtraTool.workers), isTrue);
  });
}
