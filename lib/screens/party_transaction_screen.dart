import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../db/app_database.dart';
import '../db/due_reminders_repository.dart' show whatsAppDigits;
import '../db/party_repository.dart';
import '../db/party_transaction_repository.dart';
import '../db/user_repository.dart';
import '../db/purchase_history_repository.dart';
import '../db/sale_history_repository.dart';
import '../db/payment_repository.dart';
import '../models/misc_entities.dart';
import '../models/party.dart';
import '../models/purchase.dart';
import '../models/return_entry.dart';
import '../models/sale.dart';
import '../services/session.dart';
import '../services/whatsapp_sender.dart';
import '../theme/theme_manager.dart';
import '../utils/bill_doc.dart';
import '../utils/loc.dart';
import '../utils/slip_pdf_data.dart';
import '../utils/slip_text.dart';
import '../db/later_goods_repository.dart';
import 'later_goods_screen.dart';
import '../utils/sale_cart.dart' show formatQty;
import '../widgets/party_avatar.dart';
import '../widgets/slip_share.dart';
import '../widgets/role_guard.dart';
import 'bill_preview_screen.dart';
import 'edit_party_dialog.dart';
import 'for_whom_screen.dart';
import 'payments_screen.dart' show showPaymentDialog;
import 'purchase_screen.dart';
import 'sale_screen.dart';
import '../widgets/contact_pick_button.dart';
import '../utils/money_format.dart';

/// Mirrors PartyTransactionActivity.kt.
///
/// Ek party (customer / supplier) ki APNI transactions: balance card (Opening + You'll Get/Give),
/// Stuck split card, stat grid (Total / Paid / Overdue / Credit Limit / Last activity), Share
/// Statement, search + All/Bills/Payments chips, aur bills + standalone payments ki merged list.
///
///  * Bill row tap => "Billed Items" dialog: har line Edit (qty/rate) / Delete — sirf admin.
///  * Payment row: Edit / Delete (admin) aur Share. Header: Edit Name, Receive/Make Payment.
///  * Balance HAMESHA live ledger se (opening + running + stuck), stored field se nahi.
///
/// Farq (Flutter):
///  * Share Statement / Share receipt: share plugin nahi, clipboard mein copy hota hai
///    (Party Dashboard ke Share summary jaisa).
///  * Payment save ke baad "Share receipt?" offer nahi — har payment row par Share chip hai.
///  * Overdue ab asli hai: bill ki `dueDate` (DB v10, Due Reminders screen se set hoti hai) guzar chuki ho
///    aur paisa baqi ho to.
///  * Supplier ki screen sirf admin/manager ke liye (cashier ko purchase data nahi milta).
class PartyTransactionScreen extends StatefulWidget {
  final int partyId;
  final String partyName;
  final bool isCustomer;

  /// Dashboard "+" menu ke Payment Received/Made ke liye: screen khulte hi payment dialog.
  final bool openPayment;

  /// Picker se aaye to party ka baqaya pehle se maloom hai (stats load hone se pehle dialog khulta hai).
  final double dueHint;

  const PartyTransactionScreen({
    super.key,
    required this.partyId,
    required this.partyName,
    required this.isCustomer,
    this.openPayment = false,
    this.dueHint = 0,
  });

  @override
  State<PartyTransactionScreen> createState() => _PartyTransactionScreenState();
}

class _PartyTransactionScreenState extends State<PartyTransactionScreen> {
  final _repo = PartyTransactionRepository.instance;
  final _dateTimeFmt = DateFormat('dd MMM yyyy, hh:mm a');
  final _dateFmt = DateFormat('dd MMM yyyy');
  final _searchCtrl = TextEditingController();

  late String _name = widget.partyName;
  String _phone = '';
  PartyTxStats? _stats;
  List<TxEntry> _entries = const [];
  TxFilter _filter = TxFilter.all;
  // Amanat / Loan (sirf customers): party ki qism aur bachi hui raqam (signed: loan +, amanat -). Display-only.
  String _loanKind = '';
  double _loanOutstanding = 0.0;
  bool _loading = true;
  bool _hasForWhom = false; // customer ke kuch bill "kis ke liye" wale (cook / caterer)
  int _laterCount = 0; // "Baad mein dena" — is customer ka abhi na diya maal (lines)
  int _loadSeq = 0; // Kotlin loadJob.cancel(): purani load ka late natija naya na bigaade.

  AppPalette get _p => ThemeManager.palette;
  bool get _blocked => !widget.isCustomer && !Session.isAdminOrManager;
  Color get _accent => widget.isCustomer ? _p.flatTealFg : _p.flatCoralFg;

  @override
  void initState() {
    super.initState();
    if (_blocked) return;
    _load();
    if (widget.openPayment) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _payment());
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- helpers

  String _rs(double v) => rsText(v);

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  bool _requireAdmin() {
    if (Session.isAdmin) return true;
    _toast(Loc.t('Only Admin can do this action', 'صرف ایڈمن یہ عمل کر سکتا ہے'));
    return false;
  }

  /// Khata adjustment (bina cash) ka unwan: musbat = balance kam, manfi = balance zyada.
  String _adjTitle(Payment pay) => pay.amount >= 0
      ? Loc.t('Adjustment (balance reduced)', 'ایڈجسٹمنٹ (بقایا کم)')
      : Loc.t('Adjustment (balance added)', 'ایڈجسٹمنٹ (بقایا زیادہ)');

  String _payLabel(Payment pay) {
    if (pay.method == adjustmentMethod) {
      return _adjTitle(pay) + (pay.note.isNotEmpty ? '  \u2022  ${pay.note}' : '');
    }
    final base = widget.isCustomer
        ? Loc.t('Payment Received', 'ادائیگی وصول ہوئی')
        : Loc.t('Payment Made', 'ادائیگی ہوئی');
    return '$base  \u2022  ${pay.method.toUpperCase()}'
        '${pay.note.isNotEmpty ? '  \u2022  ${pay.note}' : ''}'
        '${pay.billReference.isNotEmpty ? '  \u2022  ${Loc.t('Against', 'برائے راست')} ${pay.billReference}' : ''}';
  }

  // ------------------------------------------------------------ amanat / loan

  bool get _hasLoanRows => _entries.any((e) => e.isLoan);

  /// Ledger row ka naam: kind (loan / amanat) x type (given / recovered / adjusted / removed).
  String _loanLabel(ReturnLogRow r) {
    final amanat = r.kind == 'amanat';
    final String base;
    switch (r.type) {
      case kLogGiven:
        base = amanat ? Loc.t('Deposit Received', 'امانت وصول ہوئی') : Loc.t('Loan Given', 'قرض دیا');
        break;
      case kLogRecovered:
        base = amanat ? Loc.t('Deposit Returned', 'امانت واپس کی') : Loc.t('Loan Recovered', 'قرض وصول ہوا');
        break;
      case kLogRemoved:
        base = amanat ? Loc.t('Deposit Entry Removed', 'امانت کی انٹری ہٹائی') : Loc.t('Loan Entry Removed', 'قرض کی انٹری ہٹائی');
        break;
      default:
        base = amanat ? Loc.t('Deposit Adjusted', 'امانت ایڈجسٹ') : Loc.t('Loan Adjusted', 'قرض ایڈجسٹ');
    }
    return r.id == -1 ? '$base  \u2022  ${Loc.t('earlier records', 'پرانا ریکارڈ')}' : base;
  }

