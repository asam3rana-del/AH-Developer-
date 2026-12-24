import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;

import '../db/dashboard_board_repository.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';

/// Naye (tablet / PC) dashboard ke hisse: figure card, sale / kharcha chart, live sales, top maal ki table.
/// Hanna Garments se liya (Dec 24); rang Hanna POS ke: [dashBrand] = Premium mein sona, warna scheme ka teal.

Color dashBrand(AppPalette p) => p.premium ? p.accent : dashBrand(p);
Color dashOnBrand(AppPalette p) => p.premium ? p.onAccent : Colors.white;

final _money = NumberFormat('#,##0');
String dashRs(double v) => v < 0 ? '-Rs ${_money.format(-v.round())}' : 'Rs ${_money.format(v.round())}';
String dashQty(double v) => v == v.roundToDouble() ? _money.format(v.round()) : v.toStringAsFixed(1);

/// 1,250 -> 1.3k, 250,000 -> 2.5 lac (chart ke kinare par).
String dashShort(double v) {
  String f(double x) => x == x.roundToDouble() ? x.round().toString() : x.toStringAsFixed(1);
  if (v >= 10000000) return '${f((v / 1000000).round() / 10)}cr';
  if (v >= 100000) return '${f((v / 10000).round() / 10)}L';
  if (v >= 1000) return '${f((v / 100).round() / 10)}k';
  return v.round().toString();
}

/// Safed dabba: patli lakeer, halka saya, upar heading (rang wali patti) aur daayen koi button.
class DashPanel extends StatelessWidget {
  const DashPanel({super.key, required this.title, required this.child, this.subtitle, this.trailing, this.padding = const EdgeInsets.all(16)});
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final heading = Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 4, height: subtitle == null ? 20 : 36, decoration: BoxDecoration(color: dashBrand(p), borderRadius: BorderRadius.circular(2))),
      const SizedBox(width: 10),
      Flexible(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: p.textDark)),
          if (subtitle != null) Text(subtitle!, style: TextStyle(fontSize: 12, color: p.textMuted)),
        ]),
      ),
    ]);
    return Material(
      color: p.cardWhite,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          // Tang jagah par button heading ke neeche chala jata hai.
          child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, runSpacing: 10, children: [
            heading,
            if (trailing != null) trailing!,
          ]),
        ),
        Padding(padding: padding, child: child),
      ]),
    );
  }
}

/// Upar wala figure card: rang ki patti, icon, pichhli muddat se % farq.
class DashStatCard extends StatelessWidget {
  const DashStatCard({super.key, required this.icon, required this.label, required this.value, required this.fg, required this.bg, this.change, this.hint, this.onTap});
  final IconData icon;
  final String label, value;
  final Color fg, bg;
  final int? change;
  final String? hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final up = (change ?? 0) >= 0;
    final tone = up ? p.flatTealFg : p.red;
    return Material(
      color: p.cardWhite,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: dashBrand(p).withValues(alpha: 0.45))),
      child: InkWell(
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(height: 3, color: dashBrand(p)),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(9)),
                  child: Icon(icon, size: 19, color: fg),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: change == null
                      ? const SizedBox.shrink()
                      : Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: FittedBox(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: tone.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                Icon(up ? Icons.trending_up : Icons.trending_down, size: 13, color: tone),
                                const SizedBox(width: 4),
                                Text('${up ? '+' : ''}$change%',
                                    textDirection: TextDirection.ltr, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: tone)),
                              ]),
                            ),
                          ),
                        ),
                ),
              ]),
              const SizedBox(height: 12),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: p.textDark)),
              ),
              const SizedBox(height: 2),
              Text(hint ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: p.textMuted)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// 30 din / 3 mahine / saal.
class DashPeriodPicker extends StatelessWidget {
  const DashPeriodPicker({super.key, required this.value, required this.onChanged});
  final DashPeriod value;
  final ValueChanged<DashPeriod> onChanged;

  static String label(DashPeriod d) => switch (d) {
        DashPeriod.today => Loc.t('Today', 'آج'),
        DashPeriod.days30 => Loc.t('30 Days', '30 دن'),
        DashPeriod.months3 => Loc.t('3 Months', '3 ماہ'),
        DashPeriod.year => Loc.t('Year', 'سال'),
      };

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (final d in const [DashPeriod.days30, DashPeriod.months3, DashPeriod.year])
        Material(
          color: d == value ? dashBrand(p) : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: () => onChanged(d),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              child: Text(label(d),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: d == value ? dashOnBrand(p) : p.textMuted)),
            ),
          ),
        ),
    ]);
  }
}

