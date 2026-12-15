import '../models/product.dart';
import 'rate_mode.dart';
import 'voice_parse.dart';

/// HANNA AI (offline, Dec 2026) — PURE hissa: bola / likha hukam => kya karna hai.
///
/// Internet ya API ke baghair, dukaan ke apne items / customers / suppliers ke naam se milata hai:
///  * "Qasir ko 2 kilo pan pattay aur 1 kilo cheeni shopkeeper rate"  => sale bill (save nahi, sirf tayyar)
///  * "Haji Adnan se 8 kilo pan pattay 3535"                         => purchase (8 kg @ 3535)
///  * "aaj ki sale" / "kal ki sale" / "is mahine ki sale"            => sale ka hisaab
///  * "udhaar" / "Qasir ka udhaar"                                   => baqaya
///  * "kam stock" / "cheeni ka stock" / "cheeni ka rate"             => stock / rate
/// Screen: screens/ai_assistant_screen.dart. Test: test/command_parse_test.dart.

enum CmdKind { sale, purchase, todaySale, yesterdaySale, monthSale, dues, partyDue, lowStock, stock, rate, help, unknown }

class CmdItem {
  final Product product;
  final double qty;

  /// Product ki ladder ki unit (null = item ki default unit).
  final String? unit;

  /// Bola gaya rate (chosen unit ke hisaab se); null = app khud bhare.
  final double? rate;

  /// Jo naam suna gaya (product se milane se pehle).
  final String heard;

  /// Naam ka milan pakka nahi — card par "check karein".
  final bool unsure;
  const CmdItem(this.product, this.qty, this.unit, this.rate, this.heard, {this.unsure = false});
}

class Command {
  final CmdKind kind;

  /// Customer / supplier — list ka asli naam agar mil gaya, warna jo suna (khali = walk-in).
  final String party;
  final bool partyKnown;
  final RateMode? rateMode;
  final List<CmdItem> items;

  /// Jo item naam list mein nahi mile.
  final List<String> missing;

  /// stock / rate sawal ka item.
  final Product? product;
  const Command(this.kind,
      {this.party = '', this.partyKnown = false, this.rateMode, this.items = const [], this.missing = const [], this.product});

  /// Kai andaazon mein se behtar chunne ke liye.
  int get score {
    if (kind == CmdKind.unknown) return 0;
    if (kind == CmdKind.sale || kind == CmdKind.purchase) {
      return 10 + items.length * 5 - missing.length * 4 + (partyKnown ? 3 : 0) - items.where((i) => i.unsure).length;
    }
    return 8 + (product != null || partyKnown ? 2 : 0);
  }
}

// ------------------------------------------------------------------ words

const _koWords = {'ko', 'kou', 'کو'};
const _seWords = {'se', 'say', 'sy', 'سے'};
const _andWords = {'aur', 'or', 'and', 'اور', ','};
const _saleWords = {'sale', 'sales', 'sell', 'bikri', 'bechi', 'becha', 'biki', 'bika', 'سیل', 'فروخت', 'بکری', 'بکا', 'بکی'};
const _yesterdayWords = {'kal', 'yesterday', 'کل'};
const _monthWords = {'mahine', 'mahina', 'mahinay', 'month', 'monthly', 'مہینے', 'مہینہ', 'ماہ'};
const _dueWords = {'udhaar', 'udhar', 'udhaarr', 'baqaya', 'baqiya', 'balance', 'khata', 'ادھار', 'بقایا', 'بیلنس', 'کھاتہ', 'کھاتا'};
const _stockWords = {'stock', 'stok', 'maal', 'سٹاک', 'اسٹاک', 'مال'};
const _lowWords = {'kam', 'khatam', 'low', 'short', 'کم', 'ختم'};
const _rateWords = {'rate', 'qeemat', 'keemat', 'price', 'ریٹ', 'قیمت'};
const _helpWords = {'help', 'madad', 'مدد', 'ہیلپ'};
const _purchaseWords = {'purchase', 'khareed', 'kharid', 'khareedi', 'liya', 'liye', 'aaya', 'aya', 'mangwaya', 'خریداری', 'خریدا', 'لیا', 'آیا'};
const _rupeeWords = {'rs', 'rupay', 'rupaye', 'rupee', 'rupees', 'rupe', 'روپے', 'روپیہ'};
const _glueWords = {'ka', 'ke', 'ki', 'ky', 'kay', 'wala', 'wali', 'wale', 'par', 'pe', 'per', 'pr', 'kitna', 'kitni', 'kitne', 'hai', 'he', 'ha', 'hain', 'batao', 'bata', 'dikhao', 'kya', 'kia', 'is', 'iss', 'ye', 'yeh', 'sab', 'list', 'کا', 'کے', 'کی', 'والا', 'والی', 'پر', 'کتنا', 'کتنی', 'ہے', 'ہیں', 'بتاؤ', 'دکھاؤ', 'کیا', 'اس', 'یہ', 'سب', 'لسٹ', 'bill', 'bana', 'banao', 'بل', 'بناؤ'};

