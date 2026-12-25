import 'package:intl/intl.dart';
import 'bill_text.dart' show ReceiptFmt;
import 'branding.dart';

/// Slip / bill ke header aur Payment Received / Payment Made ki WhatsApp slip ka text.
/// Sab PURE functions hain (DB / UI nahi) taake test ho sakein.

/// [t] ko [width] columns mein center karta hai (monospace maan kar). Lamba ho to jaisa hai waisa.
String centerText(String t, {int width = 32}) {
  final s = t.trim();
  if (s.length >= width) return s;
  return ' ' * ((width - s.length) ~/ 2) + s;
}

/// WhatsApp mein ``` ke andar ka text monospace dikhta hai, is liye centering wahan theek nazar aati hai.
/// Shop ka naam aur phone center mein (khali ho to chhod diya jata hai). Dono khali => ''.
String slipHeaderBlock({required String shopName, String shopPhone = '', int width = 32}) {
  final lines = <String>[
    if (shopName.trim().isNotEmpty) centerText(shopName, width: width),
    if (shopPhone.trim().isNotEmpty) centerText(shopPhone, width: width),
  ];
  if (lines.isEmpty) return '';
  return '```\n${lines.join('\n')}\n```\n';
}

/// Bill ke text (buildSaleBillText / buildPurchaseBillText) ka upar wala header hissa (pehli '-----' line se
/// pehle ki lines) WhatsApp ke liye monospace block bana deta hai. Rule line na mile to text jaisa hai waisa.
String wrapBillHeaderForWhatsApp(String billText) {
  final lines = billText.split('\n');
  final i = lines.indexWhere((l) => l.startsWith('--------'));
  if (i <= 0) return billText;
  final header = lines.sublist(0, i).join('\n');
  if (header.trim().isEmpty) return billText;
  return '```\n$header\n```\n${lines.sublist(i).join('\n')}';
}

/// WhatsApp bill text (Dec 20): pehle poora ``` (monospace) mein jata tha — lekin Urdu naam wale bill par WhatsApp
/// monospace lagata hi nahi, phir 32 harf ki ═ lakeer phone par toot kar do line, khaali-jagah wale columns
/// idhar udhar aur Urdu lines daayen chali jati thin. Ab aisa text jo AAM font mein bhi saaf dikhe:
///  * ═ / ─ lakeer => chhoti (phone ki chaurai mein)
///  * "baayan    daayan" columns => "baayan = daayan" (item: "3 Liter x 570 = 1710") ya "baayan: daayan"
///  * do bhaari lakeeron ke beech wali line (TOTAL / Today's balance) => *bold*
///  * Urdu wali line ke shuru mein LTR nishan — line baayen se, baqi bill ki tarah
///  * beech mein rakhe (centered) lines ki aage wali khaali jagah hata di; dukaan ka naam *bold*
/// Naam purana (whatsAppMono) taa ke sab jagah yahi chale. Pehle se ``` wala text jaisa hai.
String whatsAppMono(String text) {
  final t = text.trimRight();
  if (t.isEmpty || t.startsWith('```')) return text;
  return whatsAppFriendly(t);
}

final _heavyLine = RegExp(r'^\s*═+\s*$');
final _lightLine = RegExp(r'^\s*─+\s*$');
final _gap = RegExp(r'^(\s*)(\S.*?\S|\S)\s{2,}(\S.*)$');
final _arabic = RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]');
const _ltr = '\u200E';
const waHeavy = '══════════════';
const waLight = '──────────────';