  String get _loanChipLabel =>
      _loanKind == 'amanat' ? Loc.t('Deposit', 'امانت') : Loc.t('Loan', 'قرض');

  // ------------------------------------------------------------------- load

  Future<void> _load() async {
    final seq = ++_loadSeq;
    try {
      final d = await _repo.load(isCustomer: widget.isCustomer, partyId: widget.partyId);
      if (!mounted || seq != _loadSeq) return;
      _hasForWhom = widget.isCustomer && d.sales.any((s) => s.status == 'active' && s.forWhom.isNotEmpty);
      if (widget.isCustomer) {
        try {
          _laterCount = await LaterGoodsRepository.instance.pendingCount(customerId: widget.partyId);
        } catch (_) {}
        if (!mounted || seq != _loadSeq) return;
      }

      final bills = <TxBill>[
        for (final s in d.sales) (total: s.total, paid: s.paid, status: s.status, createdAt: s.createdAt, dueDate: s.dueDate),
        for (final b in d.purchases) (total: b.total, paid: b.paid, status: b.status, createdAt: b.createdAt, dueDate: b.dueDate),
      ];
      final stats = computePartyTxStats(
        bills: bills,
        standalone: [for (final pay in d.payments) (amount: pay.amount, billReference: pay.billReference)],
        opening: d.opening,
        stuck: d.stuck,
        creditLimit: d.creditLimit,
        knownBillIds: {for (final s in d.sales) s.invoice, for (final b in d.purchases) b.billNo},
      );

      final saleLabel = Loc.t('Sale', 'سیل');
      final purchaseLabel = Loc.t('Purchase', 'خریداری');
      final entries = <TxEntry>[
        for (final s in d.sales)
          TxEntry(
            createdAt: s.createdAt,
            isPayment: false,
            sale: s,
            searchText: '${_dateTimeFmt.format(DateTime.fromMillisecondsSinceEpoch(s.createdAt))} $saleLabel ${s.total}'
                .toLowerCase(),
          ),
        for (final b in d.purchases)
          TxEntry(
            createdAt: b.createdAt,
            isPayment: false,
            purchase: b,
            searchText:
                '${_dateTimeFmt.format(DateTime.fromMillisecondsSinceEpoch(b.createdAt))} $purchaseLabel ${b.total}'
                    .toLowerCase(),
          ),
        for (final pay in d.payments)
          TxEntry(
            createdAt: pay.createdAt,
            isPayment: true,
            payment: pay,
            searchText:
                '${_dateTimeFmt.format(DateTime.fromMillisecondsSinceEpoch(pay.createdAt))} ${_payLabel(pay)} ${pay.amount} ${pay.method} ${pay.note} ${pay.billReference}'
                    .toLowerCase(),
          ),
        // Amanat / Loan: sirf dikhane wali rows (balance mein pehle se hain, dobara nahi ginti).
        if (widget.isCustomer)
          for (final r in ledgerLogRows(d.loanKind, d.loanEntries, d.loanLog))
            TxEntry(
              createdAt: r.date,
              isPayment: false,
              loan: r,
              searchText: [
                if (r.date > 0) _dateTimeFmt.format(DateTime.fromMillisecondsSinceEpoch(r.date)),
                _loanLabel(r),
                r.amount.abs().toString(),
                if (r.note.isNotEmpty) r.note,
              ].join(' ').toLowerCase(),
            ),
      ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

      setState(() {
        _phone = d.phone;
        _stats = stats;
        _loanKind = d.loanKind;
        _loanOutstanding = widget.isCustomer ? signedReturnTotal(d.loanKind, d.loanEntries) : 0.0;
        _entries = entries;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() => _loading = false);
      _toast(e.toString());
    }
  }

  // ---------------------------------------------------------------- actions

  /// ✏️ = POORA edit (naam, phone, credit limit, opening balance, stuck, rate type…) seedha yahin se.
  /// Pehle yeh sirf naam badalta tha; opening balance ke liye wapas list > card > Edit jana padta tha.
  Future<void> _editParty() async {
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(widget.isCustomer ? 'customers' : 'suppliers',
          where: 'id = ?', whereArgs: [widget.partyId], limit: 1);
      if (!mounted) return;
      if (rows.isEmpty) {
        _toast(Loc.t('Party not found', 'پارٹی نہیں ملی'));
        return;
      }
      final String newName;
      if (widget.isCustomer) {
        final c = Customer.fromMap(rows.first);
        if (!await showEditCustomerDialog(context, c)) return;
        newName = (await db.query('customers', columns: ['name'], where: 'id = ?', whereArgs: [widget.partyId]))
                .firstOrNull?['name'] as String? ??
            c.name;
      } else {
        final sp = Supplier.fromMap(rows.first);
        if (!await showEditSupplierDialog(context, sp)) return;
        newName = (await db.query('suppliers', columns: ['name'], where: 'id = ?', whereArgs: [widget.partyId]))
                .firstOrNull?['name'] as String? ??
            sp.name;
      }
      if (!mounted) return;
      setState(() => _name = newName);
      await _load(); // opening / limit / phone badla ho to card turant theek ho
    } catch (e) {
      _toast('Could not edit party: $e');
    }
  }

  /// Khata adjustment (bina cash): discount / credit note / supplier ki katoti / purana hisaab.
  Future<void> _adjust() async {
    if (!_requireAdmin()) return;
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    var reduce = true;
    final c = widget.isCustomer;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(Loc.t('Adjust balance (no cash)', 'بقایا ایڈجسٹ کریں (بغیر کیش)')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(
                Loc.t('Only the party account changes — no cash / bank entry.',
                    'صرف پارٹی کا کھاتہ بدلے گا — کوئی کیش / بینک اندراج نہیں۔'),
                style: const TextStyle(fontSize: 12.5),
              ),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(reduce ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                onTap: () => setD(() => reduce = true),
                title: Text(c
                    ? Loc.t('Reduce customer due (discount / credit note)', 'گاہک کا بقایا کم کریں (رعایت / کریڈٹ نوٹ)')
                    : Loc.t('Reduce what I owe supplier (claim / discount / credit note)',
                        'سپلائر کو دینا کم کریں (کلیم / رعایت / کریڈٹ نوٹ)')),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(!reduce ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                onTap: () => setD(() => reduce = false),
                title: Text(c
                    ? Loc.t('Increase customer due (old account / charge)', 'گاہک کا بقایا بڑھائیں (پرانا حساب / چارج)')
                    : Loc.t('Increase what I owe supplier (old account / charge)', 'سپلائر کو دینا بڑھائیں (پرانا حساب / چارج)')),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: Loc.t('Amount (Rs)', 'رقم (روپے)'), border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: InputDecoration(
                    labelText: Loc.t('Reason (e.g. expiry claim, discount)', 'وجہ (مثلاً ایکسپائری کلیم، رعایت)'),
                    border: const OutlineInputBorder()),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Save', 'محفوظ کریں'))),
          ],
        ),
      ),
    );
    final amount = double.tryParse(amountCtrl.text.trim()) ?? 0;
    final note = noteCtrl.text.trim();
    amountCtrl.dispose();
    noteCtrl.dispose();
    if (ok != true) return;
    if (!amount.isFinite || amount <= 0) {
      _toast(Loc.t('Enter an amount', 'رقم لکھیں'));
      return;
    }
    try {
      await PaymentRepository.instance.saveAdjustment(
        isCustomer: c,
        partyId: widget.partyId,
        amount: reduce ? amount : -amount,
        note: note.isEmpty ? Loc.t('Adjustment', 'ایڈجسٹمنٹ') : note,
      );
      _toast(Loc.t('Balance adjusted', 'بقایا ایڈجسٹ ہو گیا'));
      _load();
    } catch (e) {
      _toast('$e'.replaceFirst('Bad state: ', ''));
    }
  }