/// Sale (bhari lakeer) aur kharcha (nuqte wali lakeer). Ungli / mouse se kisi din ka asal number.
class DashChart extends StatefulWidget {
  const DashChart({super.key, required this.data, this.height = 250});
  final DashBoardData data;
  final double height;
  @override
  State<DashChart> createState() => _DashChartState();
}

class _DashChartState extends State<DashChart> {
  int? _at;

  @override
  void didUpdateWidget(DashChart old) {
    super.didUpdateWidget(old);
    if (old.data.period != widget.data.period) _at = null;
  }

  String _name(int i) {
    final s = widget.data.span;
    final a = s.buckets[i];
    return switch (widget.data.period) {
      DashPeriod.year => DateFormat('MMM yyyy').format(a),
      DashPeriod.months3 => '${DateFormat('d MMM').format(a)} – ${DateFormat('d MMM').format(DateTime(a.year, a.month, a.day + 6))}',
      _ => DateFormat('d MMM').format(a),
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final d = widget.data;
    final spend = ThemeManager.isDark.value ? p.red : p.orange;
    Widget key(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 14, height: 3, color: c),
          const SizedBox(width: 6),
          Text(t, style: TextStyle(fontSize: 12, color: p.textMuted)),
        ]);
    final i = _at;
    final empty = d.saleLine.every((v) => v == 0) && (d.expenseLine ?? const []).every((v) => v == 0);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 16, runSpacing: 4, children: [
        key(dashBrand(p), Loc.t('Sale', 'سیل')),
        if (d.expenseLine != null) key(spend, Loc.t('Expenses', 'اخراجات')),
        if (i != null)
          Text(
            [
              _name(i),
              '${Loc.t('Sale', 'سیل')} ${dashRs(d.saleLine[i])}',
              if (d.expenseLine != null) '${Loc.t('Expenses', 'اخراجات')} ${dashRs(d.expenseLine![i])}',
            ].join('  •  '),
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: p.textDark),
          ),
      ]),
      const SizedBox(height: 10),
      SizedBox(
        height: widget.height,
        child: LayoutBuilder(builder: (context, c) {
          void pick(Offset o) {
            final n = d.saleLine.length;
            final w = c.maxWidth - _ChartPainter.left - _ChartPainter.right;
            final k = n < 2 ? 0 : ((o.dx - _ChartPainter.left) / w * (n - 1)).round().clamp(0, n - 1);
            if (k != _at) setState(() => _at = k);
          }

          return Stack(children: [
            MouseRegion(
              onHover: (e) => pick(e.localPosition),
              onExit: (_) => setState(() => _at = null),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (e) => pick(e.localPosition),
                onHorizontalDragUpdate: (e) => pick(e.localPosition),
                child: CustomPaint(
                  size: Size(c.maxWidth, widget.height),
                  painter: _ChartPainter(
                    sale: d.saleLine,
                    expense: d.expenseLine,
                    labels: [
                      for (final b in d.span.buckets) DateFormat(d.period == DashPeriod.year ? 'MMM' : 'd MMM').format(b),
                    ],
                    selected: i,
                    line: dashBrand(p),
                    spend: spend,
                    grid: p.border,
                    text: p.textMuted,
                    surface: p.cardWhite,
                  ),
                ),
              ),
            ),
            if (empty)
              Positioned.fill(
                child: IgnorePointer(
                  child: Center(child: Text(Loc.t('No sales in this period yet', 'اس مدت میں ابھی کوئی سیل نہیں'), style: TextStyle(color: p.textMuted))),
                ),
              ),
          ]);
        }),
      ),
    ]);
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.sale,
    required this.expense,
    required this.labels,
    required this.selected,
    required this.line,
    required this.spend,
    required this.grid,
    required this.text,
    required this.surface,
  });
  final List<double> sale;
  final List<double>? expense;
  final List<String> labels;
  final int? selected;
  final Color line, spend, grid, text, surface;

  static const left = 42.0, right = 10.0, bottom = 24.0, top = 8.0;

  /// Upar ki had: 1 / 2 / 2.5 / 5 x 10^n, taake kinare ke number saaf hon.
  static double niceMax(double v) {
    if (v <= 0) return 1000;
    final step = v / 4;
    final mag = math.pow(10, (math.log(step) / math.ln10).floor()).toDouble();
    for (final m in const [1.0, 2.0, 2.5, 5.0, 10.0]) {
      if (step <= m * mag * 1.0000001) return m * mag * 4;
    }
    return v;
  }

  void _label(Canvas c, String s, Offset at, {bool center = false, bool end = false}) {
    final t = TextPainter(text: TextSpan(text: s, style: TextStyle(fontSize: 10.5, color: text, fontFamily: 'Roboto')), textDirection: TextDirection.ltr)..layout();
    t.paint(c, at.translate(center ? -t.width / 2 : (end ? -t.width : 0), 0));
  }

  /// Narm lakeer jo asal numberon se ooper / neeche nahi jati (monotone cubic).
  Path _curve(List<Offset> q) {
    final path = Path()..moveTo(q.first.dx, q.first.dy);
    final n = q.length;
    if (n == 1) return path;
    final slope = [for (var i = 0; i < n - 1; i++) (q[i + 1].dy - q[i].dy) / (q[i + 1].dx - q[i].dx)];
    final m = List<double>.filled(n, 0);
    m[0] = slope.first;
    m[n - 1] = slope.last;
    for (var i = 1; i < n - 1; i++) {
      final a = slope[i - 1], b = slope[i];
      m[i] = a * b <= 0 ? 0 : 2 * a * b / (a + b);
    }
    for (var i = 0; i < n - 1; i++) {
      final h = (q[i + 1].dx - q[i].dx) / 3;
      path.cubicTo(q[i].dx + h, q[i].dy + m[i] * h, q[i + 1].dx - h, q[i + 1].dy - m[i + 1] * h, q[i + 1].dx, q[i + 1].dy);
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width - left - right, h = size.height - top - bottom;
    if (w <= 0 || h <= 0 || sale.isEmpty) return;
    final max = niceMax([...sale, ...?expense].fold(0.0, math.max));
    double x(int i) => left + (sale.length < 2 ? w / 2 : w * i / (sale.length - 1));
    double y(double v) => top + h * (1 - v / max);

    final g = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final v = max * i / 4;
      canvas.drawLine(Offset(left, y(v)), Offset(size.width - right, y(v)), g);
      _label(canvas, dashShort(v), Offset(left - 8, y(v) - 7), end: true);
    }
    final every = math.max(1, (sale.length / math.max(2, (w / 62).floor())).ceil());
    for (var i = sale.length - 1; i >= 0; i -= every) {
      if (x(i) > left + 14) _label(canvas, labels[i], Offset(math.min(x(i), size.width - 20), size.height - 15), center: true);
    }

    final pts = [for (var i = 0; i < sale.length; i++) Offset(x(i), y(sale[i]))];
    final curve = _curve(pts);
    final fill = Path.from(curve)
      ..lineTo(pts.last.dx, top + h)
      ..lineTo(pts.first.dx, top + h)
      ..close();
    canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [line.withValues(alpha: 0.22), line.withValues(alpha: 0.02)]).createShader(Rect.fromLTWH(left, top, w, h)));

    final e = expense;
    if (e != null) {
      final dashed = Paint()
        ..color = spend
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      for (final m in _curve([for (var i = 0; i < e.length; i++) Offset(x(i), y(e[i]))]).computeMetrics()) {
        for (double d = 0; d < m.length; d += 9) {
          canvas.drawPath(m.extractPath(d, math.min(d + 5, m.length)), dashed);
        }
      }
    }
    canvas.drawPath(
        curve,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeJoin = StrokeJoin.round);

    final i = selected;
    if (i != null && i < sale.length) {
      canvas.drawLine(Offset(x(i), top), Offset(x(i), top + h), Paint()..color = text.withValues(alpha: 0.5));
      void dot(double v, Color c) {
        canvas.drawCircle(Offset(x(i), y(v)), 6, Paint()..color = surface);
        canvas.drawCircle(Offset(x(i), y(v)), 4.2, Paint()..color = c);
      }

      if (e != null) dot(e[i], spend);
      dot(sale[i], line);
    }
  }

  @override
  bool shouldRepaint(_ChartPainter o) =>
      o.sale != sale || o.expense != expense || o.selected != selected || o.line != line || o.surface != surface;
}

