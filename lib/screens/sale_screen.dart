import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../db/bill_cost_repair_repository.dart' show isSuspiciousLineCost;
import '../db/cost_check_repository.dart';
import '../db/customer_repository.dart';
import '../db/party_repository.dart' show PartyRepository;
import '../db/for_whom_repository.dart';
import '../db/payment_repository.dart';
import '../db/party_dashboard_repository.dart';
import '../db/product_repository.dart';
import '../db/sale_repository.dart';
import '../utils/bill_text.dart';
import '../db/user_repository.dart';
import 'sale_history_screen.dart';
import 'payments_screen.dart' show showPaymentDialog;
import '../models/party.dart';
import '../models/product.dart';
import '../models/sale.dart';
import '../models/sub_accounts.dart';
import '../services/sale_draft.dart';
import '../services/sale_hold_recall.dart';
import '../services/credit_override_policy.dart';
import '../services/credit_risk.dart' show CreditRisk, loadCreditRiskByName;
import '../desktop/desktop_back_button.dart';
import '../desktop/desktop_prefs.dart';
import '../services/session.dart';
import '../utils/bill_doc.dart';
import 'bill_preview_screen.dart';
import '../utils/discount_calculator.dart';
import '../utils/due_days.dart';
import '../utils/input_validation.dart';
import '../utils/loc.dart';
import '../utils/sale_cart.dart';
import '../utils/split_payment.dart';
import '../utils/stock_touch_policy.dart';
import '../utils/stock_policy.dart';
import '../utils/rate_mode.dart';
import '../widgets/autocomplete_options.dart';
import '../widgets/held_bills_dialog.dart';
import '../widgets/premium_widgets.dart';
import '../widgets/role_guard.dart';
import 'sale_quick_sale.dart';
import '../theme/theme_manager.dart';
import '../db/unit_cost.dart';
import '../widgets/contact_pick_button.dart';
import '../services/barcode_scan.dart';
import '../utils/barcode_match.dart';

part 'sale_screen_dialogs.dart';
part 'sale_screen_ui.dart';

class SaleScreen extends StatefulWidget {
  /// null = new sale. An invoice number re-opens that SAVED bill for
  /// edit / return / delete — admin only (Session role is checked again in
  /// SaleRepository, this is just the UI side).
  final String? editInvoice;

  /// Dashboard "Quick Sale" tile (Kotlin EXTRA_OPEN_QUICK_SALE): screen khulte hi Quick Sale dialog.
  /// Sirf naye sale par (edit mode mein ignore).
  final bool openQuickSale;

  /// Party screen ke "Add Sale" se: customer ka naam pehle se bhara hua (sirf naye sale par).
  final String? initialCustomer;

  const SaleScreen({super.key, this.editInvoice, this.openQuickSale = false, this.initialCustomer});

  @override
  State<SaleScreen> createState() => _SaleScreenState();
}

class _SaleScreenState extends State<SaleScreen> with WidgetsBindingObserver {
  /// Part files (extensions) ke liye: `setState` @protected hai, extension seedha nahi bula sakta.
  void _set(VoidCallback fn) => setState(fn);

  final _customerCtrl = TextEditingController();
  // "Kis ke liye": customer kisi aur ke naam par le ja raha hai (jaise cook — "Ahmed Shadi").
  final _forWhomCtrl = TextEditingController();
  List<String> _forWhomNames = const [];
  List<PartyRow> _partyRows = const []; // customers ka live baqaya ("Payment lein" button ke liye)
  final _customerFocus = FocusNode();
  final _itemCtrl = TextEditingController();
  final _itemFocus = FocusNode();
  final _qtyCtrl = TextEditingController();
  final _qtyFocus = FocusNode();
  final _priceFocus = FocusNode();
  final _discountFocus = FocusNode();
  final _paidFocus = FocusNode();
  final _priceCtrl = TextEditingController();
  final _discountCtrl = TextEditingController();
  final _paidCtrl = TextEditingController();
  /// Udhaar bill par payment ki date (din ki shuruaat, millis). 0 = set nahi.
  int _dueDateMillis = 0;
  int _shopDueDays = kFallbackDueDays; // dukaan ki default udhaar muddat (Settings), customer ki apni na ho tab

  DateTime _saleDate = DateTime.now();
  bool _isWholesale = false;
  bool _isShopkeeper = false;
  RateMode get _rateMode => _isShopkeeper ? RateMode.shopkeeper : (_isWholesale ? RateMode.wholesale : RateMode.retail);
  Product? _pickedProduct;
  String _selectedUnit = '';

  /// Rate per PRIMARY unit of what the cashier last typed — switching the
  /// unit re-converts their own rate. Reset when a product is picked or the
  /// sale type changes. Mirrors `lastMainPrice` in SaleActivity.kt.
  double _lastMainPrice = 0.0;

  final List<SaleLine> _lines = [];
  bool _saving = false;
  // Synchronous re-entry guard: _saving only turns true AFTER the duplicate-check query, so a quick
  // double tap / F9 + click could start two saves. Set before the first await.
  bool _saveEntered = false;
  // Bill se zyada paisa (customer): true = purane khate mein jama, false = wapas diya (change). null = poocha nahi.
  bool? _extraToAccount;
  final _scrollCtrl = ScrollController();

  /// "Rs" mode: the Quantity box holds a rupee amount and the quantity is
  /// worked out from the rate (SaleActivity.qtyIsAmountMode).
  bool _qtyIsAmountMode = false;

  /// Index of the billed line being corrected in place, or null when adding.
  int? _editingIndex;

  /// Set when the price box was filled with THIS customer's usual rate.
  String? _customerRateName;
  // Purana customer rate kyun nahi laga (item ka rate badla / cost se kam) — koi raqam nahi, har role ke liye mehfooz.
  String? _customerRateSkipNote;

  // Draft autosave (new sales only).
  Timer? _draftTimer;
  // True until the saved draft (if any) has been restored — autosaving before
  // that would overwrite it with an empty bill.
  bool _suppressDraft = true;
  bool _draftRestored = false;

  // Saved-sale edit mode.
  bool get _isEdit => widget.editInvoice != null;
  Sale? _originalSale;
  String _paymentMethod = 'Cash';

  /// Split Payment rows (method, amount). Empty = single method, using
  /// [_paymentMethod] + the Paid Amount box. While non-empty the rows are the
  /// source of truth and the Paid box is locked to their sum.
  List<PayEntry> _splitPayments = [];

  /// barcode -> smallest units the ORIGINAL bill already took out of stock.
  /// Added back to "available" while editing so raising a qty isn't rejected.
  final Map<String, double> _originalSmallestByBarcode = {};

  List<Product> _products = const [];
  List<Customer> _customers = const [];
  StreamSubscription<List<Product>>? _productSub;
  StreamSubscription<List<Customer>>? _customerSub;