  Future<void> _payment({Payment? existing}) async {
    if (existing != null && !_requireAdmin()) return;
    if (existing != null && existing.method == adjustmentMethod) {
      _toast(Loc.t('An adjustment cannot be edited — delete it and add a new one.',
          'ایڈجسٹمنٹ میں ترمیم نہیں ہو سکتی — اسے حذف کر کے نئی بنائیں۔'));
      return;
    }
    final saved = await showPaymentDialog(context,
        isCustomer: widget.isCustomer,
        partyId: widget.partyId,
        partyName: _name,
        existing: existing,
        due: _stats != null ? (_stats!.closing > 0 ? _stats!.closing : 0) : widget.dueHint);
    if (saved) {
      _toast(existing != null
          ? Loc.t('Payment updated', 'ادائیگی اپ ڈیٹ ہو گئی')
          : Loc.t('Payment saved', 'ادائیگی محفوظ ہو گئی'));
      _load();
    }
  }

  Future<void> _deletePayment(Payment pay) async {
    if (!_requireAdmin()) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Delete Payment', 'ادائیگی ڈیلیٹ کریں')),
        content: Text(Loc.t("Delete this ${_rs(pay.amount)} payment? The party's balance will be adjusted back.",
            'کیا یہ ${_rs(pay.amount)} کی ادائیگی حذف کی جائے؟ پارٹی کا بیلنس واپس ایڈجسٹ ہو جائے گا۔')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Delete', 'حذف کریں'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await PaymentRepository.instance.delete(payment: pay, isCustomer: widget.isCustomer);
      _toast(Loc.t('Payment deleted', 'ادائیگی حذف ہو گئی'));
      _load();
    } catch (e) {
      _toast(e.toString());
    }
  }

