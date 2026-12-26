part of 'dashboard_screen.dart';

/// NAYA dashboard (Dec 24, Hanna Garments jaisa): upar patti (logo + dukaan + search + sync + New Sale), 4 figure card
/// (Aaj ki sale / Munafa / Lene / Dene), fauri button, Sale vs Kharcha chart + Live sales, Aaj ki wasooli, top maal,
/// phir saare kaam ka grid (koi kaam chhupe nahi). Tablet par baayen menu ki patti (PC par DesktopShell ki apni).
/// Settings > Dashboard design: Naya / Pehle wala ([DashboardPrefs.boardStyle]). Raqam / hisaab wahi purane functions.
extension _DashboardBoard on _DashboardScreenState {
  Widget _boardBody(AppPalette p, MediaQueryData mq) {
    final tablet = !DesktopPrefs.isDesktop && mq.size.width >= 700;
    final page = RefreshIndicator(
      color: dashBrand(p),
      onRefresh: _refresh,
      child: LayoutBuilder(builder: (context, c) {
        final pad = c.maxWidth >= 640 ? 18.0 : 12.0;
        final w = c.maxWidth - pad * 2;
        final wide = w >= 600;
        return ValueListenableBuilder<bool>(
          valueListenable: DashboardPrefs.hideAmounts,
          builder: (_, hide, __) => ListView(
            padding: EdgeInsets.fromLTRB(pad, (tablet ? 0 : mq.padding.top) + (wide ? 14 : 10), pad, 28 + mq.padding.bottom),
            children: [
              _boardTopBar(p, wide: wide),
              if (_query.isNotEmpty) ...[const SizedBox(height: 10), _unifiedResults(p)],
              ..._boardStrips(p),
              const SizedBox(height: 14),
              _boardCards(p, w, hide),
              const SizedBox(height: 14),
              _boardQuickRow(p),
              const SizedBox(height: 14),
              ..._boardChartAndLive(p, w),
              if (_focus != null) ...[
                const SizedBox(height: 14),
                TodaysCollectionCard(
                  focus: _focus!,
                  onOpen: () => _push(const CollectionHubScreen(initialFilter: FollowUpFilter.focus)),
                  onOpenFilter: (f) => _push(CollectionHubScreen(initialFilter: f)),
                  onChanged: _refresh,
                  progress: _wasooli,
                  onStart: () => _push(const WasooliRunScreen()),
                  onOpenReceivables: () => _push(const CollectionHubScreen(initialTab: 2)),
                  onReceive: (f) async {
                    final id = f.party.partyId;
                    if (id == null) return;
                    final saved = await receiveFromParty(context, partyId: id, partyName: f.party.partyName, due: f.total);
                    if (saved) await _refresh();
                  },
                ),
              ],
              if (DashboardBoardRepository.canSeePeriods) ...[
                const SizedBox(height: 14),
                DashPanel(
                  title: Loc.t('Top Selling Items', 'سب سے زیادہ بکنے والا مال'),
                  subtitle: DashPeriodPicker.label(_period),
                  padding: EdgeInsets.zero,
                  trailing: TextButton(
                      onPressed: () => _push(const StockReportScreen(lowStockOnly: true)),
                      child: Text(_lowStock > 0 ? Loc.t('Low stock ($_lowStock)', 'کم سٹاک ($_lowStock)') : Loc.t('Low stock', 'کم سٹاک'))),
                  child: DashTopTable(
                    items: _board?.top ?? const [],
                    onTap: (x) {
                      final code = x.barcode;
                      if (code != null) _push(ItemSearchScreen(preselectBarcode: code));
                    },
                  ),
                ),
              ],
              const SizedBox(height: 22),
              _sectionLabel(p, Loc.t('ALL TOOLS', 'سب کام')),
              _grid(_quickActions(p), dashboardColumns(w) + (w >= 900 ? 1 : 0), p, extent: 50 + 96 * mq.textScaler.scale(1)),
              if (_pending > 0) _syncPendingLabel(),
            ],
          ),
        );
      }),
    );
    final body = tablet
        ? Row(children: [
            SizedBox(
              width: mq.size.width >= 1000 ? 224 : 76,
              child: ShellSidebar(
                items: shellNavItems(),
                activeId: 'dashboard',
                collapsed: mq.size.width < 1000,
                onTap: (i) {
                  final screen = i.screen;
                  if (screen != null) _push(screen());
                },
                onLogout: _logout,
              ),
            ),
            Expanded(child: SafeArea(left: false, child: page)),
          ])
        : page;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () => _searchFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.f5): _onRootShown,
      },
      child: Focus(
        autofocus: DesktopPrefs.isDesktop,
        skipTraversal: true,
        child: Scaffold(backgroundColor: p.bg, body: body),
      ),
    );
  }

  Widget _boardTopBar(AppPalette p, {required bool wide}) {
    final shop = _shopName.isEmpty ? _DashboardScreenState._defaultShopName : _shopName;
    final role = Session.role;
    final who = (Session.username ?? '').trim();
    final title = Row(children: [
      const HannaPosLogo(size: 38),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(shop, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: p.textDark)),
          Text(
              [
                DateFormat('EEE, d MMM').format(DateTime.now()),
                if (who.isNotEmpty) '$who (${role.isEmpty ? '' : role[0].toUpperCase() + role.substring(1)})',
              ].join('  •  '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: p.textMuted)),
        ]),
      ),
    ]);
    final icons = Row(mainAxisSize: MainAxisSize.min, children: [
      _syncButton(p),
      IconButton(
        tooltip: Loc.t('Settings', 'سیٹنگز'),
        onPressed: () => _push(const SettingsScreen()),
        icon: Icon(Icons.settings_outlined, size: 21, color: p.textMuted),
      ),
    ]);
    final newSale = FilledButton.icon(
      style: FilledButton.styleFrom(backgroundColor: dashBrand(p), foregroundColor: dashOnBrand(p)),
      onPressed: () => _push(const SaleScreen()),
      onLongPress: () => _push(const SaleScreen(openQuickSale: true)),
      icon: const Icon(Icons.add, size: 19),
      label: Text(Loc.t('New Sale', 'نئی سیل')),
    );
    return Material(
      color: p.cardWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        child: wide
            ? Row(children: [
                Expanded(flex: 4, child: title),
                const SizedBox(width: 12),
                Expanded(flex: 5, child: _searchBar(p)),
                const SizedBox(width: 6),
                icons,
                const SizedBox(width: 6),
                newSale,
              ])
            : Column(children: [
                Row(children: [Expanded(child: title), icons]),
                const SizedBox(height: 10),
                Row(children: [Expanded(child: _searchBar(p)), const SizedBox(width: 8), newSale]),
              ]),
      ),
    );
  }

  /// Wahi khaas pattiyan jo pehle wale dashboard par hain (aaj ke orders, baad mein dena / aayega, DB sehat, hisaab farq).
  List<Widget> _boardStrips(AppPalette p) => [
        if (_conflicts.$1 + _conflicts.$2 > 0) ...[const SizedBox(height: 10), _conflictStrip(p)],
        if (_ordersToday.isNotEmpty) ...[const SizedBox(height: 10), _ordersStrip(p)],
        if (_laterCount > 0) ...[const SizedBox(height: 10), _laterStrip(p)],
        if (_laterInCount > 0) ...[const SizedBox(height: 10), _laterInStrip(p)],
        if (_dbProblems != null) ...[const SizedBox(height: 10), _dbHealthStrip(p)],
        if (_drift > 0) ...[const SizedBox(height: 10), _driftStrip(p)],
      ];

  /// Aaj ki sale / Munafa / Lene / Dene — "raqam chhupao" setting wese hi (tap se dikhe).
  Widget _boardCards(AppPalette p, double width, bool hide) {
    final s = _summary;
    String amt(String key, double v) => dashboardAmount(v, hidden: _isHidden(hide, key));
    void openReport() {
      if (Permissions.can('reports_summary')) _push(const DailyReportScreen());
    }

    void openParties() => _push(const PartyDashboardScreen());
    final cards = <Widget>[
      DashStatCard(
          icon: Icons.payments_outlined,
          label: Loc.t("Today's sale", 'آج کی سیل'),
          value: amt('sale', s.sale),
          change: percentChange(s.sale, s.yesterdaySale),
          hint: Loc.t('${s.bills} bills  •  vs yesterday', '${s.bills} بل  •  کل سے'),
          fg: p.flatPinkFg,
          bg: p.flatPinkBg,
          onTap: () => _tapAmount(hide, 'sale', openReport)),
      if (s.profit != null)
        DashStatCard(
            icon: Icons.account_balance_wallet_outlined,
            label: Loc.t("Today's profit", 'آج کا منافع'),
            value: amt('profit', s.profit!),
            hint: Loc.t('sale − cost', 'سیل − لاگت'),
            fg: p.flatTealFg,
            bg: p.flatTealBg,
            onTap: () => _tapAmount(hide, 'profit', openReport))
      else
        DashStatCard(
            icon: Icons.warning_amber_rounded,
            label: Loc.t('Low stock', 'کم سٹاک'),
            value: '$_lowStock',
            hint: Loc.t('items', 'آئٹمز'),
            fg: p.flatAmberFg,
            bg: p.flatAmberBg,
            onTap: () => _push(const StockReportScreen(lowStockOnly: true))),
      DashStatCard(
          icon: Icons.south_west,
          label: Loc.t("You'll get", 'آپ کو ملنا ہے'),
          value: amt('get', _toGet),
          hint: Loc.t('from customers', 'کسٹمرز سے'),
          fg: _DashboardScreenState._partyGreen,
          bg: AppTone.good.bg,
          onTap: () => _tapAmount(hide, 'get', openParties)),
      DashStatCard(
          icon: Icons.north_east,
          label: Loc.t("You'll give", 'آپ کو دینا ہے'),
          value: amt('give', _toGive),
          hint: Loc.t('to suppliers', 'سپلائرز کو'),
          fg: _DashboardScreenState._partyRed,
          bg: AppTone.bad.bg,
          onTap: () => _tapAmount(hide, 'give', openParties)),
    ];
    final cols = width >= 600 ? 4 : 2;
    final w = (width - (cols - 1) * 12) / cols;
    return Wrap(spacing: 12, runSpacing: 12, children: [for (final c in cards) SizedBox(width: w, child: c)]);
  }

  /// Fauri button: Purchase / Payment Received / Payment Made / Expense (ijazat ke mutabiq — wahi _quickActions se).
  Widget _boardQuickRow(AppPalette p) {
    final byName = {for (final a in _quickActions(p)) a.en: a};
    Widget b(String key, IconData icon, String en, String ur) {
      final a = byName[key];
      if (a == null) return const SizedBox.shrink();
      return OutlinedButton.icon(
        style: OutlinedButton.styleFrom(foregroundColor: dashBrand(p), side: BorderSide(color: p.border)),
        onPressed: () {
          final open = a.open;
          if (a.onTap != null) {
            a.onTap!();
          } else if (open != null) {
            _push(open());
          }
        },
        icon: Icon(icon, size: 18),
        label: Text(Loc.t(en, ur)),
      );
    }

    return Wrap(spacing: 10, runSpacing: 8, children: [
      b('Purchase', Icons.inventory_2_outlined, 'Purchase', 'خریداری'),
      b('Payment\nReceived', Icons.south_west, 'Payment Received', 'ادائیگی وصول'),
      b('Payment\nMade', Icons.north_east, 'Payment Made', 'ادائیگی ادا'),
      if (Permissions.can('expense'))
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: dashBrand(p), side: BorderSide(color: p.border)),
          onPressed: () => _push(const PermissionGuard(permission: 'expense', child: ExpenseScreen())),
          icon: const Icon(Icons.receipt_outlined, size: 18),
          label: Text(Loc.t('Expense', 'خرچہ')),
        ),
    ]);
  }

  List<Widget> _boardChartAndLive(AppPalette p, double w) {
    final b = _board;
    final beside = w >= 600;
    final chart = !DashboardBoardRepository.canSeePeriods
        ? null
        : DashPanel(
            title: Loc.t('SALE VS EXPENSES', 'سیل اور اخراجات'),
            subtitle: Loc.t('Tap the chart for exact figures', 'اصل رقم کے لیے چارٹ دبائیں'),
            trailing: DashPeriodPicker(value: _period, onChanged: _setPeriod),
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: b == null
                ? const SizedBox(height: 250, child: Center(child: CircularProgressIndicator()))
                : DashChart(data: b, height: beside ? 300 : 210),
          );
    final live = !DashboardBoardRepository.canSeeLive
        ? null
        : DashPanel(
            title: Loc.t('Live Sales', 'تازہ سیل'),
            padding: EdgeInsets.zero,
            child: DashLiveSales(sales: b?.live ?? const [], onOpen: () => _push(const SaleHistoryScreen())),
          );
    if (beside && chart != null && live != null) {
      return [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: chart),
          const SizedBox(width: 14),
          SizedBox(width: w >= 940 ? 330 : 240, child: live),
        ]),
      ];
    }
    return [
      if (chart != null) chart,
      if (chart != null && live != null) const SizedBox(height: 14),
      if (live != null) live,
    ];
  }

  Future<void> _setPeriod(DashPeriod v) async {
    _set(() => _period = v);
    try {
      final b = await DashboardBoardRepository.instance.load(v);
      if (mounted && _period == v) _set(() => _board = b);
    } catch (e, st) {
      ErrorLog.note('dashboard board', e, st);
    }
  }
}