const Map<String, RateMode> _rateModeWords = {
  'shopkeeper': RateMode.shopkeeper, 'dukandar': RateMode.shopkeeper, 'dukaandar': RateMode.shopkeeper,
  'دکاندار': RateMode.shopkeeper, 'wholesale': RateMode.wholesale, 'thok': RateMode.wholesale,
  'تھوک': RateMode.wholesale, 'retail': RateMode.retail, 'parchoon': RateMode.retail, 'پرچون': RateMode.retail,
};

/// Unit ke lafz => ek hi "khandan" (kilo = kg = کلو).
const Map<String, String> _unitGroup = {
  'kilo': 'kg', 'kg': 'kg', 'kgs': 'kg', 'kilogram': 'kg', 'kilograms': 'kg', 'کلو': 'kg', 'کلوگرام': 'kg',
  'gram': 'g', 'grams': 'g', 'gm': 'g', 'gms': 'g', 'g': 'g', 'گرام': 'g',
  'litre': 'l', 'liter': 'l', 'litres': 'l', 'liters': 'l', 'ltr': 'l', 'لیٹر': 'l',
  'ml': 'ml',
  'pc': 'pcs', 'pcs': 'pcs', 'piece': 'pcs', 'pieces': 'pcs', 'adad': 'pcs', 'dana': 'pcs', 'عدد': 'pcs', 'دانہ': 'pcs',
  'packet': 'pkt', 'packets': 'pkt', 'pack': 'pkt', 'packs': 'pkt', 'pkt': 'pkt', 'پیکٹ': 'pkt',
  'carton': 'ctn', 'cartons': 'ctn', 'ctn': 'ctn', 'peti': 'ctn', 'پیٹی': 'ctn', 'کارٹن': 'ctn',
  'box': 'box', 'dabba': 'box', 'dibba': 'box', 'ڈبہ': 'box', 'ڈبا': 'box',
  'bori': 'bag', 'bag': 'bag', 'bags': 'bag', 'بوری': 'bag', 'thaila': 'bag',
  'bottle': 'btl', 'bottles': 'btl', 'botal': 'btl', 'بوتل': 'btl',
  'dozen': 'dz', 'darjan': 'dz', 'درجن': 'dz',
  'quarter': 'qtr', 'کوارٹر': 'qtr',
};

String _westernDigits(String s) {
  const urdu = '۰۱۲۳۴۵۶۷۸۹', arabic = '٠١٢٣٤٥٦٧٨٩';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final u = urdu.indexOf(ch), a = arabic.indexOf(ch);
    b.write(u >= 0 ? '$u' : (a >= 0 ? '$a' : ch));
  }
  return b.toString();
}

/// "2kg" => "2 kg", "3,535" => "3535", Urdu hindse => 0-9, raqam ke nishan alag.
List<String> commandWords(String text) {
  var s = _westernDigits(text.toLowerCase());
  s = s.replaceAllMapped(RegExp(r'(\d),(\d{3})'), (m) => '${m[1]}${m[2]}');
  s = s.replaceAllMapped(RegExp(r'(\d)([a-z؀-ۿ]+)'), (m) => '${m[1]} ${m[2]}');
  s = s.replaceAll(RegExp(r'[،,]'), ' , ').replaceAll(RegExp(r'[.!?۔؟]'), ' ');
  return s.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
}

bool _any(List<String> words, Set<String> set) => words.any(set.contains);