  /// WhatsApp (seedha party ke number par) ya koi bhi doosri app — slip ka text [text] ke saath.
  Future<void> _sendSlip(String text, {SlipPdfData? pdf}) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.send, color: Color(0xFF25D366)),
            title: Text(Loc.t('Send on WhatsApp', 'واٹس ایپ پر بھیجیں')),
            subtitle: Text(_phone.trim().isEmpty ? Loc.t('Number will be asked', 'نمبر پوچھا جائے گا') : _phone),
            onTap: () => Navigator.pop(ctx, 'wa'),
          ),
          ListTile(
            leading: const Icon(Icons.share),
            title: Text(Loc.t('Share in another app', 'کسی اور ایپ میں شیئر کریں')),
            onTap: () => Navigator.pop(ctx, 'share'),
          ),
          if (pdf != null)
            ListTile(
              leading: const Icon(Icons.picture_as_pdf, color: Color(0xFFD64545)),
              title: Text(Loc.t('Share as PDF', 'پی ڈی ایف شیئر کریں')),
              onTap: () => Navigator.pop(ctx, 'pdf'),
            ),
        ]),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'wa') {
      await sendOnWhatsApp(context, phone: _phone, text: text);
      return;
    }
    if (choice == 'pdf' && pdf != null) {
      await shareSlip(context, pdf, fallbackText: text, whatsappPhone: _phone);
      return;
    }
    try {
      await Share.share(text);
    } catch (_) {
      // Share sheet na khule (jaise kuch iPad/desktop) to clipboard par wapas.
      await Clipboard.setData(ClipboardData(text: text));
      _toast(Loc.t('Copied — paste it in WhatsApp/SMS', 'کاپی ہو گیا — واٹس ایپ/ایس ایم ایس میں پیسٹ کریں'));
    }
  }

  Future<void> _copyReceipt(Payment pay) async {
    final shop = await loadShopHeader();
    final st = _stats;
    final text = buildPaymentSlipText(
      received: widget.isCustomer,
      shopName: shop.name,
      shopPhone: shop.phone,
      partyName: _name,
      amount: pay.amount,
      date: DateTime.fromMillisecondsSinceEpoch(pay.createdAt),
      method: pay.method,
      billRef: pay.billReference,
      note: pay.note,
      slipNo: pay.reference,
      balanceNow: st?.closing,
    );
    if (!mounted) return;
    await _sendSlip(
      text,
      pdf: paymentSlipData(
        received: widget.isCustomer,
        shopName: shop.name,
        shopPhone: shop.phone,
        partyName: _name,
        amount: pay.amount,
        date: DateTime.fromMillisecondsSinceEpoch(pay.createdAt),
        method: pay.method,
        billRef: pay.billReference,
        note: pay.note,
        slipNo: pay.reference,
        balanceNow: st?.closing,
      ),
    );
  }

  Future<void> _copyStatement() async {
    final st = _stats;
    if (st == null) return;
    final give = partyGive(st.closing);
    final sb = StringBuffer()
      ..writeln(_name)
      ..writeln(widget.isCustomer ? Loc.t('Customer Statement', 'کسٹمر سٹیٹمنٹ') : Loc.t('Supplier Statement', 'سپلائر سٹیٹمنٹ'))
      ..writeln('${Loc.t('Outstanding', 'بقایا')}: ${_rs(st.closing.abs())}'
          ' (${give ? Loc.t("You'll Give", 'آپ کو دینے ہیں') : Loc.t("You'll Get", 'آپ کو ملیں گے')})');
    if (widget.isCustomer && _loanKind.isNotEmpty && _loanOutstanding.abs() > 0.009) {
      sb.writeln('${_loanKind == 'amanat' ? Loc.t('Deposit Held', 'امانت جمع') : Loc.t('Loan Outstanding', 'قرض بقایا')}: ${_rs(_loanOutstanding.abs())}');
    }
    if (st.stuck != 0) {
      sb
        ..writeln('${Loc.t('Daily Payable', 'روزانہ واجب الادا')}: ${_rs(st.daily)}')
        ..writeln('${Loc.t('Stuck (Purana)', 'اسٹک (پرانا)')}: ${_rs(st.stuck)}');
    }
    sb.writeln('----------------------------');
    final oldestFirst = [..._entries]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    for (final e in oldestFirst) {
      sb.writeln(e.createdAt > 0
          ? '${_dateTimeFmt.format(DateTime.fromMillisecondsSinceEpoch(e.createdAt))}  \u2014  ${e.searchText}'
          : e.searchText);
    }
    final shop = await loadShopHeader();
    if (!mounted) return;
    final pdf = statementSlipData(
      isCustomer: widget.isCustomer,
      partyName: _name,
      closing: st.closing,
      youGive: give,
      shopName: shop.name,
      shopPhone: shop.phone,
      loanLabel: widget.isCustomer && _loanKind.isNotEmpty
          ? (_loanKind == 'amanat' ? 'Deposit Held' : 'Loan Outstanding')
          : '',
      loanOutstanding: _loanOutstanding,
      daily: st.daily,
      stuck: st.stuck,
      entries: [for (final e in _entries) SlipStatementEntry(e.createdAt, e.searchText)],
    );
    final asPdf = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.share),
            title: Text(Loc.t('Share as text', 'ٹیکسٹ شیئر کریں')),
            onTap: () => Navigator.pop(ctx, false),
          ),
          ListTile(
            leading: const Icon(Icons.picture_as_pdf, color: Color(0xFFD64545)),
            title: Text(Loc.t('Share as PDF', 'پی ڈی ایف شیئر کریں')),
            onTap: () => Navigator.pop(ctx, true),
          ),
        ]),
      ),
    );
    if (asPdf == null || !mounted) return;
    if (asPdf) {
      await shareSlip(context, pdf, fallbackText: sb.toString());
      return;
    }
    try {
      await Share.share(sb.toString());
    } catch (_) {
      // Share sheet na khule (jaise kuch iPad/desktop) to clipboard par wapas.
      await Clipboard.setData(ClipboardData(text: sb.toString()));
      _toast(Loc.t('Statement copied — paste it in WhatsApp/SMS', 'سٹیٹمنٹ کاپی ہو گئی — واٹس ایپ/ایس ایم ایس میں پیسٹ کریں'));
    }
  }

  /// closing > 0 customer = unhone dena hai; supplier closing > 0 = humein dena hai.
  bool partyGive(double closing) => widget.isCustomer ? closing < 0 : closing > 0;

  Future<void> _openBill(TxEntry e) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _BilledItemsDialog(
        isSale: e.sale != null,
        reference: e.sale?.invoice ?? e.purchase!.billNo,
        accent: _accent,
      ),
    );
    _load(); // Kotlin: dialog band hone par list dobara.
  }

  // ------------------------------------------------------------------- build

  static const _lightBlue = Color(0xFFE3F0FC);
  static const _actionBlue = Color(0xFF0A6FE0);
  static const _actionRed = Color(0xFFEE1B3B);

  BoxDecoration _cardDeco(AppPalette p) => BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.border),
      );

  String _rs2(double v) => 'Rs ${v.toStringAsFixed(2)}';

  String _shortDate(int ms) => DateFormat('dd MMM, yy').format(DateTime.fromMillisecondsSinceEpoch(ms));

  bool get _canAddBill => widget.isCustomer || Session.isAdmin;

  // ---- new actions -------------------------------------------------------

  Future<void> _editPhone() async {
    final ctrl = TextEditingController(text: _phone);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(Loc.t('Phone number', 'فون نمبر')),
        content: TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(hintText: '03001234567', suffixIcon: ContactPickButton(phone: ctrl))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
          TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: Text(Loc.t('Save', 'محفوظ کریں'))),
        ],
      ),
    );
    if (v == null) return;
    try {
      final ok = await _repo.updatePhone(isCustomer: widget.isCustomer, partyId: widget.partyId, phone: v);
      if (!mounted) return;
      if (ok) {
        setState(() => _phone = v);
        _toast(Loc.t('Phone updated', 'فون نمبر اپ ڈیٹ ہو گیا'));
      } else {
        _toast(Loc.t('Party not found', 'پارٹی نہیں ملی'));
      }
    } catch (e) {
      _toast('$e');
    }
  }

  /// Customer ne paisa dena ho aur phone maujood ho to WhatsApp reminder.
  bool get _canRemind => widget.isCustomer && _phone.trim().isNotEmpty && (_stats?.closing ?? 0) > 0.009;

  Future<void> _sendReminder() async {
    final st = _stats;
    if (st == null) return;
    final digits = whatsAppDigits(_phone);
    final msg = 'Assalam o Alaikum $_name, aapka Rs ${st.closing.round()} abhi baaki hai. '
        'Barah-e-karam jald ada karein. Shukriya!';
    try {
      final ok = await launchUrl(Uri.parse('https://wa.me/$digits?text=${Uri.encodeComponent(msg)}'),
          mode: LaunchMode.externalApplication);
      if (!ok) throw Exception('launch failed');
    } catch (_) {
      _toast('WhatsApp nahi khul saka. Installed hai?');
    }
  }

  Future<void> _addBill() async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => widget.isCustomer
            ? SaleScreen(initialCustomer: _name)
            : RoleGuard(allowed: const {'admin'}, child: PurchaseScreen(initialSupplier: _name))));
    if (mounted) _load();
  }

  Future<void> _printBill(TxEntry e) async {
    try {
      BillDoc? doc;
      if (e.sale != null) {
        final sale = e.sale!;
        final items = await SaleHistoryRepository.instance.itemsForInvoice(sale.invoice);
        doc = BillDoc(
          isPurchase: false,
          ref: sale.invoice,
          date: DateTime.fromMillisecondsSinceEpoch(sale.createdAt),
          partyName: _name,
          partyId: widget.partyId,
          partyPhone: _phone,
          items: [for (final i in items) BillItem(name: i.product, qty: i.qty, unit: i.unit, rate: i.unitPrice, amount: i.amount)],
          subtotal: sale.subtotal,
          discount: sale.discount,
          total: sale.total,
          paid: sale.paid,
          paymentMethod: sale.paymentMethod.isEmpty
              ? ''
              : sale.paymentMethod[0].toUpperCase() + sale.paymentMethod.substring(1),
        );
      } else if (e.purchase != null) {
        final pu = e.purchase!;
        final items = await PurchaseHistoryRepository.instance.itemsForBill(pu.billNo);
        final lines = await PurchaseHistoryRepository.instance.linesForBill(pu.billNo);
        doc = BillDoc(
          isPurchase: true,
          ref: pu.billNo,
          date: DateTime.fromMillisecondsSinceEpoch(pu.createdAt),
          partyName: _name,
          partyId: widget.partyId,
          partyPhone: _phone,
          items: [
            for (var i = 0; i < items.length; i++)
              BillItem(name: lines[i].name, qty: items[i].qty, unit: lines[i].unit, rate: items[i].unitCost, amount: items[i].amount),
          ],
          subtotal: pu.subtotal,
          discount: pu.discount,
          total: pu.total,
          paid: pu.paid,
        );
      }
      if (doc == null || !mounted) return;
      await BillPreviewScreen.open(context, doc);
    } catch (err) {
      _toast('$err');
    }
  }

  /// Sale ki poori slip share karo (Bill Preview jaisi). Kamyab na ho to false => purani chhoti slip.
  Future<bool> _shareSaleSlip(TxEntry e, ShopHeader shop) async {
    try {
      final sale = e.sale!;
      final items = await SaleHistoryRepository.instance.itemsForInvoice(sale.invoice);
      final date = DateTime.fromMillisecondsSinceEpoch(sale.createdAt);
      final footer = ((await UserRepository.instance.getSetting('receipt_footer')) ?? '').trim();
      var doc = BillDoc(
        isPurchase: false,
        ref: sale.invoice,
        date: date,
        shopName: shop.name,
        shopPhone: shop.phone,
        receiptFooter: footer,
        partyName: _name,
        partyId: widget.partyId,
        partyPhone: _phone,
        items: [for (final i in items) BillItem(name: i.product, qty: i.qty, unit: i.unit, rate: i.unitPrice, amount: i.amount)],
        subtotal: sale.subtotal,
        discount: sale.discount,
        total: sale.total,
        paid: sale.paid,
        paymentMethod: sale.paymentMethod.isEmpty
            ? ''
            : sale.paymentMethod[0].toUpperCase() + sale.paymentMethod.substring(1),
      );
      final laterLines = await LaterGoodsRepository.instance.billLines(sale.invoice);
      doc = doc.copyWith(later: [
        for (final l in laterLines)
          if (l.laterQty > 0) BillLater(name: l.name, qty: l.laterQty, unit: l.unit),
      ]);
      final before = await PartyRepository.instance
          .balanceBeforeBill(isCustomer: true, partyId: widget.partyId, billRef: sale.invoice, billDate: date);
      final net = before + doc.balance;
      if (!mounted) return true;
      await _sendSlip(
        whatsAppMono(doc.toText(netBalance: net)),
        pdf: billDocSlipData(doc, netBalance: net),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _shareBill(TxEntry e) async {
    final isSale = e.sale != null;
    final ref = e.sale?.invoice ?? e.purchase?.billNo ?? '';
    final paid = e.sale?.paid ?? e.purchase?.paid ?? 0.0;
    final due = e.status == 'returned' ? 0.0 : (e.amount - paid).clamp(0, double.infinity).toDouble();
    final shop = await loadShopHeader();
    // Customer ki sale: Bill Preview jaisi poori slip (items, Prev / Net Balance, shukriya).
    if (isSale && widget.isCustomer && e.status != 'returned') {
      if (await _shareSaleSlip(e, shop)) return;
    }
    final text = slipHeaderBlock(shopName: shop.name, shopPhone: shop.phone) +
        [
      _name,
      '${isSale ? Loc.t('Sale', 'سیل') : Loc.t('Purchase', 'خریداری')} $ref',
      '${Loc.t('Date', 'تاریخ')}: ${_dateFmt.format(DateTime.fromMillisecondsSinceEpoch(e.createdAt))}',
      '${Loc.t('Total', 'کل')}: ${_rs2(e.amount)}',
      '${Loc.t('Balance', 'بقایا')}: ${_rs2(due)}',
    ].join('\n');
    if (!mounted) return;
    await _sendSlip(
      text,
      pdf: purchaseSlipData(
        title: isSale ? 'SALE BILL' : 'PURCHASE BILL',
        supplier: _name,
        billNo: ref,
        total: e.amount,
        balance: due,
        date: DateTime.fromMillisecondsSinceEpoch(e.createdAt),
        shopName: shop.name,
        shopPhone: shop.phone,
      ),
    );
  }

  void _showPlusMenu() {
    final p = _p;
    Widget item(IconData icon, String label, VoidCallback onTap) => ListTile(
          leading: Icon(icon, color: p.textDark),
          title: Text(label, style: TextStyle(color: p.textDark, fontWeight: FontWeight.w600)),
          onTap: () {
            Navigator.pop(context);
            onTap();
          },
        );
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.cardWhite,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          if (_canAddBill)
            item(Icons.add_shopping_cart, widget.isCustomer ? Loc.t('Add Sale', 'سیل شامل کریں') : Loc.t('Add Purchase', 'خریداری شامل کریں'), _addBill),
          item(Icons.account_balance_wallet_outlined,
              widget.isCustomer ? Loc.t('Take Payment', 'ادائیگی وصول کریں') : Loc.t('Make Payment', 'ادائیگی کریں'), () => _payment()),
          if (Session.isAdmin)
            item(Icons.tune, Loc.t('Adjust balance (no cash)', 'بقایا ایڈجسٹ کریں (بغیر کیش)'), _adjust),
          item(Icons.description_outlined, Loc.t('Send Statement', 'سٹیٹمنٹ بھیجیں'), _copyStatement),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    if (_blocked) {
      return Scaffold(
        backgroundColor: p.bg,
        appBar: AppBar(backgroundColor: p.navy, foregroundColor: Colors.white),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Text(
              Loc.t('Only Admin/Manager can access this screen', 'صرف ایڈمن/منیجر اس اسکرین کو استعمال کر سکتا ہے'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: p.textDark),
            ),
          ),
        ),
      );
    }

    final dark = ThemeManager.isDark.value;
    final visible = filterTxEntries(_entries, _filter, _searchCtrl.text);
    return Scaffold(
      backgroundColor: dark ? p.bg : _lightBlue,
      appBar: AppBar(
        backgroundColor: p.cardWhite,
        foregroundColor: p.textDark,
        elevation: 0,
        scrolledUnderElevation: 1,
        title: Text(Loc.t('Party Details', 'پارٹی کی تفصیل'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 21)),
        actions: [
          IconButton(tooltip: Loc.t('Edit', 'ترمیم'), icon: const Icon(Icons.edit_outlined), onPressed: _editParty),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'statement') _copyStatement();
              if (v == 'phone') _editPhone();
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'statement', child: Text(Loc.t('Send Statement', 'سٹیٹمنٹ بھیجیں'))),
              PopupMenuItem(value: 'phone', child: Text(Loc.t('Edit Phone', 'فون نمبر بدلیں'))),
            ],
          ),
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _loading ? null : _bottomActions(p),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
                children: [
                  _headerCard(p),
                  // Baqi maal: is customer ka bill par likha lekin abhi na diya maal — bhoolna nahi.
                  if (_laterCount > 0) ...[
                    const SizedBox(height: 10),
                    Material(
                      color: p.flatAmberBg,
                      borderRadius: BorderRadius.circular(16),
                      child: ListTile(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        leading: Icon(Icons.inventory_2_outlined, color: p.flatAmberFg),
                        title: Text(
                          Loc.t('Goods to give: $_laterCount item(s)', 'باقی مال دینا ہے: $_laterCount آئٹم'),
                          style: TextStyle(fontWeight: FontWeight.w800, color: p.flatAmberFg),
                        ),
                        subtitle: Text(Loc.t('On the bill, not given yet', 'بل پر ہے، ابھی نہیں دیا'),
                            style: TextStyle(color: p.flatAmberFg)),
                        trailing: Icon(Icons.chevron_right, color: p.flatAmberFg),
                        onTap: () async {
                          await Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => LaterGoodsScreen(customerId: widget.partyId, customerName: _name)));
                          _load();
                        },
                      ),
                    ),
                  ],
                  if (_hasForWhom) ...[
                    const SizedBox(height: 10),
                    Material(
                      color: p.cardWhite,
                      borderRadius: BorderRadius.circular(16),
                      child: ListTile(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.border)),
                        leading: Icon(Icons.groups_outlined, color: p.navyInk),
                        title: Text(Loc.t('Account by name', 'نام وار حساب'), style: const TextStyle(fontWeight: FontWeight.w800)),
                        subtitle: Text(Loc.t('Whose goods, who paid, who is left', 'کس کا مال، کس نے دیا، کون باقی')),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          await Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => ForWhomScreen(customerId: widget.partyId, customerName: _name, phone: _phone)));
                          _load();
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (_stats != null) ...[
                    _summaryCard(p, _stats!),
                  ],
                  const SizedBox(height: 2),
                  _searchBox(p),
                  const SizedBox(height: 10),
                  _chips(p),
                  const SizedBox(height: 12),
                  if (visible.isEmpty)
                    _placeholder(
                      p,
                      _entries.isEmpty
                          ? Loc.t('No transactions yet', 'ابھی تک کوئی لین دین نہیں ہے')
                          : Loc.t('No matching transactions', 'کوئی مماثل لین دین نہیں'),
                    )
                  else
                    for (final e in visible) _txCard(p, e),
                ],
              ),
            ),
    );
  }

  Widget _bottomActions(AppPalette p) {
    Widget pill(String label, Color color, VoidCallback onTap) => Expanded(
          child: SizedBox(
            height: 52,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: color,
                foregroundColor: Colors.white,
                elevation: 4,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
              ),
              onPressed: onTap,
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(children: [
        pill(widget.isCustomer ? Loc.t('Take Payment', 'ادائیگی لیں') : Loc.t('Make Payment', 'ادائیگی کریں'), _actionBlue, () => _payment()),
        const SizedBox(width: 10),
        Material(
          color: Colors.white,
          shape: const CircleBorder(side: BorderSide(color: _actionBlue, width: 2)),
          elevation: 4,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: _showPlusMenu,
            child: const SizedBox(width: 52, height: 52, child: Icon(Icons.add, color: _actionBlue, size: 32)),
          ),
        ),
        if (_canAddBill) ...[
          const SizedBox(width: 10),
          pill(widget.isCustomer ? Loc.t('Add Sale', 'سیل شامل کریں') : Loc.t('Add Purchase', 'خریداری شامل کریں'), _actionRed, _addBill),
        ],
      ]),
    );
  }

  Widget _headerCard(AppPalette p) {
    final st = _stats;
    final give = st != null && partyGive(st.closing);
    final color = give ? p.red : p.flatTealFg;
    final amount = st == null ? 0.0 : st.closing.abs();
    final noPhone = _phone.trim().isEmpty;
    final remindColor = _canRemind ? _actionBlue : p.textMuted.withValues(alpha: 0.6);
    return Container(
      decoration: _cardDeco(p),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            PartyAvatar(
              isCustomer: widget.isCustomer,
              partyId: widget.partyId,
              name: _name,
              radius: 26,
              onTap: () => showPartyPhotoSheet(context, isCustomer: widget.isCustomer, partyId: widget.partyId),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, color: p.textDark)),
                const SizedBox(height: 6),
                InkWell(
                  onTap: _editPhone,
                  child: Text(noPhone ? Loc.t('Add Phone', 'فون شامل کریں') : _phone,
                      style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: _actionBlue)),
                ),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.13), shape: BoxShape.circle),
                  child: Icon(give ? Icons.north_east : Icons.south_west, size: 15, color: color),
                ),
                const SizedBox(width: 8),
                Text('${give ? Loc.t('Payable', 'قابل ادائیگی') : Loc.t('Receivable', 'قابل وصولی')}: ${_rs2(amount)}',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: color)),
              ]),
              if (widget.isCustomer) ...[
                const SizedBox(height: 8),
                Text(
                  (st != null && st.creditLimit > 0)
                      ? '${Loc.t('Credit Limit', 'کریڈٹ حد')}: ${_rs(st.creditLimit)}'
                      : Loc.t('No Credit Limit Set', 'کریڈٹ حد مقرر نہیں'),
                  style: TextStyle(fontSize: 14.5, color: p.textDark),
                ),
              ],
            ]),
          ]),
        ),
        Container(
          color: const Color(0xFFF3F6F8).withValues(alpha: ThemeManager.isDark.value ? 0.06 : 1),
          child: IntrinsicHeight(
            child: Row(children: [
              Expanded(
                child: InkWell(
                  onTap: _canRemind ? _sendReminder : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(Icons.notifications_active_outlined, size: 24, color: remindColor),
                      const SizedBox(width: 10),
                      Text(Loc.t('Send Reminder', 'یاد دہانی'),
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: remindColor)),
                    ]),
                  ),
                ),
              ),
              VerticalDivider(width: 1, thickness: 1, indent: 12, endIndent: 12, color: p.border),
              Expanded(
                child: InkWell(
                  onTap: _copyStatement,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: _StatementLabel(),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _searchBox(AppPalette p) => Container(
        padding: const EdgeInsets.only(left: 14, right: 10),
        decoration: BoxDecoration(color: p.cardWhite, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.border)),
        child: Row(children: [
          const Icon(Icons.search, color: _actionBlue, size: 28),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontSize: 17),
              decoration: InputDecoration(
                border: InputBorder.none,
                hintText: Loc.t('Search Transactions', 'لین دین تلاش کریں'),
                hintStyle: TextStyle(color: p.textMuted),
              ),
            ),
          ),
          const SizedBox(width: 4),
        ]),
      );

  Widget _placeholder(AppPalette p, String text) => Container(
        padding: const EdgeInsets.all(28),
        decoration: _cardDeco(p),
        child: Center(child: Text(text, style: TextStyle(color: p.textMuted, fontSize: 13.5))),
      );

  Widget _col(AppPalette p, String label, String value, {Color? valueColor}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 16, color: p.textMuted)),
          const SizedBox(height: 4),
          Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500, color: valueColor ?? p.textDark)),
        ],
      );

  Widget _iconBtn(AppPalette p, IconData icon, VoidCallback onTap) => InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.all(8), child: Icon(icon, size: 26, color: p.textMuted)),
      );

  /// Amanat / Loan ki ledger row: sirf history (na print / share, na edit) — edit / delete Amanat / Loan screen se.
  Widget _loanCard(AppPalette p, TxEntry e) {
    final r = e.loan!;
    final raises = r.balanceEffect > 0;
    final color = raises ? p.red : p.flatTealFg;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: color, width: 4)),
        boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 6, offset: Offset(0, 2))],
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text(_loanLabel(r),
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: p.textDark))),
          if (r.date > 0) Text(_shortDate(r.date), style: TextStyle(fontSize: 15.5, color: p.textMuted)),
        ]),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          _col(p, Loc.t('Amount', 'رقم'), _rs2(r.amount.abs())),
          const SizedBox(width: 44),
          _col(p, Loc.t('Effect on balance', 'بیلنس پر اثر'),
              raises ? Loc.t('Adds to balance', 'بیلنس میں اضافہ') : Loc.t('Reduces balance', 'بیلنس میں کمی'),
              valueColor: color),
        ]),
        if (r.note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(r.note, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
          ),
      ]),
    );
  }

  Widget _txCard(AppPalette p, TxEntry e) {
    if (e.isLoan) return _loanCard(p, e);
    final isPay = e.isPayment;
    final pay = e.payment;
    final returned = e.status == 'returned';
    final String title;
    if (isPay && pay!.method == adjustmentMethod) {
      title = _adjTitle(pay);
    } else if (isPay) {
      title = widget.isCustomer ? Loc.t('Payment Received', 'ادائیگی وصول ہوئی') : Loc.t('Payment Made', 'ادائیگی ہوئی');
    } else {
      title = (e.sale != null ? Loc.t('Sale', 'سیل') : Loc.t('Purchase', 'خریداری')) +
          (returned ? '  \u2022  ${Loc.t('Returned', 'واپس')}' : '');
    }
    final paid = e.sale?.paid ?? e.purchase?.paid ?? 0.0;
    final due = returned ? 0.0 : (e.amount - paid).clamp(0, double.infinity).toDouble();
    final extra = isPay
        ? [if (pay!.note.isNotEmpty) pay.note, if (pay.billReference.isNotEmpty) '${Loc.t('Against', 'برائے')} ${pay.billReference}'].join('  \u2022  ')
        : '';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 6, offset: Offset(0, 2))],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: isPay ? null : () => _openBill(e),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(children: [
                Expanded(
                    child: Text(title,
                        style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: returned ? p.red : p.textDark))),
                Text(_shortDate(e.createdAt), style: TextStyle(fontSize: 15.5, color: p.textMuted)),
              ]),
            ),
            const SizedBox(height: 16),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              _col(p, isPay ? Loc.t('Amount', 'رقم') : Loc.t('Total', 'کل'), _rs2(e.amount)),
              const SizedBox(width: 44),
              if (isPay)
                _col(p, Loc.t('Method', 'ذریعہ'), pay!.method.toUpperCase())
              else
                _col(p, Loc.t('Balance', 'بقایا'), _rs2(due), valueColor: due > 0.009 ? p.red : null),
              const Spacer(),
              if (!isPay) _iconBtn(p, Icons.print_outlined, () => _printBill(e)),
              _iconBtn(p, Icons.share_outlined, () => isPay ? _copyReceipt(pay!) : _shareBill(e)),
              _moreMenu(p, e),
            ]),
            if (extra.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 6),
                child: Text(extra, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _moreMenu(AppPalette p, TxEntry e) {
    if (e.isPayment && !Session.isAdmin) return const SizedBox(width: 8);
    return PopupMenuButton<String>(
      icon: Icon(Icons.more_vert, size: 26, color: p.textMuted),
      onSelected: (v) {
        if (v == 'items') _openBill(e);
        if (v == 'edit') _payment(existing: e.payment);
        if (v == 'delete') _deletePayment(e.payment!);
      },
      itemBuilder: (_) => [
        if (!e.isPayment) PopupMenuItem(value: 'items', child: Text(Loc.t('View Items', 'آئٹمز دیکھیں'))),
        if (e.isPayment) PopupMenuItem(value: 'edit', child: Text(Loc.t('Edit', 'ترمیم'))),
        if (e.isPayment) PopupMenuItem(value: 'delete', child: Text(Loc.t('Delete', 'حذف'))),
      ],
    );
  }

  Widget _chips(AppPalette p) {
    Widget chip(String label, TxFilter mode) {
      final active = _filter == mode;
      return Padding(
        padding: const EdgeInsets.only(right: 10),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => setState(() => _filter = mode),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: active ? _accent : p.border.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Text(label,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: active ? Colors.white : p.textMuted)),
          ),
        ),
      );
    }

    return Row(children: [
      chip(Loc.t('All', 'سب'), TxFilter.all),
      chip(Loc.t('Bills', 'بل'), TxFilter.bills),
      chip(Loc.t('Payments', 'ادائیگیاں'), TxFilter.payments),
      if (_hasLoanRows) chip(_loanChipLabel, TxFilter.loan),
    ]);
  }

  /// Ek hi card: (stuck ho to) Daily/Stuck/Total Payable, phir Total Sales/Paid/Overdue/Credit Limit/Last Sale.
  Widget _summaryCard(AppPalette p, PartyTxStats st) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
        decoration: _cardDeco(p),
        child: Column(children: [
          if (st.stuck != 0) ...[
            _stuckCard(p, st),
            Divider(color: p.border, height: 18),
          ],
          _statsCard(p, st),
        ]),
      );

  Widget _stuckCard(AppPalette p, PartyTxStats st) {
    Widget line(String label, double v, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(
                child: Text(label,
                    style: TextStyle(
                        fontSize: bold ? 13 : 12,
                        fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                        color: bold ? p.textDark : p.textMuted))),
            Text(_rs(v),
                style: TextStyle(
                    fontSize: bold ? 13 : 12, fontWeight: bold ? FontWeight.bold : FontWeight.normal, color: p.textDark)),
          ]),
        );
    return Column(children: [
      line(Loc.t('Daily Payable', 'روزانہ واجب الادا'), st.daily),
      line(Loc.t('Stuck (Purana)', 'اسٹک (پرانا)'), st.stuck),
      Divider(color: p.border, height: 10),
      line(Loc.t('Total Payable', 'کل واجب الادا'), st.daily + st.stuck, bold: true),
    ]);
  }

  Widget _statsCard(AppPalette p, PartyTxStats st) {
    Widget tile(String label, String value, Color valueColor) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: TextStyle(fontSize: 11, color: p.textMuted)),
              const SizedBox(height: 3),
              Text(value, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: valueColor)),
            ]),
          ),
        );
    final credit = widget.isCustomer
        ? (st.creditLimit > 0 ? _rs(st.creditLimit) : Loc.t('No Limit', 'کوئی حد نہیں'))
        : '-';
    final last = (st.lastActivityAt != null && st.lastActivityAt! > 0)
        ? _dateFmt.format(DateTime.fromMillisecondsSinceEpoch(st.lastActivityAt!))
        : Loc.t('No activity yet', 'ابھی تک کوئی سرگرمی نہیں');
    return Column(children: [
        Row(children: [
          tile(widget.isCustomer ? Loc.t('Total Sales', 'کل سیلز') : Loc.t('Total Purchases', 'کل خریداری'),
              _rs(st.totalAmount), _accent),
          tile(Loc.t('Total Paid', 'کل ادا شدہ'), _rs(st.totalPaid), p.flatTealFg),
        ]),
        Row(children: [
          tile(Loc.t('Overdue', 'واجب الادا'), _rs(st.overdue), st.overdue > 0 ? p.red : p.textDark),
          tile(Loc.t('Credit Limit', 'کریڈٹ حد'), credit, p.textDark),
        ]),
        if (widget.isCustomer && _loanKind.isNotEmpty && (_loanOutstanding.abs() > 0.009 || _hasLoanRows))
          Row(children: [
            tile(
                _loanKind == 'amanat' ? Loc.t('Deposit Held', 'امانت جمع') : Loc.t('Loan Outstanding', 'قرض بقایا'),
                _rs(_loanOutstanding.abs()),
                _loanOutstanding > 0.009 ? p.red : p.textDark),
          ]),
        Row(children: [
          tile(widget.isCustomer ? Loc.t('Last Sale', 'آخری سیل') : Loc.t('Last Purchase', 'آخری خریداری'), last,
              p.textDark),
        ]),
    ]);
  }

}

