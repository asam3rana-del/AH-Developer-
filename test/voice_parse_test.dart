import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/utils/voice_parse.dart';

/// AWAZ SE ITEM: boli hui baat => (item, miqdaar), aur qareebi product (Roman Urdu ki mukhtalif spelling).
void main() {
  group('parseVoiceItem', () {
    void check(String spoken, String query, double? qty) {
      final v = parseVoiceItem(spoken);
      expect((v.query, v.qty), (query, qty), reason: spoken);
    }

    test('Roman Urdu / English / hindse', () {
      check('cheeni do kilo', 'cheeni', 2);
      check('rice paanch', 'rice', 5);
      check('2 kg sugar', 'sugar', 2);
      check('5kg atta', 'atta', 5);
      check('doodh aadha litre', 'doodh', 0.5);
      check('dhai kilo daal', 'daal', 2.5);
      check('surf excel', 'surf excel', null);
      check('lipton tea three packet', 'lipton tea', 3);
    });

    test('dozen / darjan => x12', () {
      check('anday ek darjan', 'anday', 12);
      check('eggs dozen', 'eggs', 12);
    });

    test('"de do" / "add karo" hukm hai, miqdaar nahi', () {
      check('cheeni de do', 'cheeni', null);
      check('rice add karo', 'rice', null);
      check('cheeni do kilo de do', 'cheeni', 2);
    });

    test('Urdu likhai + Urdu hindse', () {
      check('چینی دو کلو', 'چینی', 2);
      check('۳ کلو آٹا', 'آٹا', 3);
    });
  });

  group('rankByVoice', () {
    const names = [
      'CHEENI', 'CHEENI DESI', 'DOODH OLPERS', 'ATTA 10KG', 'RICE SUPER KERNEL', 'SURF EXCEL', 'LIPTON TEA',
      'DALDA GHEE', 'SUGAR',
    ];
    List<String> rank(String q) => rankByVoice<String>(q, names, (n) => n);

    test('mukhtalif spelling: chini = cheeni, dudh = doodh, aata = atta', () {
      expect(rank('chini').first, 'CHEENI');
      expect(rank('dudh').first, 'DOODH OLPERS');
      expect(rank('aata').first, 'ATTA 10KG');
      expect(rank('sugr').first, 'SUGAR');
    });

    test('adhoora / ulta jumla bhi mile', () {
      expect(rank('olpers milk').first, 'DOODH OLPERS');
      expect(rank('chai lipton').first, 'LIPTON TEA');
    });

    test('kuch na mile => khali (ghalat item nahi chunta)', () {
      expect(rank('basmati'), isEmpty);
      expect(rank(''), isEmpty);
    });

    test('kab seedha chunen, kab list dikhayen', () {
      expect(voiceIsConfident('cheeni', rank('cheeni')), isTrue, reason: 'naam hoo-ba-hoo');
      expect(voiceIsConfident('chini', ['CHEENI DESI', 'CHEENI']), isFalse, reason: 'do qareebi => list');
      expect(voiceIsConfident('surf', rank('surf')), isTrue);
      expect(voiceIsConfident('sugr', rank('sugr')), isTrue, reason: 'sirf ek milta julta');
      expect(voiceIsConfident('x', const []), isFalse);
    });

    test('search tag bhi dekha jata hai', () {
      final r = rankByVoice<String>('chawal', const ['RICE SUPER KERNEL', 'SURF EXCEL'], (n) => n,
          extra: (n) => n.startsWith('RICE') ? 'chawal' : '');
      expect(r.first, 'RICE SUPER KERNEL');
    });
  });

  test('mostlyUrduNames', () {
    expect(mostlyUrduNames(const ['چینی', 'آٹا', 'RICE']), isTrue);
    expect(mostlyUrduNames(const ['CHEENI', 'RICE', 'آٹا']), isFalse);
    expect(mostlyUrduNames(const []), isFalse);
  });

  test('voiceSearchText: search ke liye sirf naam', () {
    expect(voiceSearchText('cheeni do kilo'), 'cheeni');
    expect(voiceSearchText('  surf excel '), 'surf excel');
    expect(voiceSearchText('do'), 'do', reason: 'kuch na bache to poori baat');
  });
}
