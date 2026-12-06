import 'package:intl/intl.dart';
import '../utils/branding.dart';

import '../utils/loc.dart';
import 'app_database.dart';
import 'day_book_repository.dart';
import 'reports_repository.dart';

/// "Din ki Report" — ek din ka poora khulasa ek safhe par (sale, wasooli, udhaar, purchase, kharcha, cash,
/// munafa, top items), WhatsApp par bhejne layak text ke saath.
///
/// Naya hisaab nahi — wahi numbers jo Reports (ReportsRepository: sale, munafa, returns, top items) aur
/// Day Book (DayBookRepository: cash in / out, double counting ke fix samet) dikhate hain, ek jagah.
/// Admin / Manager (Reports wali `reports_summary` ijazat, kyun ke cost / munafa hai).
/// Report kitne arse ki: ek din, hafta (Peer se Itwaar) ya mahina.
enum ReportSpan { day, week, month }

/// [span] ke mutabiq [anyDay] wale arse ki local-midnight hadood: (shuru, khatam — khatam shamil nahi).
/// Hafta PEER (Monday) se. DateTime(y, m, d + n) — daylight-saving din bhi theek. PURE — test mein.
(DateTime, DateTime) spanBounds(ReportSpan span, DateTime anyDay) {
  final d = DateTime(anyDay.year, anyDay.month, anyDay.day);
  switch (span) {
    case ReportSpan.day:
      return (d, DateTime(d.year, d.month, d.day + 1));
    case ReportSpan.week:
      final s = DateTime(d.year, d.month, d.day - (d.weekday - DateTime.monday));
      return (s, DateTime(s.year, s.month, s.day + 7));
    case ReportSpan.month:
      return (DateTime(d.year, d.month, 1), DateTime(d.year, d.month + 1, 1));
  }
}

/// Pichla / agla arsa ([step] = -1 / +1) — us arse ka pehla din.
DateTime shiftSpan(ReportSpan span, DateTime anyDay, int step) {
  final (s, _) = spanBounds(span, anyDay);
  switch (span) {
    case ReportSpan.day:
      return DateTime(s.year, s.month, s.day + step);
    case ReportSpan.week:
      return DateTime(s.year, s.month, s.day + 7 * step);
    case ReportSpan.month:
      return DateTime(s.year, s.month + step, 1);
  }
}

String reportSpanTitle(ReportSpan span) => switch (span) {
      ReportSpan.day => Loc.t('Daily Report', 'روزانہ رپورٹ'),
      ReportSpan.week => Loc.t('Weekly Report', 'ہفتہ وار رپورٹ'),
      ReportSpan.month => Loc.t('Monthly Report', 'ماہانہ رپورٹ'),
    };

/// Arse ka label: "01 Dec 2026 (Tuesday)" / "30 Nov – 06 Dec 2026" / "December 2026".
String reportSpanLabel(ReportSpan span, DateTime anyDay) {
  final (s, e) = spanBounds(span, anyDay);
  switch (span) {
    case ReportSpan.day:
      return DateFormat('dd MMM yyyy (EEEE)').format(s);
    case ReportSpan.week:
      final last = DateTime(e.year, e.month, e.day - 1);
      final left = s.year == last.year ? DateFormat('dd MMM').format(s) : DateFormat('dd MMM yyyy').format(s);
      return '$left – ${DateFormat('dd MMM yyyy').format(last)}';
    case ReportSpan.month:
      return DateFormat('MMMM yyyy').format(s);
  }
}

/// Pichle arse se % farq. Pichla qareeb 0 ho to null (farq be-maani). PURE.
double? pctChange(double cur, double prev) {
  if (prev.abs() < 0.5) return null;
  return (cur - prev) / prev.abs() * 100;
}

/// "+12%" / "-5%" / "0%".
String changeText(double pct) {
  final r = pct.round();
  return r > 0 ? '+$r%' : '$r%';
}

/// "pichle din / hafte / mahine se".
String vsPrevLabel(ReportSpan span) => switch (span) {
      ReportSpan.day => Loc.t('vs previous day', 'پچھلے دن سے'),
      ReportSpan.week => Loc.t('vs last week', 'پچھلے ہفتے سے'),
      ReportSpan.month => Loc.t('vs last month', 'پچھلے مہینے سے'),
    };

class DailyReport {
  const DailyReport({
    this.prev,
    required this.day,
    this.span = ReportSpan.day,
    required this.report,
    required this.cash,
    required this.creditGiven,
    required this.customerReceived,
    required this.supplierPaid,
    required this.purchaseCredit,
    required this.purchaseCount,
  });

  /// Arse ka pehla din (din / hafte ka Peer / mahine ki 1 tareekh).
  final DateTime day;
  final ReportSpan span;

  /// Pichle arse (kal / pichla hafta / pichla mahina) ki report — muqable ke liye (na mil sake to null).
  final ReportData? prev;