String whatsAppFriendly(String text) {
  final src = text.trimRight().split('\n');
  final out = <String>[];
  for (var i = 0; i < src.length; i++) {
    final raw = src[i].trimRight();
    if (_heavyLine.hasMatch(raw)) {
      out.add(waHeavy);
      continue;
    }
    if (_lightLine.hasMatch(raw)) {
      out.add(waLight);
      continue;
    }
    var line = raw;
    final m = _gap.firstMatch(line);
    if (m != null) {
      final indent = m.group(1)!.length >= 2 ? '   ' : '';
      final left = m.group(2)!, right = m.group(3)!.trim();
      // "Date: 20/12/2026  10:30 AM" => sirf ek space (waqt); item => "=", baqi => ":".
      line = RegExp(r'^\d{1,2}:\d{2}').hasMatch(right)
          ? '$indent$left $right'
          : (left.contains(' x ') ? '$indent$left = $right' : '$indent$left: $right');
    } else if (raw.startsWith('  ') && !raw.trimLeft().startsWith(RegExp(r'\d'))) {
      line = raw.trimLeft(); // centered (dukaan / title / Powered by)
    }
    final prevHeavy = i > 0 && _heavyLine.hasMatch(src[i - 1]);
    final nextHeavy = i + 1 < src.length && _heavyLine.hasMatch(src[i + 1]);
    final t = line.trim();
    if (t.startsWith('✦') && t.endsWith('✦')) {
      line = '*${t.replaceAll('✦', '').trim()}*';
    } else if (prevHeavy && nextHeavy && t.isNotEmpty && !t.startsWith('*')) {
      line = '*$t*';
    }
    if (_arabic.hasMatch(line)) line = '$_ltr$line';
    out.add(line);
  }
  return out.join('\n');
}

/// Payment Received (customer) / Payment Made (supplier) ki slip. [balanceNow] = us waqt party ka baqi
/// (customer: +ve = customer ne dena hai; supplier: +ve = humne dena hai), null ho to nahi likha jata.
/// Dec 25: sale bill jaisa hi dhancha (ReceiptFmt: ✦ dukaan ✦, ═ TITLE ═, row, bhaari patti mein raqam,
/// Thank you + Powered by) — WhatsApp par [whatsAppMono] se bill jaisa hi dikhta hai.
String buildPaymentSlipText({
  required bool received,
  required String shopName,
  String shopPhone = '',
  required String partyName,
  required double amount,
  required DateTime date,
  String method = '',
  String billRef = '',
  String note = '',
  String? slipNo,
  double? balanceNow,
  int width = 32,
}) {
  final b = StringBuffer();
  final f = ReceiptFmt(width);
  f.header(b, shopName: shopName, phone: shopPhone, title: received ? 'PAYMENT RECEIVED' : 'PAYMENT MADE');
  if (slipNo != null && slipNo.isNotEmpty) b.writeln('Slip: $slipNo');
  b.writeln('Date: ${DateFormat('dd/MM/yyyy  hh:mm a').format(date)}');
  b.writeln('${received ? 'Customer' : 'Supplier'}: ${partyName.trim().isEmpty ? '-' : partyName.trim()}');
  if (method.trim().isNotEmpty || billRef.trim().isNotEmpty || note.trim().isNotEmpty) {
    b.writeln(f.light);
    if (method.trim().isNotEmpty) b.writeln(f.row('Method', method.trim().toUpperCase()));
    if (billRef.trim().isNotEmpty) b.writeln(f.row('Against Bill', billRef.trim()));
    if (note.trim().isNotEmpty) b.writeln('Note: ${note.trim()}');
  }
  f.grand(b, received ? 'RECEIVED' : 'PAID', 'Rs ${amount.round()}');
  if (balanceNow != null) {
    if (balanceNow.abs() < 0.5) {
      b.writeln(f.row('Balance now', 'Rs 0'));
    } else if (received) {
      b.writeln(balanceNow > 0
          ? f.row('Balance due', 'Rs ${balanceNow.round()}')
          : f.row('Advance with us', 'Rs ${(-balanceNow).round()}'));
    } else {
      b.writeln(balanceNow > 0
          ? f.row('Balance payable', 'Rs ${balanceNow.round()}')
          : f.row('Advance with you', 'Rs ${(-balanceNow).round()}'));
    }
  }
  f.thanks(b, 'Thank you!');
  return b.toString();
}