  @override
  void initState() {
    super.initState();
    StockPolicy.load();
    _loadShopDueDays();
    WidgetsBinding.instance.addObserver(this);
    // Kotlin jaisa: qty / rate / discount / paid par focus aate hi purani value select.
    _selectAllOnFocus(_qtyFocus, _qtyCtrl);
    _selectAllOnFocus(_priceFocus, _priceCtrl);
    _selectAllOnFocus(_discountFocus, _discountCtrl);
    _selectAllOnFocus(_paidFocus, _paidCtrl);
    for (final f in [_itemFocus, _qtyFocus, _priceFocus]) {
      f.addListener(() {
        if (f.hasFocus) _revealItemEntry();
      });
    }
    _customerFocus.addListener(() {
      // Customer likhna shuru: card upar, taake Add Item bhi nazar aaye.
      if (_customerFocus.hasFocus) _revealCustomerAndItem();
      // Customer picked/typed AFTER the item: re-check their usual rate.
      if (!_customerFocus.hasFocus) _suggestCustomerRate();
    });
    _load().then((_) {
      final c = widget.initialCustomer;
      if (!mounted || _isEdit || c == null || c.trim().isEmpty) return;
      setState(() => _customerCtrl.text = c.trim());
    });
    // Sale shuru hote hi cursor Customer Name par (khali = walk-in; Enter se aage).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isEdit || widget.openQuickSale) return;
      if (widget.initialCustomer != null && widget.initialCustomer!.trim().isNotEmpty) {
        _itemFocus.requestFocus();
      } else {
        _customerFocus.requestFocus();
      }
    });
  }

  void _selectAllOnFocus(FocusNode f, TextEditingController c) {
    f.addListener(() {
      if (!f.hasFocus || c.text.isEmpty) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (f.hasFocus) c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
      });
    });
  }

  final GlobalKey _saleTypeKey = GlobalKey();
  final GlobalKey _itemEntryKey = GlobalKey();
  final GlobalKey _customerCardKey = GlobalKey();

  /// Customer likhte waqt / chunne ke baad: Customer card screen ke top par — neeche Sale Type aur
  /// Add Item poore nazar aayen (pehle keyboard Add Item ko chhupa deta tha). Keyboard ke baad dobara.
  void _revealCustomerAndItem() {
    for (final ms in const [80, 380]) {
      Future.delayed(Duration(milliseconds: ms), () {
        if (!mounted) return;
        // Is beech user item / qty par chala gaya to wahan ka apna scroll chale.
        if (_itemFocus.hasFocus || _qtyFocus.hasFocus || _priceFocus.hasFocus) return;
        final ctx = _customerCardKey.currentContext;
        if (ctx == null) return;
        final box = ctx.findRenderObject();
        if (box is! RenderBox || !box.hasSize || Scrollable.maybeOf(ctx) == null) return;
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          alignment: 0.0,
          alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
        );
      });
    }
  }

  /// Item / Qty / Rate par focus aate hi Add Item card khud scroll ho kar poora dikhe (rate bhi nazar aaye
  /// aur edit ho sake), keyboard ke upar. Keyboard aur card ka size badalne mein waqt lagta hai, is liye
  /// do dafa (jaldi, aur keyboard ke baad) koshish hoti hai. Card screen se bada ho (phone) to uska upar wala hissa dikhta hai.
  void _revealItemEntry() {
    // 750ms: tablet par keyboard der se poora khulta hai — us ke baad bhi ek dafa.
    for (final ms in const [80, 380, 750]) {
      Future.delayed(Duration(milliseconds: ms), () {
        if (!mounted) return;
        if (!(_itemFocus.hasFocus || _qtyFocus.hasFocus || _priceFocus.hasFocus)) return;
        final ctx = _itemEntryKey.currentContext;
        if (ctx == null) return;
        final box = ctx.findRenderObject();
        if (box is! RenderBox || !box.hasSize || Scrollable.maybeOf(ctx) == null) return;
        // Card poora (search, qty, rate aur "Add to Bill" button) keyboard ke upar nazar aaye:
        //  * card screen mein sama jaye => card ka top screen ke top par (poora dikhe);
        //  * card bada ho (chhota phone + keyboard) aur qty / rate par hon => NEECHE wala hissa (Add to Bill).
        final viewport = Scrollable.of(ctx).position.viewportDimension;
        final fits = box.size.height <= viewport - 8;
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          // Item search likhte waqt search box kabhi na chhupe (bada card + chhota phone => top).
          alignment: fits || _itemFocus.hasFocus ? 0.0 : 1.0,
          alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
        );
      });
    }
  }

  /// Kotlin goToSaleTypeFromCustomer(): Customer ke baad Sale Type ka dropdown khud khul jaye,
  /// phir chunne par seedha Item Name par cursor + keyboard.
  void _goToSaleTypeFromCustomer() {
    // (Customer card likhte waqt hi upar aa chuka — yahan scroll nahi, warna khula dropdown apni jagah se hat jata.)
    FocusManager.instance.primaryFocus?.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      GestureDetector? tap;
      void search(Element e) {
        if (tap != null) return;
        if (e.widget is GestureDetector) {
          tap = e.widget as GestureDetector;
          return;
        }
        e.visitChildren(search);
      }
      _saleTypeKey.currentContext?.visitChildElements(search);
      if (tap?.onTap != null) {
        tap!.onTap!.call();
      } else {
        _focus(_itemFocus); // dropdown na khul sakay to seedha item par
      }
    });
  }

  /// Focus agle frame mein dete hain taake Enter ka default focus-move aur
  /// rebuild pehle ho jaye, aur hamara focus aakhir mein lage.
  void _focus(FocusNode n) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && n.canRequestFocus) n.requestFocus();
    });
  }

  // Kotlin loadFirmName(): saved shop_name, warna "IBTISAAM Kiryana Store".
  String _firmName = 'IBTISAAM Kiryana Store';

  Future<void> _loadFirmName() async {
    final n = (await UserRepository.instance.getSetting('shop_name'))?.trim() ?? '';
    if (n.isNotEmpty && mounted) setState(() => _firmName = n);
  }

  Future<void> _loadPartyRows() async {
    try {
      final rows = await PartyDashboardRepository.instance.loadParties();
      if (mounted) setState(() => _partyRows = rows);
    } catch (_) {
      // baqaya sirf suvidha hai — load na ho to button bas nahi dikhta.
    }
  }

  /// Bill par likha customer agar saved customer ho to uski live row (baqaya shamil).
  PartyRow? _currentCustomerRow() {
    final name = _customerCtrl.text.trim().toLowerCase();
    if (name.isEmpty) return null;
    for (final r in _partyRows) {
      if (r.isCustomer && r.name.trim().toLowerCase() == name) return r;
    }
    return null;
  }

  Future<void> _receivePaymentFromCustomer(PartyRow r) async {
    final ok = await showPaymentDialog(context,
        isCustomer: true, partyId: r.id, partyName: r.name, due: r.closing > 0 ? r.closing : 0);
    if (ok) await _loadPartyRows();
  }

  Future<void> _load() async {
    if (_isEdit && !Session.isAdmin) return; // build() shows the lock screen
    _loadFirmName();
    _loadPartyRows();
    final products = await ProductRepository.instance.listAll();
    final customers = await CustomerRepository.instance.listAll();
    if (!mounted) return;
    setState(() {
      _products = products;
      _customers = customers;
    });
    // The repositories' streams only emit on change, so load once (above)
    // and then follow updates.
    _productSub = ProductRepository.instance.watchAll().listen((v) {
      if (mounted) setState(() => _products = v);
    });
    _customerSub = CustomerRepository.instance.watchAll().listen((v) {
      if (mounted) setState(() => _customers = v);
    });
    if (_isEdit) {
      await _loadForEdit();
    } else {
      await _restoreDraft();
      if (widget.openQuickSale) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openQuickSale();
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // App sent to background / closed mid-bill -> keep the bill.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _saveDraftNow();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _draftTimer?.cancel();
    // Leaving the screen (back button etc.) also keeps the bill. Built BEFORE
    // the controllers are disposed; after a successful save they are empty,
    // which just clears the stored draft.
    if (!_isEdit && !_suppressDraft) {
      unawaited(SaleDraftStore.save(_currentDraft()));
    }
    _productSub?.cancel();
    _customerSub?.cancel();
    _scrollCtrl.dispose();
    _customerCtrl.dispose();
    _forWhomCtrl.dispose();
    _customerFocus.dispose();
    _itemCtrl.dispose();
    _itemFocus.dispose();
    _qtyCtrl.dispose();
    _qtyFocus.dispose();
    _priceFocus.dispose();
    _discountFocus.dispose();
    _paidFocus.dispose();
    _priceCtrl.dispose();
    _discountCtrl.dispose();
    _paidCtrl.dispose();
    super.dispose();
  }

  /// Every state change may change the bill, so every one schedules a
  /// (debounced) draft save — the same coverage as the Kotlin text watchers.
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _scheduleDraftSave();
  }

  // ------------------------------------------------------------------ draft

  SaleDraft _currentDraft() => SaleDraft(
        customer: _customerCtrl.text,
        isWholesale: _isWholesale,
        isShopkeeper: _isShopkeeper,
        discount: _discountCtrl.text,
        paid: _paidCtrl.text,
        pendingItemName: _itemCtrl.text,
        pendingQty: _qtyCtrl.text,
        pendingPrice: _priceCtrl.text,
        lines: List.of(_lines),
      );

  void _scheduleDraftSave() {
    if (_isEdit || _suppressDraft) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 600), _saveDraftNow);
  }

  Future<void> _saveDraftNow() async {
    if (_isEdit || _suppressDraft) return;
    _draftTimer?.cancel();
    await SaleDraftStore.save(_currentDraft());
  }

  Future<void> _clearDraft() async {
    _draftTimer?.cancel();
    await SaleDraftStore.clear();
  }

  Future<void> _restoreDraft() async {
    final draft = await SaleDraftStore.load();
    if (!mounted) return; // left the screen first: keep the stored draft as-is
    if (draft == null || _draftRestored) {
      _suppressDraft = false;
      return;
    }
    _draftRestored = true;
    try {
      setState(() {
        _customerCtrl.text = draft.customer;
        _isWholesale = draft.isWholesale;
        _isShopkeeper = draft.isShopkeeper;
        if (draft.discount.isNotEmpty) _discountCtrl.text = draft.discount;
        if (draft.paid.isNotEmpty) _paidCtrl.text = draft.paid;
        // The saved date is intentionally not restored (see SaleDraft) —
        // the bill is dated "now"; the date picker still allows another day.
        _lines
          ..clear()
          ..addAll(draft.lines);
        if (draft.pendingItemName.trim().isNotEmpty) {
          _itemCtrl.text = draft.pendingItemName;
          final match = _findProductByName(draft.pendingItemName);
          if (match != null) {
            _pickedProduct = match;
            _selectedUnit = defaultUnitFor(match);
            _lastMainPrice = 0.0;
          }
        }
        if (draft.pendingQty.isNotEmpty) _qtyCtrl.text = draft.pendingQty;
        if (draft.pendingPrice.isNotEmpty) {
          _priceCtrl.text = draft.pendingPrice;
          final pp = _pickedProduct;
          if (pp != null) {
            final unit = _selectedUnit.isEmpty ? pp.unit : _selectedUnit;
            _lastMainPrice = pp.toPrimaryUnitRate(double.tryParse(draft.pendingPrice.trim()) ?? 0.0, unit);
          }
        }
      });
    } finally {
      _suppressDraft = false;
    }
    if (draft.worthAnnouncing) {
      _toast(Loc.t('Restored your unsaved sale draft', 'آپ کا غیر محفوظ شدہ سیل ڈرافٹ بحال کر دیا گیا'));
    }
  }

  // ------------------------------------------------------- saved-sale edit

  Future<void> _loadForEdit() async {
    try {
      final edit = await SaleRepository.instance.loadForEdit(widget.editInvoice!);
      if (!mounted) return;
      if (edit == null) {
        _toast('Ye bill nahi mila');
        Navigator.of(context).maybePop();
        return;
      }
      final original = <String, double>{};
      for (final si in edit.items) {
        Product? product;
        for (final p in _products) {
          if (p.barcode == si.barcode) {
            product = p;
            break;
          }
        }
        original[si.barcode] = (original[si.barcode] ?? 0) + saleItemSmallestQty(si, product);
      }
      setState(() {
        _originalSale = edit.sale;
        _originalSmallestByBarcode
          ..clear()
          ..addAll(original);
        _saleDate = DateTime.fromMillisecondsSinceEpoch(edit.sale.createdAt);
        _customerCtrl.text = edit.customerName;
        _forWhomCtrl.text = edit.sale.forWhom;
        _isWholesale = edit.sale.saleType == 'wholesale';
        _isShopkeeper = edit.sale.saleType == 'shopkeeper';
        _discountCtrl.text = edit.sale.discount > 0 ? formatAmount(edit.sale.discount) : '';
        _paidCtrl.text = formatAmount(edit.sale.paid);
        _dueDateMillis = edit.sale.dueDate;
        _paymentMethod = edit.sale.paymentMethod.toLowerCase() == 'bank' ? 'Bank' : 'Cash';
        // A bill saved with 2+ methods re-opens in split mode.
        _splitPayments = List<PayEntry>.of(edit.payments);
        if (_splitPayments.isNotEmpty) {
          _paidCtrl.text = plainAmount(effectivePaidInput(_splitPayments, 0.0));
        }
        _lines
          ..clear()
          ..addAll(edit.lines);
      });
    } on ArgumentError catch (e) {
      _toast(e.message.toString());
    } catch (e) {
      _toast('Bill load nahi hui: $e');
    }
  }

  double get _subtotal => _lines.fold(0.0, (sum, l) => sum + l.amount);

  BillTotals get _totals => DiscountCalculator.compute(
        _subtotal,
        double.tryParse(_discountCtrl.text.trim()) ?? 0.0,
        effectivePaidInput(_splitPayments, double.tryParse(_paidCtrl.text.trim()) ?? 0.0),
      );

  Product? _findProductByName(String name) {
    final t = name.trim().toLowerCase();
    if (t.isEmpty) return null;
    for (final p in _products) {
      if (p.name.toLowerCase() == t) return p;
    }
    return null;
  }

  // ------------------------------------------------------------ item entry

  /// Camera / scanner se code aaya: product mile to chun lo (Qty par focus), na mile to batao.
  void _onScanned(String code) {
    final p = findProductByScan(_products, code);
    if (p == null) {
      _toast(Loc.t('No item with barcode $code — add it in the item\'s Search Tag (Items > edit > Scan).',
          'بارکوڈ $code والا آئٹم نہیں ملا — آئٹم کے سرچ ٹیگ میں ڈالیں (آئٹمز > ایڈٹ > اسکین)۔'));
      return;
    }
    _onProductPicked(p);
    _focus(_qtyFocus);
  }

  /// Add Item ka "Scan" button: lagatar scan — har barcode par item 1 qty (default unit, auto rate) bill mein.
  /// Camera dobara khulta hai; wapas (back) dabane par band. Rate na ho / stock kam ho to wahin ruk jata hai.
  Future<void> _scanAndAdd() async {
    var added = 0;
    while (true) {
      // Pichla camera band hone ki animation poori ho le, phir naya kholo (foran push = screen atak sakti hai).
      if (added > 0) await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!mounted) break;
      final code = await BarcodeScan.scan(context);
      if (code == null || code.trim().isEmpty || !mounted) break;
      final p = findProductByScan(_products, code.trim());
      if (p == null) {
        _onScanned(code.trim()); // "item nahi mila" wala paigham
        break;
      }
      _editingIndex = null;
      if (_qtyIsAmountMode) setState(() => _qtyIsAmountMode = false);
      _onProductPicked(p);
      await _suggestCustomerRate();
      if (!mounted) return;
      final price = double.tryParse(_priceCtrl.text.trim()) ?? 0.0;
      // Wahi item (same unit + rate) pehle se bill mein: nayi line ki jagah us ki qty +1.
      final unit = _selectedUnit.isNotEmpty ? _selectedUnit : defaultUnitFor(p);
      final same = _lines.indexWhere((l) =>
          l.barcode == p.barcode && l.unit == unit && (l.unitPrice - price).abs() < 0.001);
      _editingIndex = same >= 0 ? same : null;
      _qtyCtrl.text = same >= 0 ? formatQty(_lines[same].qty + 1) : '1';
      if (price <= 0) {
        _editingIndex = null;
        _toast(Loc.t('"${p.name}" has no rate — type the rate, then Add', '"${p.name}" کا ریٹ نہیں — ریٹ لکھ کر ایڈ کریں'));
        _focus(_priceFocus);
        break;
      }
      _addLine();
      if (_itemCtrl.text.trim().isNotEmpty) {
        _editingIndex = null;
        break; // stock kam ya koi aur rukawat — line nahi judi, paigham _addLine de chuka
      }
      added++;
    }
    if (added > 0 && mounted) {
      _toast(Loc.t('$added item(s) added by scan', '$added آئٹم اسکین سے بل میں شامل'));
    }
  }

  void _onProductPicked(Product p) {
    setState(() {
      _pickedProduct = p;
      _itemCtrl.text = p.name;
      // Manual default-unit override wins; otherwise the Auto rule
      // (1-tier: only unit, 3-tier: 2nd unit, 2-tier: 2nd unit except Beverages).
      _selectedUnit = defaultUnitFor(p);
      _lastMainPrice = 0.0;
      _customerRateName = null;
      _customerRateSkipNote = null;
      _refillAutoPrice();
    });
    // A regular customer's own usual rate replaces the standard one.
    _suggestCustomerRate();
    _focus(_qtyFocus);
    _revealItemEntry(); // item chunte hi unit / qty / rate wala card upar nazar aaye
  }

  void _refillAutoPrice() {
    final p = _pickedProduct;
    if (p == null) return;
    final basePrice = basePriceFor(p, _rateMode);
    final unit = _selectedUnit.isEmpty ? p.unit : _selectedUnit;
    final base = _lastMainPrice > 0 ? _lastMainPrice : basePrice;
    final price = p.fromPrimaryUnitRate(base, unit);
    _priceCtrl.text = price > 0 ? formatAmount(price) : '';
  }

  /// Retail sale mein jab miqdar item ki bulkMinQty tak pohnche to rate khud bulkPrice par aa jaye
  /// (aur kam hone par wapas retail). Cashier ka apna likha rate ya customer ka rate kabhi nahi chhera jata.
  void _applyBulkRate() {
    final p = _pickedProduct;
    if (p == null || _qtyIsAmountMode) return;
    // Shopkeeper rate pehle hi sab se kam hai: us par bulk rate nahi lagta.
    if (_isShopkeeper) return;
    // Retail ka apna bulk rate, wholesale ka apna (alag fields): dono mode mein miqdar par rate khud badle.
    final bulkPrice = _isWholesale ? p.wholesaleBulkPrice : p.bulkPrice;
    final bulkMin = _isWholesale ? p.wholesaleBulkMinQty : p.bulkMinQty;
    final normalPrice = _isWholesale ? p.wholesalePrice : p.salePrice;
    if (bulkPrice <= 0 || bulkMin <= 0) return;
    if (_lastMainPrice > 0 || _customerRateName != null) return;
    final unit = _selectedUnit.isEmpty ? p.unit : _selectedUnit;
    final qty = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;
    final factor = p.smallestUnitFactor();
    final mainQty = factor > 0 ? p.toSmallestUnits(qty, unit) / factor : qty;
    final base = mainQty >= bulkMin ? bulkPrice : normalPrice;
    final price = p.fromPrimaryUnitRate(base, unit);
    final text = price > 0 ? formatAmount(price) : '';
    if (_priceCtrl.text != text) _priceCtrl.text = text;
  }

  void _onPriceChanged(String v) {
    final p = _pickedProduct;
    if (p != null) {
      final unit = _selectedUnit.isEmpty ? p.unit : _selectedUnit;
      _lastMainPrice = p.toPrimaryUnitRate(double.tryParse(v.trim()) ?? 0.0, unit);
    }
    // The shopkeeper typed their own number: it wins over the suggestion.
    setState(() {
      _customerRateName = null;
      _customerRateSkipNote = null;
    });
  }

  /// If [customer] has bought the picked item before, use THEIR last rate
  /// instead of the standard retail/wholesale one so a deliberately
  /// custom-priced regular doesn't need it re-typed every bill. Silent when
  /// there is no match, or when the cashier already typed their own rate.
  /// Mirrors `suggestCustomerRate()`.
  Future<void> _suggestCustomerRate() async {
    final product = _pickedProduct;
    if (product == null) return;
    final name = _customerCtrl.text.trim();
    if (name.isEmpty) return;
    Customer? customer;
    for (final c in _customers) {
      if (c.name.toLowerCase() == name.toLowerCase()) {
        customer = c;
        break;
      }
    }
    final customerId = customer?.id;
    if (customer == null || customerId == null) return;
    final customerDisplayName = customer.name;
    // Their own typed rate (not one we applied) must never be overwritten.
    if (_lastMainPrice > 0 && _customerRateName == null) return;

    final priceBefore = _priceCtrl.text;
    final barcodeAtLookup = product.barcode;
    final last = await SaleRepository.instance.lastRateForCustomerItem(customerId, barcodeAtLookup);
    if (last == null || !mounted) return;
    // Bail if the item or the price changed while we were querying.
    if (_pickedProduct?.barcode != barcodeAtLookup) return;
    if (_priceCtrl.text != priceBefore) return;

    final unit = _selectedUnit.isEmpty ? product.unit : _selectedUnit;
    final outcome = evaluateCustomerRate(product,
        lastUnitPrice: last.unitPrice, lastUnit: last.unit, chosenUnit: unit, lastSoldAt: last.soldAt);
    final suggestion = outcome.suggestion;
    if (suggestion == null) {
      // Purana rate nahi lagana: item ka apna (naya) rate rehta hai, bas wajah dikha do.
      final note = switch (outcome.skip) {
        CustomerRateSkip.rateChanged => Loc.t(
            "Item's rate changed — new rate applied (not $customerDisplayName's old rate)",
            'آئٹم کا ریٹ بدل گیا ہے — نیا ریٹ لگا دیا گیا ($customerDisplayName کا پرانا ریٹ نہیں)'),
        CustomerRateSkip.belowCost => Loc.t(
            "$customerDisplayName's old rate is now below cost — new rate applied",
            '$customerDisplayName کا پرانا ریٹ اب لاگت سے کم ہے — نیا ریٹ لگا دیا گیا'),
        CustomerRateSkip.none => null,
      };
      if (note != null) setState(() => _customerRateSkipNote = note);
      return;
    }
    setState(() {
      _customerRateSkipNote = null;
      _lastMainPrice = suggestion.primaryRate;
      _priceCtrl.text = formatAmount(suggestion.priceInChosenUnit);
      _customerRateName = customerDisplayName;
    });
  }

  /// Customer ka rate-type tag ('' = kuch nahi) ho to bill ka rate khud usi par aa jaye (quantity se bila-wasta).
  /// true = customer ka type set tha aur laga diya gaya (to Sale Type poochne ki zaroorat nahi).
  bool _applyCustomerRateType() {
    final name = _customerCtrl.text.trim().toLowerCase();
    if (name.isEmpty) return false;
    for (final c in _customers) {
      if (c.name.toLowerCase() == name) {
        if (c.rateType.isEmpty) return false;
        final mode = rateModeFromString(c.rateType);
        _onSaleTypeChanged(mode == RateMode.shopkeeper ? 2 : (mode == RateMode.wholesale ? 1 : 0));
        return true;
      }
    }
    return false;
  }

  /// Customer chunne ke baad: type set hai to Sale Type dropdown nahi khulta, seedha Item Name par;
  /// set nahi (ya walk-in) to purani tarah dropdown khulta hai.
  /// Customer ke pichle bills wale "kis ke liye" naam (chips mein mehfooz naam ke saath).
  Future<void> _loadForWhomNames() async {
    final c = _customerCtrl.text.trim();
    try {
      final names = await ForWhomRepository.instance.namesFor(c);
      if (!mounted || _customerCtrl.text.trim() != c) return;
      setState(() => _forWhomNames = names);
    } catch (_) {}
  }

  void _afterCustomerChosen() {
    unawaited(_loadForWhomNames());
    if (_applyCustomerRateType()) {
      FocusManager.instance.primaryFocus?.unfocus();
      _focus(_itemFocus);
    } else {
      _goToSaleTypeFromCustomer();
    }
  }

  void _onSaleTypeChanged(int index) {
    final wholesale = index == 1;
    final shopkeeper = index == 2;
    if (wholesale == _isWholesale && shopkeeper == _isShopkeeper) return;
    setState(() {
      _isWholesale = wholesale;
      _isShopkeeper = shopkeeper;
      _lastMainPrice = 0.0;
      _customerRateName = null;
      _customerRateSkipNote = null;
      _refillAutoPrice();
      _applyBulkRate();
      // Lines already in the cart are re-rated too (cost untouched).
      final result = repriceLinesForSaleType(_lines, _products, isWholesale: wholesale, isShopkeeper: shopkeeper);
      if (result.changed) {
        _lines
          ..clear()
          ..addAll(result.lines);
      }
    });
    _suggestCustomerRate();
  }

  void _toggleAmountMode() {
    setState(() {
      _qtyIsAmountMode = !_qtyIsAmountMode;
      _qtyCtrl.clear();
    });
  }

  void _addLine() {
    final name = _itemCtrl.text.trim();
    final product = _findProductByName(name);
    final price = double.tryParse(_priceCtrl.text.trim()) ?? 0.0;
    var qty = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;

    // Rs mode: the box holds a rupee amount — turn it into a quantity first
    // so nothing below needs to know which mode was used.
    if (_qtyIsAmountMode) {
      if (price <= 0) {
        _toast('Pehle Rate likhein, phir Rs se qty nikalegi');
        return;
      }
      final amount = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;
      final computed = qtyFromAmount(amount, price);
      if (computed == null) {
        _toast('Rs amount theek se likhen');
        return;
      }
      qty = computed;
    }

    if (product == null) {
      _toast('Ye item product list mein nahi hai');
      return;
    }
    if (qty <= 0) {
      _toast('Quantity theek se likhen');
      return;
    }

    final samePicked = _pickedProduct?.barcode == product.barcode;
    final unit = (samePicked && _selectedUnit.isNotEmpty) ? _selectedUnit : defaultUnitFor(product);
    final neededSmallest = product.toSmallestUnits(qty, unit);

    if (!product.isValidSmallestQty(neededSmallest)) {
      _toast('Qty (${formatQty(qty)} $unit) whole ${product.smallestUnitName()} mein convert nahi hoti');
      return;
    }

    // While correcting a line, that line's own qty must not count against
    // itself, or raising the qty would be wrongly rejected as "stock kam hai".
    final editIndex = _editingIndex;
    var alreadyInCartSmallest = 0.0;
    for (var i = 0; i < _lines.length; i++) {
      final l = _lines[i];
      if (l.barcode == product.barcode && i != editIndex) {
        alreadyInCartSmallest += product.toSmallestUnits(l.qty, l.unit);
      }
    }
    // Editing a SAVED bill: its own original qty is already out of `stock`.
    final availableForThisAdd =
        product.stock + (_originalSmallestByBarcode[product.barcode] ?? 0.0) - alreadyInCartSmallest;

    if (availableForThisAdd < neededSmallest) {
      final left = formatQty(availableForThisAdd < 0 ? 0 : availableForThisAdd);
      if (!StockPolicy.allowShortStock) {
        _toast('Stock kam hai — "${product.name}" mein sirf $left ${product.smallestUnitName()} bacha hai');
        return;
      }
      // Setting ON: item add ho jata hai, sirf warning.
      _toast('Stock kam hai — "${product.name}" mein sirf $left ${product.smallestUnitName()} bacha hai (sale phir bhi hogi, stock minus mein jayega)');
    }

    final factor = product.smallestUnitFactor();
    final costPerSmallest = costPerSmallestOf(product.cost, factor);
    final costForThisLine = costPerSmallest * neededSmallest;

    final newLine = SaleLine(
      itemName: product.name,
      barcode: product.barcode,
      qty: qty,
      unit: unit,
      unitPrice: price,
      cost: costForThisLine,
      amount: qty * price,
      // Unit ladder snapshot so a held bill can be recalled later.
      mainUnit: product.unit,
      secondaryUnit: product.secondaryUnit,
      secondaryUnitQty: product.secondaryUnitQty,
      tertiaryUnit: product.tertiaryUnit,
      tertiaryUnitQty: product.tertiaryUnitQty,
    );

    setState(() {
      // Correcting a line updates it in place instead of adding a duplicate.
      if (editIndex != null && editIndex >= 0 && editIndex < _lines.length) {
        _lines[editIndex] = newLine;
      } else {
        _lines.add(newLine);
      }
      _editingIndex = null;
      _clearItemEntry();
    });
    _focus(_itemFocus);
    _revealItemEntry(); // line add hone ke baad bhi screen upar, entry card nazar aaye
  }

  /// Add to Bill ki Enter wali raah: line add karo; na ho paye to wahin focus rakho.
  void _submitItemEntry() {
    _addLine();
    if (_itemCtrl.text.trim().isNotEmpty) {
      _focus(_qtyCtrl.text.trim().isEmpty ? _qtyFocus : _priceFocus);
    }
  }

  /// Quantity ke baad OK: rate pehle se auto-bhara ho (ya customer ka rate) to seedha bill mein add —
  /// rate par ruke baghair (time bachta hai). Rate khali ho to rate par jao. Rate badalna ho to rate box par tap karen.
  void _onQtySubmitted() {
    final qty = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;
    final price = double.tryParse(_priceCtrl.text.trim()) ?? 0.0;
    if (_pickedProduct == null && _itemCtrl.text.trim().isEmpty) {
      // Line abhi add ho chuki (tez doosra OK): item box par rahen, price par na jayen.
      _focus(_itemFocus);
      return;
    }
    if (_pickedProduct != null && qty > 0 && price > 0) {
      _submitItemEntry();
    } else {
      _focus(_priceFocus);
    }
  }

  void _clearItemEntry() {
    _itemCtrl.clear();
    _qtyCtrl.clear();
    _priceCtrl.clear();
    _pickedProduct = null;
    _selectedUnit = '';
    _lastMainPrice = 0.0;
    _qtyIsAmountMode = false;
    _customerRateName = null;
    _customerRateSkipNote = null;
  }

  /// Loads a billed line back into the entry fields so a mistake can be
  /// corrected instead of deleting and retyping the line. Mirrors `editLine()`.
  void _editLine(int index) {
    if (index < 0 || index >= _lines.length) return;
    final line = _lines[index];
    Product? product;
    for (final p in _products) {
      if (p.barcode == line.barcode) {
        product = p;
        break;
      }
    }
    if (product == null) {
      for (final p in _products) {
        if (p.name.toLowerCase() == line.itemName.toLowerCase()) {
          product = p;
          break;
        }
      }
    }
    final Product? prod = product; // final copy: stays promotable in the closure
    setState(() {
      _editingIndex = index;
      _pickedProduct = prod; // null if the product was renamed/removed
      _itemCtrl.text = prod?.name ?? line.itemName;
      final choices = prod != null ? saleUnitChoices(prod) : <String>[line.unit];
      _selectedUnit = choices.contains(line.unit) ? line.unit : choices.first;
      _qtyCtrl.text = formatQty(line.qty);
      _qtyIsAmountMode = false;
      _customerRateName = null;
      _customerRateSkipNote = null;
      _priceCtrl.text = line.unitPrice == line.unitPrice.truncateToDouble()
          ? line.unitPrice.toInt().toString()
          : line.unitPrice.toString();
      // So switching the unit re-converts THIS line's own rate.
      _lastMainPrice = prod != null ? prod.toPrimaryUnitRate(line.unitPrice, _selectedUnit) : 0.0;
    });
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
    _focus(_qtyFocus);
  }

  void _cancelLineEdit() {
    setState(() {
      _editingIndex = null;
      _clearItemEntry();
    });
  }

  void _removeLine(int index) {
    setState(() {
      // Keep an in-progress edit pointed at the right line.
      final editing = _editingIndex;
      if (editing != null) {
        if (editing == index) {
          _editingIndex = null;
          _clearItemEntry();
        } else if (editing > index) {
          _editingIndex = editing - 1;
        }
      }
      _lines.removeAt(index);
    });
  }

  void _clearAll() {
    _loadPartyRows(); // bill ke baad customers ka baqaya taza
    setState(() {
      _lines.clear();
      _customerCtrl.clear();
      _forWhomCtrl.clear();
      _forWhomNames = const [];
      _discountCtrl.clear();
      _paidCtrl.clear();
      _dueDateMillis = 0;
      _splitPayments = [];
      _paymentMethod = 'Cash';
      _saleDate = DateTime.now();
      _isWholesale = false;
      _isShopkeeper = false;
      _editingIndex = null;
      _clearItemEntry();
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _saleDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _saleDate = picked);
  }

  // ------------------------------------------------------------------ save

  Future<void> _save({bool overrideCreditLimit = false, bool skipDuplicateCheck = false}) async {
    if (_saveEntered || _saving) return;
    _saveEntered = true;
    try {
      await _saveImpl(overrideCreditLimit: overrideCreditLimit, skipDuplicateCheck: skipDuplicateCheck);
    } finally {
      _saveEntered = false;
    }
  }

  Future<void> _saveImpl({bool overrideCreditLimit = false, bool skipDuplicateCheck = false}) async {
    if (_lines.isEmpty) {
      _toast('Kam az kam ek item add karen');
      return;
    }
    if (_isEdit && _originalSale == null) return; // bill still loading

    final totals = _totals;
    if (totals.due > 0.009 && _customerCtrl.text.trim().isEmpty) {
      _toast('Due amount ke liye Customer zaroori hai');
      return;
    }

    // Double-bill alert. Skipped on the credit-limit retry (the cashier has
    // already confirmed this exact bill once), like Kotlin's override path.
    if (!skipDuplicateCheck) {
      final dup = await SaleRepository.instance.findDuplicateSale(
        customerName: _customerCtrl.text.trim(),
        total: totals.total,
        saleDateMillis: _saleDate.millisecondsSinceEpoch,
        excludeInvoice: widget.editInvoice,
      );
      if (!mounted) return;
      if (dup != null && !await _confirmDuplicate(dup, totals.total)) return;
    }

    // Cost guard: kisi line ki cost uski sale amount se bohat zyada ho to bill ka profit bigad jayega.
    if (!skipDuplicateCheck) {
      final suspects = [for (final l in _lines) if (isSuspiciousLineCost(l.cost, l.amount)) l];
      if (suspects.isNotEmpty && !await _confirmSuspectCost(suspects)) return;
    }

    // Udhaar se pehle: is customer ka purana baqi late hai ya wada toota? (sirf naya udhaar bill; warning,
    // aur "sirf admin/manager" policy ON ho to cashier ke liye rok.)
    if (!skipDuplicateCheck && !_isEdit && totals.due > 0.009) {
      final risk = await loadCreditRiskByName(_customerCtrl.text.trim());
      if (!mounted) return;
      if (risk.risky && !await _confirmCreditRisk(_customerCtrl.text.trim(), risk)) return;
    }

    // Naam-war khata wala customer (cook / caterer): bill bina "kis ke liye" save na ho — poochho.
    if (!skipDuplicateCheck && !_isEdit && _forWhomCtrl.text.trim().isEmpty) {
      final c = _selectedCustomer;
      if (c != null && subAccountsOn(c.subAccounts)) {
        final pick = await _askForWhom(c);
        if (!mounted || pick == null) return;
        _forWhomCtrl.text = pick; // '' = khud ke liye
      }
    }

    // Bill se zyada diya (purana baqi bhi chukaya?): customer ho to poochho — khate mein jama ya wapas (change).
    final rawPaid = effectivePaidInput(_splitPayments, double.tryParse(_paidCtrl.text.trim()) ?? 0.0);
    final extra = rawPaid - totals.total;
    final hasCustomer = _customerCtrl.text.trim().isNotEmpty;
    if (!skipDuplicateCheck) _extraToAccount = null;
    if (!_isEdit && hasCustomer && extra > 0.009 && _extraToAccount == null) {
      final choice = await _askExtra(_customerCtrl.text.trim(), totals.total, rawPaid, extra);
      if (!mounted || choice == null) return;
      _extraToAccount = choice;
    }

    // Snapshot for the bill preview — _clearAll() wipes the screen after save.
    final previewLines = List<SaleLine>.of(_lines);
    final previewCustomer = _customerCtrl.text.trim();
    final previewForWhom = previewCustomer.isEmpty ? '' : _forWhomCtrl.text.trim();
    final previewDate = _saleDate;
    final previewMethod = _paymentLabel(totals.paid);

    setState(() => _saving = true);
    final stockWarnings = <String>[];
    try {
      final invoice = await SaleRepository.instance.saveSale(
        lines: _lines,
        customerName: _customerCtrl.text.trim(),
        discountInput: double.tryParse(_discountCtrl.text.trim()) ?? 0.0,
        paidInput: double.tryParse(_paidCtrl.text.trim()) ?? 0.0,
        saleType: rateModeName(_rateMode),
        saleDateMillis: _saleDate.millisecondsSinceEpoch,
        paymentMethod: _paymentMethod,
        payments: _splitPayments,
        overrideCreditLimit: overrideCreditLimit,
        editInvoice: widget.editInvoice,
        stockWarnings: stockWarnings,
        // Sirf udhaar bill par date lagti hai; poora paid ho to 0.
        dueDateMillis: totals.due > 0.009 ? _effectiveDueMillis() : 0,
        forWhom: _customerCtrl.text.trim().isEmpty ? '' : _forWhomCtrl.text.trim(),
      );
      if (!mounted) return;
      // Kotlin SaleSaveSuccess: har stock warning alag toast (save phir bhi ho chuka hai).
      for (final w in stockWarnings) {
        _toast(w);
      }
      if (_isEdit) {
        _toast(Loc.t('Sale updated: $invoice', 'سیل اپ ڈیٹ ہو گئی: $invoice'));
        Navigator.of(context).pop(true);
        return;
      }
      // Zyada raqam purane khate mein (alag general payment: cash/bank mein aati hai, baqaya ghatta hai).
      var extraNote = '';
      if (_extraToAccount == true && extra > 0.009) {
        try {
          final name = previewCustomer.toLowerCase();
          final c = (await CustomerRepository.instance.listAll())
              .where((x) => x.name.trim().toLowerCase() == name && x.id != null)
              .firstOrNull;
          if (c != null) {
            final method = (_splitPayments.isNotEmpty ? _splitPayments.last.method : _paymentMethod).toLowerCase();
            await PaymentRepository.instance.save(
              isCustomer: true,
              partyId: c.id!,
              partyName: c.name,
              amount: extra,
              method: method == 'bank' ? 'bank' : 'cash',
              note: 'Purana baqaya (bill $invoice ke saath)',
              dateMillis: previewDate.millisecondsSinceEpoch,
            );
            extraNote = Loc.t(' · Rs ${formatRound(extra)} to old balance', ' · Rs ${formatRound(extra)} پرانے کھاتے میں');
          }
        } catch (e) {
          _toast(Loc.t('Bill saved, but extra Rs ${formatRound(extra)} not recorded: $e',
              'بل محفوظ، مگر زائد Rs ${formatRound(extra)} درج نہیں ہوا: $e'));
        }
      }
      _extraToAccount = null;
      if (!mounted) return;
      // Saved: the draft must go NOW (not after the debounce) or a kill in
      // the next second would bring the already-saved bill back.
      await _clearDraft();
      _toast('Sale saved: $invoice$extraNote');
      final shownTotals = totals;
      _clearAll();
      await _showBillPreview(
        invoice: invoice,
        date: previewDate,
        customer: previewForWhom.isEmpty ? previewCustomer : '$previewCustomer (${Loc.t('for', 'برائے')} $previewForWhom)',
        lines: previewLines,
        subtotal: shownTotals.subtotal,
        discount: shownTotals.discount,
        total: shownTotals.total,
        paid: shownTotals.paid,
        paymentLabel: previewMethod,
        showNew: true,
      );
    } on SaleCreditLimitException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      if (await _confirmCreditLimit(e) == true && mounted) {
        await _saveImpl(overrideCreditLimit: true, skipDuplicateCheck: true);
      }
      return;
    } on SaleStockException catch (e) {
      _toast(e.message);
    } on ArgumentError catch (e) {
      _toast(e.message.toString());
    } catch (e) {
      _toast('Could not save sale: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Naam-war khata wala customer: "kis ke liye?" — naam (ya '' = khud). null = ruk jao (bill save na ho).
  Future<String?> _askForWhom(Customer c) async {
    final names = mergeNames(subAccountNames(c.subAccounts), _forWhomNames);
    final pick = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(Loc.t('${c.name}: for whom is this bill?', '${c.name}: یہ بل کس کے لیے ہے؟')),
        children: [
          for (final n in names)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, n),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(n, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, '\u0000new'),
            child: Row(children: [
              const Icon(Icons.add, size: 20),
              const SizedBox(width: 6),
              Text(Loc.t('New name', 'نیا نام'), style: const TextStyle(fontSize: 15)),
            ]),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, ''),
            child: Text(Loc.t('For ${c.name} self', '${c.name} خود کے لیے'), style: const TextStyle(fontSize: 15)),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx),
            child: Text(Loc.t('Cancel', 'منسوخ'), style: TextStyle(color: ThemeManager.palette.red)),
          ),
        ],
      ),
    );
    if (pick != '\u0000new') return pick;
    if (!mounted) return null;
    await _addForWhomName(c);
    final t = _forWhomCtrl.text.trim();
    return t.isEmpty ? null : t;
  }

  /// Bill se zyada diya: true = purane khate (baqaye) mein jama, false = wapas diya (change), null = ruk jao.
  Future<bool?> _askExtra(String customer, double total, double given, double extra) => showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(Loc.t('Rs ${formatRound(extra)} extra', 'Rs ${formatRound(extra)} زیادہ')),
          content: Text(Loc.t(
            '$customer gave Rs ${formatRound(given)}, bill is Rs ${formatRound(total)}.\nWhat about the extra Rs ${formatRound(extra)}?',
            '$customer نے Rs ${formatRound(given)} دیے، بل Rs ${formatRound(total)} ہے۔\nزائد Rs ${formatRound(extra)} کا کیا کریں؟',
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ'))),
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Gave change back', 'واپس دے دیے'))),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(Loc.t('Add to old balance', 'پرانے کھاتے میں جمع')),
            ),
          ],
        ),
      );

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 2)));
  }

  // ------------------------------------------------------------------- UI

  /// Sale screen ke keyboard shortcuts.
  Map<ShortcutActivator, VoidCallback> get _shortcuts => {
        const SingleActivator(LogicalKeyboardKey.f2): () => _itemFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.f3): () => _customerFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.f4): () => _discountFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.f6): () {
          if (_splitPayments.isEmpty) _paidFocus.requestFocus();
        },
        const SingleActivator(LogicalKeyboardKey.f7): () => _onSaleTypeChanged(_isShopkeeper ? 0 : (_isWholesale ? 2 : 1)),
        const SingleActivator(LogicalKeyboardKey.f8): _toggleAmountMode,
        const SingleActivator(LogicalKeyboardKey.f9): () { if (!_saving) _save(); },
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () { if (!_saving) _save(); },
        const SingleActivator(LogicalKeyboardKey.keyP, control: true): _printCurrent,
        if (!_isEdit) ...{
          const SingleActivator(LogicalKeyboardKey.keyQ, control: true): _openQuickSale,
          const SingleActivator(LogicalKeyboardKey.keyH, control: true): _holdBill,
          const SingleActivator(LogicalKeyboardKey.keyR, control: true): _openRecall,
        },
        // Esc: line edit cancel, warna item entry saaf (autocomplete khula ho to wo pehle band hota hai).
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_editingIndex != null) {
            _cancelLineEdit();
          } else if (_itemCtrl.text.isNotEmpty || _qtyCtrl.text.isNotEmpty || _priceCtrl.text.isNotEmpty) {
            setState(_clearItemEntry);
          }
          _itemFocus.requestFocus();
        },
      };

  Widget _withShortcuts(Widget child) => CallbackShortcuts(
        bindings: _shortcuts,
        child: Focus(autofocus: true, skipTraversal: true, child: child),
      );

  @override
  Widget build(BuildContext context) {
    // Editing a saved bill is admin-only.
    if (_isEdit && !Session.isAdmin) {
      return const RoleGuard(allowed: {'admin'}, child: SizedBox.shrink());
    }
    if (_isEdit && _originalSale == null) {
      return Scaffold(
        backgroundColor: ThemeManager.palette.bg,
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final returned = _originalSale?.status == 'returned';
    // Kotlin `isTabletWide = screenWidthDp >= 700`.
    final wide = MediaQuery.of(context).size.width >= 700;
    // PC (Windows): baayen hissa chhota — Hold/Recall + date ek patli line mein, firm naam header mein,
    // Customer + Sale type saath saath, taa ke Item ka khana bina scroll ke nazar aaye.
    final desk = DesktopPrefs.wide(MediaQuery.of(context).size.width);

    final headerWidgets = desk
        ? <Widget>[
            _buildSaleHeader(),
            if (returned)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  Loc.t('This sale is already Returned', 'یہ سیل پہلے ہی واپس ہو چکی ہے'),
                  style: TextStyle(color: ThemeManager.palette.red, fontWeight: FontWeight.bold),
                ),
              ),
            _shortcutHint(),
            _buildDesktopToolRow(),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: _buildCustomerCard()),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: _buildSaleTypeCard()),
              ],
            ),
            _buildItemEntryCard(),
          ]
        : <Widget>[
      _buildSaleHeader(),
      if (returned)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            Loc.t('This sale is already Returned', 'یہ سیل پہلے ہی واپس ہو چکی ہے'),
            style: TextStyle(color: ThemeManager.palette.red, fontWeight: FontWeight.bold),
          ),
        ),
      _buildActionRow(),
      _buildTopRow(),
      _buildFirmCard(),
      _buildCustomerCard(),
      _buildSaleTypeCard(),
      _buildItemEntryCard(),
    ];

    if (!wide) {
      return _withShortcuts(Scaffold(
        backgroundColor: ThemeManager.palette.bg,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [...headerWidgets, _buildLinesList(), _buildTotalsCard()],
                  ),
                ),
              ),
              _buildSaveBar(),
            ],
          ),
        ),
      ));
    }

    // Tablet (>= 700dp): Kotlin twoPane — left = customer/item entry (scroll),
    // right = billed items (apni scroll) + Total/Payment/Save neeche pinned.
    return _withShortcuts(Scaffold(
      backgroundColor: ThemeManager.palette.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 13,
                child: SingleChildScrollView(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(4, 20, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: headerWidgets,
                  ),
                ),
              ),
              VerticalDivider(width: 1, thickness: 1, color: ThemeManager.palette.border),
              Expanded(
                flex: 10,
                child: LayoutBuilder(
                  builder: (context, box) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(16, 20, 4, 8),
                          child: _buildLinesList(inline: true),
                        ),
                      ),
                      // Billing card ki ooncha'i hadd mein (keyboard khula ho to bhi): warna wo poori jagah
                      // le kar billed items chupa deta tha. Hadd se zyada ho to card apne andar scroll hota hai.
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: box.maxHeight * 0.38),
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
                          child: _buildTotalsCard(),
                        ),
                      ),
                      _buildSaveBar(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ));
  }

}
