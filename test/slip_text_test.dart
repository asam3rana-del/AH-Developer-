import 'package:flutter_test/flutter_test.dart';
import 'package:ah_developer_kiryana_store/utils/slip_text.dart';

void main() {
  group('slip header', () {
    test('centerText pads to the middle of 32 columns', () {
      expect(centerText('ABCD'), '${' ' * 14}ABCD');
      expect(centerText('x' * 40), 'x' * 40);
    });

    test('slipHeaderBlock: name and phone centered inside a monospace block', () {
      final h = slipHeaderBlock(shopName: 'AH Store', shopPhone: '03001234567');
      expect(h.startsWith('```\n'), isTrue);
      expect(h.endsWith('\n```\n'), isTrue);
      expect(h.contains('${' ' * 12}AH Store'), isTrue);
      expect(h.contains('03001234567'), isTrue);
    });

    test('slipHeaderBlock: both empty gives empty string, phone alone still works', () {
      expect(slipHeaderBlock(shopName: '', shopPhone: ''), '');
      expect(slipHeaderBlock(shopName: '', shopPhone: '0300').contains('0300'), isTrue);
    });

    test('wrapBillHeaderForWhatsApp wraps only the lines before the first rule', () {
      const bill = '    Shop\n   0300\n--------------------------------\nInvoice: 1\n';
      final out = wrapBillHeaderForWhatsApp(bill);
      expect(out, '```\n    Shop\n   0300\n```\n--------------------------------\nInvoice: 1\n');
    });

    test('wrapBillHeaderForWhatsApp leaves text without a header untouched', () {
      expect(wrapBillHeaderForWhatsApp('--------\nabc'), '--------\nabc');
      expect(wrapBillHeaderForWhatsApp('no rule here'), 'no rule here');
    });
  });

  group('buildPaymentSlipText', () {
    final date = DateTime(2026, 11, 4, 15, 30);

    test('Payment Received: header, customer, amount, balance due', () {
      final t = buildPaymentSlipText(
        received: true,
        shopName: 'AH Store',
        shopPhone: '0300',
        partyName: 'Ali',
        amount: 5000,
        date: date,
        method: 'cash',
        billRef: 'INV-7',
        slipNo: 'PAY-1',
        balanceNow: 12000,
      );
      expect(t.contains('✦ AH Store ✦'), isTrue);
      expect(t.contains('PAYMENT RECEIVED'), isTrue);
      expect(t.contains('Customer: Ali'), isTrue);
      expect(RegExp(r'RECEIVED +Rs 5000').hasMatch(t), isTrue);
      expect(RegExp(r'Method +CASH').hasMatch(t), isTrue);
      expect(RegExp(r'Against Bill +INV-7').hasMatch(t), isTrue);
      expect(t.contains('Slip: PAY-1'), isTrue);
      expect(RegExp(r'Balance due +Rs 12000').hasMatch(t), isTrue);
      // WhatsApp par bill jaisa: dukaan bold, title bold, chhoti lakeerein, "Label: value".
      final wa = whatsAppMono(t);
      expect(wa.split('\n').first, '*AH Store*');
      expect(wa.contains('*PAYMENT RECEIVED*'), isTrue);
      expect(wa.contains(waHeavy), isTrue);
      expect(wa.contains('RECEIVED: Rs 5000'), isTrue);
      expect(wa.contains('Balance due: Rs 12000'), isTrue);
      expect(wa.contains('Date: 04/11/2026 03:30 PM'), isTrue);
    });

    test('Payment Made: supplier wording, payable and advance', () {
      final due = buildPaymentSlipText(
          received: false, shopName: 'S', partyName: 'Sup', amount: 100, date: date, balanceNow: 900);
      expect(due.contains('PAYMENT MADE'), isTrue);
      expect(due.contains('Supplier: Sup'), isTrue);
      expect(RegExp(r'Balance payable +Rs 900').hasMatch(due), isTrue);
      expect(RegExp(r'PAID +Rs 100').hasMatch(due), isTrue);
      final adv = buildPaymentSlipText(
          received: false, shopName: 'S', partyName: 'Sup', amount: 100, date: date, balanceNow: -250);
      expect(RegExp(r'Advance with you +Rs 250').hasMatch(adv), isTrue);
    });

    test('no balance line when balanceNow is null; zero balance says Rs 0', () {
      final none = buildPaymentSlipText(received: true, shopName: 'S', partyName: 'A', amount: 1, date: date);
      expect(none.contains('Balance'), isFalse);
      final zero = buildPaymentSlipText(
          received: true, shopName: 'S', partyName: 'A', amount: 1, date: date, balanceNow: 0.2);
      expect(RegExp(r'Balance now +Rs 0').hasMatch(zero), isTrue);
    });
  });

  group('whatsAppMono => phone ke aam font wala text (Dec 20)', () {
    test('lakeerein chhoti, columns "=" / ":", total bold', () {
      const src = '   ✦ Ali Store ✦\n'
          '════════════════════════════════\n'
          '           DAILY BILL\n'
          '════════════════════════════════\n'
          'Customer: Mirza Qasim\n'
          '────────────────────────────────\n'
          'Previous balance        Rs 11029\n'
          '1. Cheeni\n'
          '   3 Kg x 140               420\n'
          '════════════════════════════════\n'
          "Today's balance          Rs 500\n"
          '════════════════════════════════';
      final out = whatsAppMono(src).split('\n');
      expect(out[0], '*Ali Store*');
      expect(out[1], waHeavy);
      expect(out[2], '*DAILY BILL*');
      expect(out[5], waLight);
      expect(out[6], 'Previous balance: Rs 11029');
      expect(out[8], '   3 Kg x 140 = 420');
      expect(out[10], "*Today's balance: Rs 500*");
      expect(out.every((l) => l.length <= 40), isTrue);
    });
    test('Urdu line baayen se (LTR nishan)', () {
      final out = whatsAppMono('1. کوثر آئل\n   3 Liter x 570      1710');
      expect(out.split('\n').first, '\u200E1. کوثر آئل');
      expect(out.split('\n')[1], '   3 Liter x 570 = 1710');
    });
    test('khali / pehle se ``` => jaisa hai', () {
      expect(whatsAppMono(''), '');
      expect(whatsAppMono('```\nx\n```'), '```\nx\n```');
    });
  });
}