/// Taaza bills.
class DashLiveSales extends StatelessWidget {
  const DashLiveSales({super.key, required this.sales, required this.onOpen, this.now});
  final List<LiveSale> sales;
  final VoidCallback onOpen;
  final DateTime? now;

  static String ago(DateTime at, DateTime now) {
    final m = now.difference(at).inMinutes;
    if (m < 1) return Loc.t('Just now', 'ابھی');
    if (m < 60) return Loc.t('$m min ago', '$m منٹ پہلے');
    if (DateTime(at.year, at.month, at.day) == DateTime(now.year, now.month, now.day)) return DateFormat('h:mm a').format(at);
    return DateFormat('d MMM, h:mm a').format(at);
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final t = now ?? DateTime.now();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Divider(height: 1, color: p.border),
      if (sales.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
          child: Text(Loc.t('No bills yet', 'ابھی کوئی بل نہیں'), textAlign: TextAlign.center, style: TextStyle(color: p.textMuted)),
        ),
      for (final s in sales)
        InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(children: [
              CircleAvatar(
                radius: 15,
                backgroundColor: s.returned ? p.flatCoralBg : p.flatPinkBg,
                child: Icon(s.returned ? Icons.undo : Icons.receipt_long_outlined, size: 15, color: s.returned ? p.flatCoralFg : p.flatPinkFg),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.customer.isEmpty ? Loc.t('Walk-in', 'عام گاہک') : s.customer,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.textDark)),
                  Text('#${s.invoice}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
                  Text(ago(s.at, t), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: p.textMuted)),
                ]),
              ),
              const SizedBox(width: 6),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(dashRs(s.total),
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        color: s.returned ? p.textMuted : p.textDark,
                        decoration: s.returned ? TextDecoration.lineThrough : null)),
                if (s.returned)
                  Text(Loc.t('Returned', 'واپس'), style: TextStyle(fontSize: 11, color: p.red))
                else if (s.due >= 1)
                  Text(Loc.t('Due ${dashRs(s.due)}', 'باقی ${dashRs(s.due)}'), style: TextStyle(fontSize: 11, color: p.red)),
              ]),
            ]),
          ),
        ),
      Divider(height: 1, color: p.border),
      TextButton(
        onPressed: onOpen,
        style: TextButton.styleFrom(minimumSize: const Size.fromHeight(46), shape: const RoundedRectangleBorder()),
        child: Text(Loc.t('VIEW ALL SALES', 'سب سیل دیکھیں'), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900)),
      ),
    ]);
  }
}