  double? get saleChange => prev == null ? null : pctChange(report.totalSales, prev!.totalSales);
  double? get grossChange => prev == null ? null : pctChange(report.pl.grossProfit, prev!.pl.grossProfit);
  double? get netChange => prev == null ? null : pctChange(report.pl.netProfit, prev!.pl.netProfit);
  double? get expenseChange => prev == null ? null : pctChange(report.totalExpenses, prev!.totalExpenses);

  /// Sale, munafa (P&L), purchase, kharcha, returns, top items — Reports jaisa.
  final ReportData report;

  /// Cash in / out / net — Day Book jaisa.
  final DayBookSummary cash;

  /// Is din ke sale bills par baqi (udhaar diya).
  final double creditGiven;

  /// Customers se wasooli (alag payment entries — us din ke bill ke saath wali nahi, wo sale mein hai).
  final double customerReceived;

  /// Suppliers ko diye (alag payment entries).
  final double supplierPaid;

  /// Is din ki purchase bills par baqi (supplier ka udhaar).
  final double purchaseCredit;
  final int purchaseCount;

  /// Sale par usi waqt mila paisa (bill total - baqi).
  double get cashAtSale {
    final v = report.totalSales - creditGiven;
    return v < 0 ? 0 : v;
  }
}

final NumberFormat _money = NumberFormat('#,##0');
String dailyMoney(double v) => 'Rs ${_money.format(v.round())}';

/// WhatsApp / share ke liye saada text (Roman Urdu ya Urdu, Loc ke mutabiq). PURE — test/daily_report_test.dart.
String dailyReportText(DailyReport d, {String shopName = ''}) {
  final r = d.report;
  final date = reportSpanLabel(d.span, d.day);
  final b = StringBuffer();
  b.writeln('*${shopName.trim().isEmpty ? 'Hanna POS' : shopName.trim()}*');
  b.writeln('${reportSpanTitle(d.span)} — $date');
  b.writeln();
  b.writeln('*${Loc.t('SALE', 'سیل')}*');
  b.writeln('${Loc.t('Total sale', 'کل سیل')}: ${dailyMoney(r.totalSales)}  (${r.saleCount} ${Loc.t('bills', 'بل')})');
  b.writeln('${Loc.t('Cash at sale', 'سیل پر وصول')}: ${dailyMoney(d.cashAtSale)}');
  b.writeln('${Loc.t('Credit given', 'ادھار دیا')}: ${dailyMoney(d.creditGiven)}');
  if (r.saleReturns > 0) b.writeln('${Loc.t('Sale returns', 'سیل واپسی')}: ${dailyMoney(r.saleReturns)}');
  b.writeln('${Loc.t('Collection (old dues)', 'وصولی (پرانا بقایا)')}: ${dailyMoney(d.customerReceived)}');
  b.writeln();
  b.writeln('*${Loc.t('PURCHASE & EXPENSE', 'خریداری اور خرچہ')}*');
  b.writeln('${Loc.t('Purchase', 'خریداری')}: ${dailyMoney(r.totalPurchases)}  (${d.purchaseCount} ${Loc.t('bills', 'بل')})');
  if (d.purchaseCredit > 0) b.writeln('${Loc.t('Purchase on credit', 'ادھار خریداری')}: ${dailyMoney(d.purchaseCredit)}');
  if (r.purchaseReturns > 0) b.writeln('${Loc.t('Purchase returns', 'خریداری واپسی')}: ${dailyMoney(r.purchaseReturns)}');
  b.writeln('${Loc.t('Paid to suppliers', 'سپلائرز کو ادا')}: ${dailyMoney(d.supplierPaid)}');
  b.writeln('${Loc.t('Expenses', 'اخراجات')}: ${dailyMoney(r.totalExpenses)}');
  if (r.pl.stockLoss > 0.009) {
    b.writeln('${Loc.t('Stock loss (damage / expiry)', 'اسٹاک نقصان (ٹوٹا / ایکسپائر)')}: ${dailyMoney(r.pl.stockLoss)}');
  } else if (r.pl.stockLoss < -0.009) {
    b.writeln('${Loc.t('Claim recovery', 'کلیم واپسی')}: ${dailyMoney(-r.pl.stockLoss)}');
  }
  b.writeln();
  b.writeln('*${Loc.t('CASH', 'کیش')}*');
  b.writeln('${Loc.t('Cash in', 'کیش آیا')}: ${dailyMoney(d.cash.cashIn)}');
  b.writeln('${Loc.t('Cash out (incl. expenses)', 'کیش گیا (خرچہ سمیت)')}: ${dailyMoney(d.cash.cashOutWithExpenses)}');
  b.writeln('${Loc.t('Net cash', 'خالص کیش')}: ${dailyMoney(d.cash.net)}');
  b.writeln();
  b.writeln('*${Loc.t('PROFIT', 'منافع')}*');
  b.writeln('${Loc.t('Gross profit', 'مجموعی منافع')}: ${dailyMoney(r.pl.grossProfit)}');
  b.writeln('${r.pl.isLoss ? Loc.t('Net loss', 'خالص نقصان') : Loc.t('Net profit', 'خالص منافع')}: ${dailyMoney(r.pl.netProfit.abs())}');
  final cmp = <String>[
    // Sale ka % farq nahi dikhate (user ki marzi) — sirf munafa / kharcha.
    if (d.netChange != null) '${Loc.t('Net profit', 'خالص منافع')} ${changeText(d.netChange!)}',
    if (d.expenseChange != null) '${Loc.t('Expenses', 'اخراجات')} ${changeText(d.expenseChange!)}',
  ];
  if (cmp.isNotEmpty) {
    b.writeln();
    b.writeln('*${vsPrevLabel(d.span).toUpperCase()}*');
    b.writeln(cmp.join('  |  '));
  }
  if (r.topProducts.isNotEmpty) {
    b.writeln();
    b.writeln('*${Loc.t('TOP ITEMS', 'زیادہ بکنے والے')}*');
    var i = 1;
    for (final t in r.topProducts) {
      final q = t.totalQty == t.totalQty.roundToDouble() ? t.totalQty.toInt().toString() : t.totalQty.toStringAsFixed(2);
      b.writeln('${i++}. ${t.product} — $q');
    }
  }
  b.writeln();
  b.write('_${poweredByLine}_');
  return b.toString();
}

