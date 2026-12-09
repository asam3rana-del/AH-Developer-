part of 'sale_screen.dart';

// ESTIMATE (Dec 2026): bill sirf banwana — stock / khata / cash par koi asar nahi. Baad mein "Sale banao".
extension _SaleEstimate on _SaleScreenState {
  /// Estimate button: bill par items hon => estimate save (+ PDF); khali => estimates ki list.
  Future<void> _estimateAction() async {
    if (_lines.isEmpty) return _openEstimates();
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.request_quote_outlined),
            title: Text(Loc.t('Save this bill as estimate', 'یہ بل تخمینہ بنا کر رکھیں')),
            subtitle: Text(Loc.t('Stock and khata will not change', 'اسٹاک اور کھاتہ نہیں بدلے گا')),
            onTap: () => Navigator.pop(ctx, 'save'),
          ),
          ListTile(
            leading: const Icon(Icons.list_alt_outlined),
            title: Text(Loc.t('Open saved estimates', 'محفوظ تخمینے کھولیں')),
            onTap: () => Navigator.pop(ctx, 'list'),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'list') return _openEstimates();
    await _saveEstimate();
  }

  Future<void> _saveEstimate() async {
    final draft = HeldSaleDraft(
      customerName: _customerCtrl.text.trim(),
      isWholesale: _isWholesale,
      isShopkeeper: _isShopkeeper,
      isCash: _customerCtrl.text.trim().isEmpty,
      discountText: _discountCtrl.text.trim(),
      lines: List.of(_lines),
    );
    final Estimate est;
    try {
      est = await EstimateRepository.instance.save(draft);
    } catch (e) {
      _toast(Loc.t('Estimate not saved: $e', 'تخمینہ محفوظ نہیں ہوا: $e'));
      return;
    }
    if (!mounted) return;
    _fromEstimateId = null;
    _clearAll(); // Hold jaisa: screen agle gahak ke liye khali; estimate list mein mehfooz
    final share = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.check_circle, color: ThemeManager.palette.teal, size: 40),
        title: Text(Loc.t('Estimate saved', 'تخمینہ محفوظ ہو گیا')),
        content: Text('${est.number}\n${slipMoney(est.totals.total)}\n\n'
            '${Loc.t('Send it to the customer?', 'گاہک کو بھیجیں؟')}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Done', 'ٹھیک ہے'))),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.share_outlined, size: 18),
            label: Text(Loc.t('PDF / WhatsApp', 'پی ڈی ایف / واٹس ایپ')),
          ),
        ],
      ),
    );
    if (share != true || !mounted) return;
    final shop = await loadShopHeader();
    if (!mounted) return;
    await shareSlip(context, estimateSlipData(est, shopName: shop.name, shopPhone: shop.phone),
        fallbackText: estimateText(est, shopName: shop.name));
  }

  Future<void> _openEstimates() async {
    final picked = await Navigator.of(context)
        .push<Estimate>(MaterialPageRoute(builder: (_) => const EstimatesScreen(pickForSale: true)));
    if (picked == null || !mounted) return;
    if (_lines.isNotEmpty) {
      final ok = await AppDialogs.confirm(
        context,
        title: Loc.t('Make sale', 'سیل بنائیں'),
        message: Loc.t('Current bill items will be replaced by the estimate.', 'موجودہ بل کی آئٹمز تخمینے سے بدل جائیں گی۔'),
        okLabel: Loc.t('Replace', 'بدلیں'),
      );
      if (!ok || !mounted) return;
    }
    final d = picked.draft;
    _set(() {
      _editingIndex = null;
      _clearItemEntry();
      _customerCtrl.text = d.customerName;
      _isWholesale = d.isWholesale;
      _isShopkeeper = d.isShopkeeper;
      _discountCtrl.text = d.discountText;
      _paidCtrl.clear();
      _splitPayments = [];
      _lines
        ..clear()
        ..addAll(d.lines);
      _fromEstimateId = picked.id; // sale save hote hi ye estimate mit jayega
    });
    _toast(Loc.t('Estimate ${picked.number} loaded — check rates, then save the sale',
        'تخمینہ ${picked.number} آ گیا — ریٹ دیکھ کر سیل محفوظ کریں'));
  }
}