/// Sab se zyada bikne wala maal (is muddat ki sale Rs mein — units mukhtalif hoti hain, is liye ginti nahi).
class DashTopTable extends StatelessWidget {
  const DashTopTable({super.key, required this.items, required this.onTap});
  final List<TopItem> items;
  final ValueChanged<TopItem> onTap;

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 620;
      TextStyle head() => TextStyle(fontSize: 11, letterSpacing: 0.4, fontWeight: FontWeight.w900, color: p.textMuted);
      Widget cell(double w, Widget child, {bool end = true}) =>
          SizedBox(width: w, child: Align(alignment: end ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart, child: child));
      Widget one(String s, TextStyle st) => Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: st);
      final num = TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.textDark);
      final saleW = wide ? 100.0 : 84.0, stockW = wide ? 130.0 : 90.0;

      Widget category(String s) => s.isEmpty
          ? const SizedBox.shrink()
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: p.flatAmberBg, borderRadius: BorderRadius.circular(6)),
              child: one(s, TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: p.flatAmberFg)),
            );

      Widget row(TopItem x) {
        final tone = x.low ? p.red : p.flatTealFg;
        return InkWell(
          onTap: () => onTap(x),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: p.flatPinkBg, borderRadius: BorderRadius.circular(9)),
                child: Icon(Icons.inventory_2_outlined, size: 18, color: p.flatPinkFg),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  one(x.name, TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: p.textDark)),
                  if (!wide)
                    one([if (x.category.isNotEmpty) x.category, dashRs(x.price)].join('  •  '), TextStyle(fontSize: 11.5, color: p.textMuted)),
                ]),
              ),
              if (wide) cell(130, category(x.category), end: false),
              cell(saleW, Text(dashRs(x.sale), style: num)),
              cell(stockW, one(x.stockText, TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: tone))),
              if (wide) cell(92, Text(dashRs(x.price), style: num)),
            ]),
          ),
        );
      }

      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: p.fieldFill,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(children: [
            Expanded(child: one(Loc.t('ITEM', 'آئٹم'), head())),
            if (wide) cell(130, one(Loc.t('CATEGORY', 'کیٹیگری'), head()), end: false),
            cell(saleW, one(Loc.t('SALE', 'سیل'), head())),
            cell(stockW, one(Loc.t('STOCK', 'سٹاک'), head())),
            if (wide) cell(92, one(Loc.t('RATE', 'ریٹ'), head())),
          ]),
        ),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 16),
            child: Text(Loc.t('Best sellers will show here after the first sales', 'پہلی سیل کے بعد زیادہ بکنے والا مال یہاں آئے گا'),
                textAlign: TextAlign.center, style: TextStyle(color: p.textMuted)),
          ),
        for (final x in items) ...[Divider(height: 1, color: p.border), row(x)],
      ]);
    });
  }
}