/// Sab se qareeb naam (score ke saath), na mile to null.
(T, double)? _best<T>(String query, Iterable<T> items, String Function(T) name, {String Function(T)? extra, double min = 0.62}) {
  if (query.trim().isEmpty) return null;
  (T, double)? best;
  for (final it in items) {
    final s = voiceScore(query, name(it), extra?.call(it) ?? '');
    if (s >= min && (best == null || s > best.$2)) best = (it, s);
  }
  return best;
}

/// Product ki ladder mein bola hua unit dhoondo (naam seedha, phir khandan se). Na mile => null.
String? resolveUnit(Product p, String? spoken) {
  if (spoken == null || spoken.isEmpty) return null;
  final ladder = p.unitLadder();
  for (final t in ladder) {
    if (t.unit.trim().toLowerCase() == spoken) return t.unit;
  }
  final g = _unitGroup[spoken];
  if (g == null) return null;
  for (final t in ladder) {
    if (_unitGroup[t.unit.trim().toLowerCase()] == g) return t.unit;
  }
  return null;
}

/// Ek item ka hissa: "2 kilo pan pattay 3535" => naam, qty, unit, rate.
CmdItem? _parseItem(List<String> words, List<Product> products, Set<String> knownUnits, List<String> missing) {
  String? unit;
  double? rate;
  final rest = <String>[];
  var numbers = 0;
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    if (_rupeeWords.contains(w)) continue;
    if (_rateWords.contains(w) || _glueWords.contains(w)) continue;
    if (unit == null && (knownUnits.contains(w) || _unitGroup.containsKey(w)) && !_isNumberWord(w)) {
      unit = w;
      continue;
    }
    final n = double.tryParse(w);
    if (n != null) {
      numbers++;
      // Pehla hindsa miqdaar (parseVoiceItem lega), doosra rate.
      if (numbers >= 2) {
        rate = n;
        continue;
      }
    }
    rest.add(w);
  }
  final v = parseVoiceItem(rest.join(' '));
  final query = v.query.trim();
  if (query.isEmpty) return null;
  final hit = _best<Product>(query, products, (p) => p.name, extra: (p) => p.searchTag);
  if (hit == null) {
    missing.add(query);
    return null;
  }
  final p = hit.$1;
  var qty = v.qty ?? 1;
  var chosen = resolveUnit(p, unit);
  // Pao / aadha bola aur unit na batayi => kilo samjho (agar item kilo mein hai).
  if (unit == null && v.qty != null && v.qty! < 1) chosen = resolveUnit(p, 'kg');
  // Kilo bola par item gram mein bikta hai (ya ulta) => miqdaar badlo.
  if (chosen == null && unit != null) {
    final g = _unitGroup[unit];
    if (g == 'kg' && resolveUnit(p, 'gram') != null) {
      chosen = resolveUnit(p, 'gram');
      qty = qty * 1000;
      if (rate != null) rate = rate / 1000;
    } else if (g == 'g' && resolveUnit(p, 'kg') != null) {
      chosen = resolveUnit(p, 'kg');
      qty = qty / 1000;
      if (rate != null) rate = rate * 1000;
    }
  }
  final confident = hit.$2 >= 0.9 || voiceIsConfident(query, rankByVoice<Product>(query, products, (x) => x.name).map((x) => x.name).toList());
  return CmdItem(p, qty, chosen, rate, query, unsure: !confident);
}

bool _isNumberWord(String w) => double.tryParse(w) != null;

List<List<String>> _splitItems(List<String> words) {
  final out = <List<String>>[];
  var cur = <String>[];
  for (final w in words) {
    if (_andWords.contains(w)) {
      if (cur.isNotEmpty) out.add(cur);
      cur = <String>[];
    } else {
      cur.add(w);
    }
  }
  if (cur.isNotEmpty) out.add(cur);
  return out;
}

