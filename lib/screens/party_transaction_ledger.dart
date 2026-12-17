part of 'party_transaction_screen.dart';

// Dec 17: Party Details par "Ledger" — pehla (opening) balance se shuru, har bill / payment ke baad chalta
// hua balance (Reports > Party Reports wala hi hisaab: buildLedgerLines + runLedger). Sirf dikhana; koi raqam
// nahi badli. Sirf jinhein party_reports ki ijazat hai.
extension _PartyLedger on _PartyTransactionScreenState {
  bool get _canLedger => Permissions.can('party_reports');

  Future<void> _openLedger() async {
    _set(() {
      _ledger = true;
      _ledgerRows = null;
    });
    try {
      final b = await PartyReportsRepository.instance.bills(isCustomer: widget.isCustomer, id: widget.partyId);
      final pays = await PartyReportsRepository.instance.payments(isCustomer: widget.isCustomer, id: widget.partyId);
      if (!mounted) return;
      final opening = _stats?.opening ?? 0.0;
      _set(() => _ledgerRows = runLedger(opening, buildLedgerLines(bills: b, payments: pays)).rows);
    } catch (e) {
      ErrorLog.note('party ledger', e);
      if (mounted) _set(() => _ledgerRows = const []);
    }
  }

  Widget _ledgerView(AppPalette p) {
    final rows = _ledgerRows;
    if (rows == null) {
      return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
    }
    final st = _stats;
    final opening = st?.opening ?? 0.0;
    final closing = rows.isEmpty ? opening : rows.last.balance;
    final df = DateFormat('dd MMM yy');
    final head = TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.textMuted);
    String n(double v) => v.abs() < 0.005 ? '' : _rs(v).replaceFirst('Rs ', '');

    Widget row(String date, String detail, double dr, double cr, double bal, {bool bold = false, Color? bg}) {
      final w = bold ? FontWeight.w800 : FontWeight.w500;
      return Container(
        color: bg,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 4,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(date, style: TextStyle(fontSize: 12.5, fontWeight: w, color: p.textDark)),
              if (detail.isNotEmpty) Text(detail, style: TextStyle(fontSize: 11, color: p.textMuted)),
            ]),
          ),
          Expanded(flex: 3, child: Text(n(dr), textAlign: TextAlign.right, style: TextStyle(fontSize: 12.5, fontWeight: w, color: p.textDark))),
          Expanded(flex: 3, child: Text(n(cr), textAlign: TextAlign.right, style: TextStyle(fontSize: 12.5, fontWeight: w, color: p.flatTealFg))),
          Expanded(
            flex: 3,
            child: Text(_rs(bal).replaceFirst('Rs ', ''),
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: bal > 0.009 ? p.red : p.textDark)),
          ),
        ]),
      );
    }

    final billWord = widget.isCustomer ? Loc.t('Sale bill', 'سیل بل') : Loc.t('Purchase bill', 'خریداری بل');
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: _cardDeco(p),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: p.border.withValues(alpha: 0.35),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(children: [
            Expanded(flex: 4, child: Text(Loc.t('Date', 'تاریخ'), style: head)),
            Expanded(flex: 3, child: Text(Loc.t('Bill', 'بل'), textAlign: TextAlign.right, style: head)),
            Expanded(flex: 3, child: Text(Loc.t('Paid', 'ادا'), textAlign: TextAlign.right, style: head)),
            Expanded(flex: 3, child: Text(Loc.t('Balance', 'بیلنس'), textAlign: TextAlign.right, style: head)),
          ]),
        ),
        row(Loc.t('Opening Balance', 'ابتدائی بیلنس'), Loc.t('Old balance', 'پرانا حساب'), 0, 0, opening,
            bold: true, bg: AppBrand.champagne.withValues(alpha: 0.12)),
        for (final r in rows) ...[
          Divider(height: 1, color: p.border),
          row(
            df.format(DateTime.fromMillisecondsSinceEpoch(r.line.time)),
            r.line.isPayment ? Loc.t('Payment', 'ادائیگی') : billWord,
            r.line.dr,
            r.line.cr,
            r.balance,
          ),
        ],
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(Loc.t('No bills or payments yet', 'ابھی کوئی بل یا ادائیگی نہیں'),
                style: TextStyle(color: p.textMuted)),
          ),
        Divider(height: 1, color: p.border),
        row(Loc.t('Balance now', 'موجودہ بیلنس'), '', 0, 0, closing,
            bold: true, bg: AppBrand.champagne.withValues(alpha: 0.12)),
        if (st != null && st.stuck.abs() > 0.009)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Text(
                Loc.t('Plus stuck (old) balance ${_rs(st.stuck)} = ${_rs(closing + st.stuck)}',
                    'اس کے علاوہ پھنسا ہوا (پرانا) بیلنس ${_rs(st.stuck)} = ${_rs(closing + st.stuck)}'),
                style: TextStyle(fontSize: 12, color: p.textMuted)),
          ),
      ]),
    );
  }
}
