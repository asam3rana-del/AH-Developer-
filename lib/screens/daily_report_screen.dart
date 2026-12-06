import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../db/daily_report_repository.dart';
import '../db/user_repository.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';

/// Din ki Report: ek din ka poora khulasa + WhatsApp / share. Reports aur Dashboard se khulti hai.
class DailyReportScreen extends StatefulWidget {
  const DailyReportScreen({super.key});

  @override
  State<DailyReportScreen> createState() => _DailyReportScreenState();
}

class _DailyReportScreenState extends State<DailyReportScreen> {
  DateTime _day = DateTime.now();
  ReportSpan _span = ReportSpan.day;
  DailyReport? _data;
  String? _error;
  bool _loading = true;
  String _shop = '';

  @override
  void initState() {
    super.initState();
    UserRepository.instance.getSetting('shop_name').then((v) {
      if (mounted) setState(() => _shop = v?.trim() ?? '');
    });
    _load();
  }

  bool get _isToday {
    final n = DateTime.now();
    return _day.year == n.year && _day.month == n.month && _day.day == n.day;
  }

  /// Chuna hua arsa abhi wala (aaj / is hafte / is mahine) hai? To aage nahi ja sakte.
  bool get _isCurrent {
    final (_, end) = spanBounds(_span, _day);
    return !end.isBefore(DateTime.now()) || _isToday;
  }

  String get _barLabel {
    final (s, _) = spanBounds(_span, _day);
    final cur = _isCurrent;
    switch (_span) {
      case ReportSpan.day:
        return cur
            ? '${Loc.t('Today', 'آج')} • ${DateFormat('dd MMM yyyy').format(_day)}'
            : DateFormat('EEE, dd MMM yyyy').format(_day);
      case ReportSpan.week:
        return cur
            ? '${Loc.t('This week', 'یہ ہفتہ')} • ${reportSpanLabel(_span, s)}'
            : reportSpanLabel(_span, s);
      case ReportSpan.month:
        return cur ? '${Loc.t('This month', 'یہ مہینہ')} • ${reportSpanLabel(_span, s)}' : reportSpanLabel(_span, s);
    }
  }