class _StatementLabel extends StatelessWidget {
  const _StatementLabel();

  @override
  Widget build(BuildContext context) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.assignment_outlined, size: 24, color: Color(0xFF0A6FE0)),
        const SizedBox(width: 10),
        Text(Loc.t('Send Statement', 'سٹیٹمنٹ بھیجیں'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: Color(0xFF0A6FE0))),
      ]);
}

// ===========================================================================
// Billed Items dialog (Kotlin showBilledItemsDialog)
// ===========================================================================

class _BilledItemsDialog extends StatefulWidget {
  final bool isSale;
  final String reference; // invoice / billNo
  final Color accent;
  const _BilledItemsDialog({required this.isSale, required this.reference, required this.accent});

  @override
  State<_BilledItemsDialog> createState() => _BilledItemsDialogState();
}

class _BilledItemsDialogState extends State<_BilledItemsDialog> {
  final _repo = PartyTransactionRepository.instance;
  bool _loading = true;
  Sale? _sale;
  Purchase? _purchase;
  List<SaleItem> _saleItems = const [];
  List<PurchaseItem> _purchaseItems = const [];
  Map<String, String> _names = const {};

  AppPalette get _p => ThemeManager.palette;
  String _rs(double v) => rsText(v);

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  /// Bill khud delete ho gayi (aakhri line gayi) => dialog band.
  Future<void> _reload() async {
    if (widget.isSale) {
      final s = await _repo.findSale(widget.reference);
      if (s == null) {
        _close();
        return;
      }
      final items = await _repo.saleItems(widget.reference);
      if (!mounted) return;
      setState(() {
        _sale = s;
        _saleItems = items;
        _loading = false;
      });
    } else {
      final b = await _repo.findPurchase(widget.reference);
      if (b == null) {
        _close();
        return;
      }
      final items = await _repo.purchaseItems(widget.reference);
      final names = await _repo.productNames(items.map((i) => i.barcode));
      if (!mounted) return;
      setState(() {
        _purchase = b;
        _purchaseItems = items;
        _names = names;
        _loading = false;
      });
    }
  }