class DailyReportRepository {
  DailyReportRepository._();
  static final DailyReportRepository instance = DailyReportRepository._();

  /// [span] = din / hafta / mahina; [day] us arse ka koi bhi din.
  Future<DailyReport> load(DateTime day, {ReportSpan span = ReportSpan.day}) async {
    final (from, to) = spanBounds(span, day);
    final start = from.millisecondsSinceEpoch;
    final end = to.millisecondsSinceEpoch;
    // ReportsRepository khud ijazat check karta hai (Admin / Manager); range inclusive hai.
    final report = await ReportsRepository.instance.load(ReportRange(start, end - 1));
    ReportData? prev;
    try {
      final (ps, pe) = spanBounds(span, shiftSpan(span, from, -1));
      prev = await ReportsRepository.instance.load(ReportRange(ps.millisecondsSinceEpoch, pe.millisecondsSinceEpoch - 1));
    } catch (_) {} // muqabla na ho sake to report phir bhi
    final book = await DayBookRepository.instance.loadRange(start, end);
    final db = await AppDatabase.instance.database;

    Future<double> scalar(String sql, List<Object?> a) async {
      final rows = await db.rawQuery(sql, a);
      if (rows.isEmpty) return 0.0;
      return ((rows.first.values.first) as num?)?.toDouble() ?? 0.0;
    }

    final args = [start, end];
    final creditGiven = await scalar(
        "SELECT COALESCE(SUM(MAX(total - paid, 0)),0) FROM sales WHERE createdAt >= ? AND createdAt < ? AND status!='returned'",
        args);
    final purchaseCredit = await scalar(
        "SELECT COALESCE(SUM(MAX(total - paid, 0)),0) FROM purchases WHERE createdAt >= ? AND createdAt < ? AND status!='returned'",
        args);
    final purchaseCount = (await scalar(
            "SELECT COUNT(*) FROM purchases WHERE createdAt >= ? AND createdAt < ? AND status!='returned'", args))
        .toInt();
    // Alag wasooli: usi din ke bill ke saath wali payment pehle se sale ke "paid" mein hai — dobara nahi.
    final customerReceived = await scalar(
        "SELECT COALESCE(SUM(amount),0) FROM payments WHERE partyType='customer' AND amount > 0 AND method != 'adjustment' "
        'AND createdAt >= ? AND createdAt < ? '
        "AND (billReference = '' OR billReference NOT IN (SELECT invoice FROM sales WHERE createdAt >= ? AND createdAt < ?))",
        [start, end, start, end]);
    final supplierPaid = await scalar(
        "SELECT COALESCE(SUM(amount),0) FROM payments WHERE partyType='supplier' AND amount > 0 AND method != 'adjustment' "
        'AND createdAt >= ? AND createdAt < ? '
        "AND (billReference = '' OR billReference NOT IN (SELECT billNo FROM purchases WHERE createdAt >= ? AND createdAt < ?))",
        [start, end, start, end]);

    return DailyReport(
      day: from,
      span: span,
      prev: prev,
      report: report,
      cash: book.summary,
      creditGiven: creditGiven,
      customerReceived: customerReceived,
      supplierPaid: supplierPaid,
      purchaseCredit: purchaseCredit,
      purchaseCount: purchaseCount,
    );
  }
}