  void _setSpan(ReportSpan s) {
    if (s == _span) return;
    _span = s;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await DailyReportRepository.instance.load(_day, span: _span);
      if (!mounted) return;
      setState(() {
        _data = d;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Bad state: ', '');
        _loading = false;
      });
    }
  }

  void _shift(int step) {
    final next = shiftSpan(_span, _day, step);
    if (next.isAfter(DateTime.now())) return;
    _day = next;
    _load();
  }

  Future<void> _pick() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (d == null) return;
    _day = d;
    _load();
  }

  Future<void> _share() async {
    final d = _data;
    if (d == null) return;
    final text = dailyReportText(d, shopName: _shop);
    try {
      await Share.share(text);
    } catch (_) {
      // PC / kuch devices par share sheet na khule to clipboard.
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(Loc.t('Report copied — paste in WhatsApp', 'رپورٹ کاپی ہو گئی — واٹس ایپ میں پیسٹ کریں'))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.navy,
        foregroundColor: Colors.white,
        title: Text(reportSpanTitle(_span)),
        actions: [
          IconButton(
            tooltip: Loc.t('Copy', 'کاپی'),
            icon: const Icon(Icons.copy),
            onPressed: _data == null
                ? null
                : () async {
                    await Clipboard.setData(ClipboardData(text: dailyReportText(_data!, shopName: _shop)));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text(Loc.t('Report copied', 'رپورٹ کاپی ہو گئی'))));
                    }
                  },
          ),
        ],
      ),
      floatingActionButton: _data == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _share,
              backgroundColor: const Color(0xFF1FA855),
              icon: const Icon(Icons.send),
              label: Text(Loc.t('Send on WhatsApp', 'واٹس ایپ پر بھیجیں')),
            ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(children: [
            _spanBar(p),
            _dateBar(p),
            Expanded(child: _body(p)),
          ]),
        ),
      ),
    );
  }

  /// Din / Hafta / Mahina.
  Widget _spanBar(AppPalette p) {
    Widget chip(ReportSpan s, String label, IconData icon) {
      final on = _span == s;
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _setSpan(s),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: on ? p.navy : p.cardWhite,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: on ? p.navy : p.border),
              ),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 16, color: on ? Colors.white : p.navyInk),
                const SizedBox(width: 6),
                Text(label,
                    style: TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 13.5, color: on ? Colors.white : p.textDark)),
              ]),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      child: Row(children: [
        chip(ReportSpan.day, Loc.t('Day', 'دن'), Icons.today_outlined),
        chip(ReportSpan.week, Loc.t('Week', 'ہفتہ'), Icons.view_week_outlined),
        chip(ReportSpan.month, Loc.t('Month', 'مہینہ'), Icons.calendar_month_outlined),
      ]),
    );
  }

  Widget _dateBar(AppPalette p) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(children: [
        IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left)),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: _pick,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: p.cardWhite,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.border),
              ),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.calendar_today_outlined, size: 18, color: p.navyInk),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    _barLabel,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark, fontSize: 15),
                  ),
                ),
              ]),
            ),
          ),
        ),
        IconButton(onPressed: _isCurrent ? null : () => _shift(1), icon: const Icon(Icons.chevron_right)),
      ]),
    );
  }

  Widget _body(AppPalette p) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: p.red)),
        ),
      );
    }
    final d = _data!;
    final r = d.report;
    final wide = MediaQuery.of(context).size.width >= 700;

    // Pichle arse se farq: ▲ / ▼ %. [goodUp] false = barhna bura (kharcha).
    Widget change(double? pct, {bool goodUp = true}) {
      if (pct == null) return const SizedBox.shrink();
      final up = pct >= 0;
      final good = up == goodUp;
      final c = pct.round() == 0 ? p.textMuted : (good ? p.flatTealFg : p.red);
      return Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text('${up ? '▲' : '▼'} ${changeText(pct).replaceFirst('+', '').replaceFirst('-', '')} ${vsPrevLabel(d.span)}',
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: c)),
      );
    }

    Widget tile(String label, double v, {Color? color, String? sub, Widget? extra}) => Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: p.cardWhite,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.border),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: TextStyle(color: p.textMuted, fontSize: 12.5, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(dailyMoney(v),
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color ?? p.textDark)),
            ),
            if (sub != null) ...[
              const SizedBox(height: 2),
              Text(sub, style: TextStyle(color: p.textMuted, fontSize: 12)),
            ],
            if (extra != null) extra,
          ]),
        );

    Widget section(String title, List<Widget> tiles) {
      final cols = wide ? 3 : 2;
      final rows = <Widget>[];
      for (var i = 0; i < tiles.length; i += cols) {
        final chunk = tiles.sublist(i, i + cols > tiles.length ? tiles.length : i + cols);
        rows.add(Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var j = 0; j < cols; j++) ...[
                if (j > 0) const SizedBox(width: 10),
                Expanded(child: j < chunk.length ? chunk[j] : const SizedBox.shrink()),
              ],
            ]),
          ),
        ));
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
          child: Text(title,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
        ),
        ...rows,
      ]);
    }

    final net = r.pl.netProfit;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
        children: [
          section(Loc.t('SALE', 'سیل'), [
            tile(Loc.t('Total sale', 'کل سیل'), r.totalSales,
                sub: '${r.saleCount} ${Loc.t('bills', 'بل')}'), // sale ka % nahi (user ki marzi)
            tile(Loc.t('Cash at sale', 'سیل پر وصول'), d.cashAtSale, color: p.flatTealFg),
            tile(Loc.t('Credit given', 'ادھار دیا'), d.creditGiven, color: p.red),
            tile(Loc.t('Collection (old dues)', 'وصولی (پرانا بقایا)'), d.customerReceived, color: p.flatTealFg),
            if (r.saleReturns > 0) tile(Loc.t('Sale returns', 'سیل واپسی'), r.saleReturns, color: p.red),
          ]),
          section(Loc.t('PURCHASE & EXPENSE', 'خریداری اور خرچہ'), [
            tile(Loc.t('Purchase', 'خریداری'), r.totalPurchases, sub: '${d.purchaseCount} ${Loc.t('bills', 'بل')}'),
            tile(Loc.t('Purchase on credit', 'ادھار خریداری'), d.purchaseCredit),
            tile(Loc.t('Paid to suppliers', 'سپلائرز کو ادا'), d.supplierPaid),
            tile(Loc.t('Expenses', 'اخراجات'), r.totalExpenses, color: p.red, extra: change(d.expenseChange, goodUp: false)),
            if (r.purchaseReturns > 0) tile(Loc.t('Purchase returns', 'خریداری واپسی'), r.purchaseReturns),
            if (r.pl.stockLoss > 0.009)
              tile(Loc.t('Stock loss (damage / expiry)', 'اسٹاک نقصان (ٹوٹا / ایکسپائر)'), r.pl.stockLoss, color: p.red),
            if (r.pl.stockLoss < -0.009)
              tile(Loc.t('Claim recovery', 'کلیم واپسی'), -r.pl.stockLoss, color: p.flatTealFg),
          ]),
          section(Loc.t('CASH', 'کیش'), [
            tile(Loc.t('Cash in', 'کیش آیا'), d.cash.cashIn, color: p.flatTealFg),
            tile(Loc.t('Cash out (incl. expenses)', 'کیش گیا (خرچہ سمیت)'), d.cash.cashOutWithExpenses, color: p.red),
            tile(Loc.t('Net cash', 'خالص کیش'), d.cash.net, color: d.cash.net < 0 ? p.red : p.flatTealFg),
          ]),
          section(Loc.t('PROFIT', 'منافع'), [
            tile(Loc.t('Gross profit', 'مجموعی منافع'), r.pl.grossProfit, extra: change(d.grossChange)),
            tile(net < 0 ? Loc.t('Net loss', 'خالص نقصان') : Loc.t('Net profit', 'خالص منافع'), net.abs(),
                color: net < 0 ? p.red : p.flatTealFg,
                sub: Loc.t('after expenses', 'خرچے کے بعد'),
                extra: change(d.netChange)),
          ]),
          if (r.topProducts.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
              child: Text(Loc.t('TOP ITEMS', 'زیادہ بکنے والے'),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: p.textMuted)),
            ),
            Container(
              decoration: BoxDecoration(
                color: p.cardWhite,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.border),
              ),
              child: Column(children: [
                for (var i = 0; i < r.topProducts.length; i++)
                  ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 14,
                      backgroundColor: p.flatBlueBg,
                      child: Text('${i + 1}', style: TextStyle(color: p.flatBlueFg, fontWeight: FontWeight.bold)),
                    ),
                    title: Text(r.topProducts[i].product),
                    trailing: Text(
                      r.topProducts[i].totalQty == r.topProducts[i].totalQty.roundToDouble()
                          ? r.topProducts[i].totalQty.toInt().toString()
                          : r.topProducts[i].totalQty.toStringAsFixed(2),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
              ]),
            ),
          ],
        ],
      ),
    );
  }
}