  void _close() {
    if (mounted) Navigator.of(context).pop();
  }

  Future<(double, double)?> _qtyRateDialog(String title, double qty, double rate) async {
    final qCtrl = TextEditingController(text: formatQty(qty));
    final rCtrl = TextEditingController(text: formatQty(rate));
    return showDialog<(double, double)>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: qCtrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: Loc.t('Quantity', 'مقدار')),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: rCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: Loc.t('Rate', 'ریٹ')),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
          TextButton(
            onPressed: () {
              final q = double.tryParse(qCtrl.text.trim());
              final r = double.tryParse(rCtrl.text.trim());
              if (q == null || q <= 0 || r == null || r < 0) {
                _toast(Loc.t('Enter a valid qty and rate', 'درست مقدار اور ریٹ درج کریں'));
                return;
              }
              Navigator.pop(ctx, (q, r));
            },
            child: Text(Loc.t('Save', 'محفوظ کریں')),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirmDelete(String name) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(Loc.t('Delete Item', 'آئٹم ڈیلیٹ کریں')),
          content: Text(name),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ کریں'))),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Delete', 'ڈیلیٹ کریں'))),
          ],
        ),
      ) ==
      true;

  /// Har write ke baad dobara load; error par Kotlin jaisa toast.
  Future<void> _run(Future<void> Function() action, {required String failPrefix}) async {
    try {
      await action();
      await _reload();
    } on InsufficientStockException catch (e) {
      _toast(e.message);
    } catch (e) {
      _toast('$failPrefix: $e');
    }
  }

  Future<void> _editSale(SaleItem it) async {
    if (!Session.isAdmin) return _toast(Loc.t('Only Admin can do this action', 'صرف ایڈمن یہ عمل کر سکتا ہے'));
    final r = await _qtyRateDialog(it.product, it.qty, it.unitPrice);
    if (r == null) return;
    await _run(() => _repo.editSaleItem(item: it, newQty: r.$1, newRate: r.$2), failPrefix: 'Could not update item');
  }

  Future<void> _deleteSale(SaleItem it) async {
    if (!Session.isAdmin) return _toast(Loc.t('Only Admin can do this action', 'صرف ایڈمن یہ عمل کر سکتا ہے'));
    if (!await _confirmDelete(it.product)) return;
    await _run(() async {
      final whole = await _repo.deleteSaleItem(it);
      if (whole) _toast(Loc.t('Sale deleted', 'سیل ڈیلیٹ ہو گئی'));
    }, failPrefix: 'Could not delete item');
  }

  Future<void> _editPurchase(PurchaseItem it) async {
    if (!Session.isAdmin) return _toast(Loc.t('Only Admin can do this action', 'صرف ایڈمن یہ عمل کر سکتا ہے'));
    final r = await _qtyRateDialog(_names[it.barcode] ?? it.barcode, it.qty, it.unitCost);
    if (r == null) return;
    await _run(() => _repo.editPurchaseItem(item: it, newQty: r.$1, newRate: r.$2), failPrefix: 'Could not update item');
  }

  Future<void> _deletePurchase(PurchaseItem it) async {
    if (!Session.isAdmin) return _toast(Loc.t('Only Admin can do this action', 'صرف ایڈمن یہ عمل کر سکتا ہے'));
    if (!await _confirmDelete(_names[it.barcode] ?? it.barcode)) return;
    await _run(() async {
      bool whole;
      try {
        whole = await _repo.deletePurchaseItem(it);
      } on InsufficientStockException {
        if (!mounted) return;
        final force = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Stock kam hai'),
            content: const Text('Is item ka stock is purchase ke baad kam ho chuka hai. Phir bhi delete karen? '
                'Stock 0 tak kam hoga (minus nahi), cost wahi rahegi. Baad mein Stock Movement / Adjustment se check kar len.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('DELETE ANYWAY')),
            ],
          ),
        );
        if (force != true) return;
        whole = await _repo.deletePurchaseItem(it, force: true);
      }
      if (whole) _toast(Loc.t('Purchase deleted', 'خریداری ڈیلیٹ ہو گئی'));
    }, failPrefix: 'Could not delete item');
  }

  Widget _itemRow(String name, double qty, double amount, VoidCallback? onEdit, VoidCallback? onDelete) {
    final p = _p;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.textDark)),
            Text('${Loc.t('Qty', 'مقدار')}: ${formatQty(qty)}', style: TextStyle(fontSize: 12, color: p.textMuted)),
          ]),
        ),
        Text(_rs(amount), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: widget.accent)),
        if (onEdit != null)
          IconButton(visualDensity: VisualDensity.compact, icon: Icon(Icons.edit_outlined, size: 18, color: p.textDark), onPressed: onEdit),
        if (onDelete != null)
          IconButton(visualDensity: VisualDensity.compact, icon: Icon(Icons.delete_outline, size: 18, color: p.red), onPressed: onDelete),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final fmt = DateFormat('dd MMM yyyy, hh:mm a');
    final createdAt = _sale?.createdAt ?? _purchase?.createdAt ?? DateTime.now().millisecondsSinceEpoch;
    final status = _sale?.status ?? _purchase?.status ?? 'active';
    final total = _sale?.total ?? _purchase?.total ?? 0.0;
    final count = widget.isSale ? _saleItems.length : _purchaseItems.length;
    // Returned bill ke items edit/delete nahi (stock/balance pehle hi wapas ho chuka hota hai).
    final admin = Session.isAdmin && status != 'returned';

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 4),
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          widget.isSale
              ? Loc.t('Billed Items \u2014 Sale', 'بل شدہ آئٹمز \u2014 سیل')
              : Loc.t('Billed Items \u2014 Purchase', 'بل شدہ آئٹمز \u2014 خریداری'),
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: p.textDark),
        ),
        const SizedBox(height: 4),
        Text(
          fmt.format(DateTime.fromMillisecondsSinceEpoch(createdAt)) +
              (status == 'returned' ? '  \u2022  ${Loc.t('Returned', 'واپس')}' : ''),
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.normal, color: status == 'returned' ? p.red : p.textMuted),
        ),
      ]),
      content: SizedBox(
        width: double.maxFinite,
        child: _loading
            ? const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()))
            : count == 0
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(Loc.t('No items found', 'کوئی آئٹم نہیں ملا'), style: TextStyle(color: p.textMuted)),
                  )
                : SingleChildScrollView(
                    child: Column(children: [
                      if (widget.isSale)
                        for (final it in _saleItems)
                          _itemRow(it.product, it.qty, it.amount, admin ? () => _editSale(it) : null,
                              admin ? () => _deleteSale(it) : null)
                      else
                        for (final it in _purchaseItems)
                          _itemRow(_names[it.barcode] ?? it.barcode, it.qty, it.amount,
                              admin ? () => _editPurchase(it) : null, admin ? () => _deletePurchase(it) : null),
                      Divider(color: p.border, height: 18),
                      Row(children: [
                        Expanded(
                            child: Text(Loc.t('Total', 'کل'),
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: p.textDark))),
                        Text(_rs(total), style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: widget.accent)),
                      ]),
                    ]),
                  ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(Loc.t('Close', 'بند کریں')))],
    );
  }
}