/// Bola / likha hukam samjho. [customers] / [suppliers]: list ke naam (party milane ke liye).
Command parseCommand(String text, List<Product> products,
    {List<String> customers = const [], List<String> suppliers = const []}) {
  final all = commandWords(text);
  if (all.isEmpty) return const Command(CmdKind.unknown);

  RateMode? mode;
  final words = <String>[];
  for (final w in all) {
    final m = _rateModeWords[w];
    if (m != null) {
      mode = m;
      continue;
    }
    words.add(w);
  }
  final knownUnits = <String>{
    for (final p in products)
      for (final t in p.unitLadder()) t.unit.trim().toLowerCase(),
  }..removeWhere((u) => u.isEmpty);
  final hasDigits = words.any((w) => double.tryParse(w) != null);
  final koAt = words.indexWhere(_koWords.contains);
  final seAt = words.indexWhere(_seWords.contains);

  String clean(List<String> ws) =>
      ws.where((w) => !_glueWords.contains(w) && !_dueWords.contains(w) && !_purchaseWords.contains(w)).join(' ').trim();

  // ---- sawal (pehle) ----
  if (_any(words, _helpWords) && words.length <= 3) return const Command(CmdKind.help);

  if (_any(words, _dueWords)) {
    final names = [...customers, ...suppliers];
    final rest = clean(words.where((w) => !_koWords.contains(w) && !_seWords.contains(w)).toList());
    final hit = _best<String>(rest, names, (n) => n, min: 0.7);
    if (hit != null) return Command(CmdKind.partyDue, party: hit.$1, partyKnown: true);
    return const Command(CmdKind.dues);
  }

  if (_any(words, _saleWords) && koAt < 0 && !hasDigits) {
    if (_any(words, _yesterdayWords)) return const Command(CmdKind.yesterdaySale);
    if (_any(words, _monthWords)) return const Command(CmdKind.monthSale);
    return const Command(CmdKind.todaySale);
  }

  if (_any(words, _stockWords) && !hasDigits && koAt < 0 && seAt < 0) {
    final rest = clean(words.where((w) => !_stockWords.contains(w) && !_lowWords.contains(w)).toList());
    final hit = _best<Product>(rest, products, (p) => p.name, extra: (p) => p.searchTag);
    if (hit != null) return Command(CmdKind.stock, product: hit.$1);
    if (_any(words, _lowWords) || rest.isEmpty) return const Command(CmdKind.lowStock);
    return Command(CmdKind.stock, missing: [rest]);
  }

  if (_any(words, _rateWords) && !hasDigits && koAt < 0 && seAt < 0) {
    final rest = clean(words.where((w) => !_rateWords.contains(w)).toList());
    final hit = _best<Product>(rest, products, (p) => p.name, extra: (p) => p.searchTag);
    if (hit != null) return Command(CmdKind.rate, product: hit.$1);
    return Command(CmdKind.rate, missing: [if (rest.isNotEmpty) rest]);
  }

  // ---- bill ----
  CmdKind kind;
  List<String> partyWords;
  List<String> itemWords;
  if (koAt >= 0 && (seAt < 0 || koAt < seAt)) {
    kind = CmdKind.sale;
    partyWords = words.sublist(0, koAt);
    itemWords = words.sublist(koAt + 1);
  } else if (seAt >= 0) {
    kind = CmdKind.purchase;
    partyWords = words.sublist(0, seAt);
    itemWords = words.sublist(seAt + 1);
  } else {
    kind = _any(words, _purchaseWords) ? CmdKind.purchase : CmdKind.sale;
    partyWords = const [];
    itemWords = words;
  }
  itemWords = itemWords.where((w) => !_purchaseWords.contains(w) && !_saleWords.contains(w)).toList();
  final partyText = clean(partyWords.where((w) => !_saleWords.contains(w)).toList());

  final missing = <String>[];
  final items = <CmdItem>[];
  for (final seg in _splitItems(itemWords)) {
    final it = _parseItem(seg, products, knownUnits, missing);
    if (it != null) items.add(it);
  }
  if (items.isEmpty && missing.isEmpty) return const Command(CmdKind.unknown);

  var party = partyText;
  var known = false;
  final list = kind == CmdKind.sale ? customers : suppliers;
  final hit = _best<String>(partyText, list, (n) => n, min: 0.7);
  if (hit != null) {
    party = hit.$1;
    known = true;
  }
  return Command(kind, party: party, partyKnown: known, rateMode: mode, items: items, missing: missing);
}

/// Phone ke kai andaaze — jo sab se zyada samajh aaye wahi.
Command bestCommand(List<String> heard, List<Product> products,
    {List<String> customers = const [], List<String> suppliers = const []}) {
  Command? best;
  for (var i = 0; i < heard.length; i++) {
    final c = parseCommand(heard[i], products, customers: customers, suppliers: suppliers);
    if (best == null || c.score > best.score) best = c;
  }
  return best ?? const Command(CmdKind.unknown);
}
