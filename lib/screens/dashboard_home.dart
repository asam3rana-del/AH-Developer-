part of 'dashboard_screen.dart';

/// PREMIUM (Executive) phone Dashboard — upar salaam + dukaan, search, "Aaj ka hisaab" (Sale / Munafa / Lene /
/// Dene — upar Munafa / Lene / Dene, neeche Aaj ki sale; Settings ke mutabiq chhupe, card tap se dikhen), bara "Nayi Sale" button (lamba dabane par Quick
/// Sale; sale par % nahi), chhoti Wasooli patti (khol kar poora card), 9 fauri kaam (Daily Report samet) + "Mazeed" button.
/// Rang palette se — Light / Dark / Premium teeno mein chalta hai; Premium mein sunehri.
extension _DashboardHome on _DashboardScreenState {
  // Grid mein ye (is tarteeb se); Sale / Quick Sale bare button mein; baqi "Mazeed" sheet mein.
  static const _primary = <String>[
    'Purchase',
    'Payment\nReceived',
    'Payment\nMade',
    'Collection',
    'Customers &\nSuppliers',
    'Items',
    'Daily Report',
    'Low Stock',
    'Daily Bills', // Reports ki jagah (Reports ab "Mazeed" mein)
  ];
  static const _inHero = {'Sale', 'Quick Sale'};

  Widget _homeBody(AppPalette p, MediaQueryData mq) {
    final all = _quickActions(p);
    final byName = {for (final a in all) a.en: a};
    final primary = [for (final n in _primary) if (byName[n] != null) byName[n]!];
    final more = [for (final a in all) if (!_inHero.contains(a.en) && !_primary.contains(a.en)) a];
    final cols = mq.size.width >= 600 ? 4 : 3;
    return Scaffold(
      backgroundColor: p.bg,
      body: RefreshIndicator(
        onRefresh: _refresh,
        color: p.accent,
        child: ListView(
          padding: EdgeInsets.fromLTRB(18, mq.padding.top + 18, 18, 28 + mq.padding.bottom),
          children: [
            _homeHeader(p),
            const SizedBox(height: 16),
            _searchBar(p),
            if (_query.isNotEmpty) _unifiedResults(p),
            const SizedBox(height: 20),
            ValueListenableBuilder<bool>(
              valueListenable: DashboardPrefs.hideAmounts,
              builder: (_, hide, __) => _todayBlock(p, hide),
            ),
            const SizedBox(height: 14),
            _saleButton(p),
            if (_focus != null || (_wasooli?.total ?? 0) > 0) ...[
              const SizedBox(height: 14),
              _wasooliStrip(p),
            ],
            if (_ordersToday.isNotEmpty) ...[
              const SizedBox(height: 10),
              _ordersStrip(p),
            ],
            if (_laterCount > 0) ...[
              const SizedBox(height: 10),
              _laterStrip(p),
            ],
            if (_laterInCount > 0) ...[
              const SizedBox(height: 10),
              _laterInStrip(p),
            ],
            if (_dbProblems != null) ...[
              const SizedBox(height: 10),
              _dbHealthStrip(p),
            ],
            if (_drift > 0) ...[
              const SizedBox(height: 10),
              _driftStrip(p),
            ],
            const SizedBox(height: 22),
            _homeLabel(p, Loc.t('QUICK ACTIONS', 'فوری کام')),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                mainAxisExtent: 96.0 * mq.textScaler.scale(1).clamp(1.0, 1.4).toDouble(),
              ),
              itemCount: primary.length,
              itemBuilder: (_, i) => _homeTile(p, primary[i]),
            ),
            if (more.isNotEmpty) ...[
              const SizedBox(height: 10),
              // "Mazeed": grid ke neeche poori chaurai — 9 tiles (3 x 3) barabar rahein.
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.premium ? p.accent : p.navyInk,
                  side: BorderSide(color: p.premium ? p.accent.withValues(alpha: 0.35) : p.border),
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                onPressed: () => _openMore(p, more),
                icon: const Icon(Icons.grid_view_rounded, size: 18),
                label: Text(Loc.t('More', 'مزید'), style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
            if (_pending > 0) _syncPendingLabel(),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────── header

  Widget _homeHeader(AppPalette p) {
    final role = Session.role;
    final roleLabel = role.isEmpty ? '' : role[0].toUpperCase() + role.substring(1);
    final user = Session.username ?? '';
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            user.isEmpty ? Loc.t('Assalam-o-Alaikum', 'السلام علیکم') : '${Loc.t('Assalam-o-Alaikum', 'السلام علیکم')}, $user',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: p.textMuted, letterSpacing: 0.3),
          ),
          const SizedBox(height: 4),
          Text(
            _shopName.isEmpty ? _DashboardScreenState._defaultShopName : _shopName,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 23,
              height: 1.15,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.2,
              color: p.premium ? p.accent : p.textDark,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${_dateLine(DateTime.now())}${roleLabel.isEmpty ? '' : '  ·  $roleLabel'}',
            style: TextStyle(fontSize: 12.5, color: p.textMuted),
          ),
        ]),
      ),
      const SizedBox(width: 10),
      _ringButton(p, Icons.swap_horiz, Loc.t('Switch user', 'یوزر تبدیل کریں'), _openQuickSwitch),
      const SizedBox(width: 8),
      _homeSyncButton(p),
      const SizedBox(width: 8),
      _ringButton(p, Icons.settings_outlined, Loc.t('Settings', 'سیٹنگز'), () => _push(const SettingsScreen())),
    ]);
  }

  /// Gol button: sunehri (premium) / navy-ink kinara, card ka rang.
  Widget _ringButton(AppPalette p, IconData icon, String tooltip, VoidCallback? onTap, {Widget? child}) {
    final edge = p.premium ? p.accent.withValues(alpha: 0.35) : p.border;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: p.cardWhite,
        shape: CircleBorder(side: BorderSide(color: edge)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: child ?? Icon(icon, size: 19, color: p.premium ? p.accent : p.navyInk),
          ),
        ),
      ),
    );
  }

  Widget _homeSyncButton(AppPalette p) {
    final fg = p.premium ? p.accent : p.navyInk;
    return _ringButton(
      p,
      Icons.sync,
      Loc.t('Sync now', 'ابھی سنک کریں'),
      _syncing ? null : _syncNow,
      child: Stack(alignment: Alignment.center, children: [
        _syncing
            ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
            : Icon(Icons.sync, size: 19, color: fg),
        if (_pending > 0 && !_syncing)
          Positioned(
            top: 9,
            right: 9,
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: _DashboardScreenState._partyRed,
                shape: BoxShape.circle,
                border: Border.all(color: p.cardWhite, width: 1.5),
              ),
            ),
          ),
      ]),
    );
  }

  String _dateLine(DateTime d) {
    const enDays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    const urDays = ['پیر', 'منگل', 'بدھ', 'جمعرات', 'جمعہ', 'ہفتہ', 'اتوار'];
    const enMonths = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    const urMonths = [
      'جنوری', 'فروری', 'مارچ', 'اپریل', 'مئی', 'جون',
      'جولائی', 'اگست', 'ستمبر', 'اکتوبر', 'نومبر', 'دسمبر',
    ];
    final i = d.weekday - 1;
    final m = d.month - 1;
    return Loc.isUrdu ? '${urDays[i]}، ${d.day} ${urMonths[m]}' : '${enDays[i]}, ${d.day} ${enMonths[m]}';
  }

  Widget _homeLabel(AppPalette p, String text) => Padding(
        padding: const EdgeInsetsDirectional.only(start: 2),
        child: Text(text,
            style: TextStyle(fontSize: 11.5, letterSpacing: 1.4, fontWeight: FontWeight.w800, color: p.textMuted)),
      );

  // ─────────────────────────────── aaj ka hisaab

  bool _isHidden(bool hide, String key) => hide && !_shown.contains(key);

  /// Chhupi raqam par tap => dikhao / phir chhupao. Setting band ho (sab dikhta) to tap => us ki screen.
  void _tapAmount(bool hide, String key, VoidCallback open) {
    if (!hide) {
      open();
      return;
    }
    _set(() => _shown.contains(key) ? _shown.remove(key) : _shown.add(key));
  }

  Widget _todayBlock(AppPalette p, bool hide) {
    final s = _summary;
    final keys = ['sale', 'get', 'give'];
    final saleLabel = Loc.t("Today's sale", 'آج کی سیل');
    final allShown = keys.every(_shown.contains);
    void openReport() {
      if (Permissions.can('reports_summary')) _push(const DailyReportScreen());
    }

    void openParties() => _push(const PartyDashboardScreen());

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: _homeLabel(p, Loc.t("TODAY'S ACCOUNT", 'آج کا حساب'))),
        if (hide)
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: p.premium ? p.accent : p.navyInk,
              minimumSize: const Size(44, 36),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              shape: StadiumBorder(side: BorderSide(color: p.premium ? p.accent.withValues(alpha: 0.35) : p.border)),
            ),
            onPressed: () => _set(() {
              if (allShown) {
                _shown.clear();
              } else {
                _shown.addAll(keys);
              }
            }),
            icon: Icon(allShown ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 16),
            label: Text(allShown ? Loc.t('Hide all', 'سب چھپاؤ') : Loc.t('Show all', 'سب دکھاؤ'),
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          ),
      ]),
      const SizedBox(height: 10),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Aaj ki sale: baqi do jaisa chhota card (pehle bara card tha). Munafa Dashboard par nahi.
        Expanded(
          child: _miniCard(
            p,
            label: '$saleLabel · ${s.bills}',
            icon: Icons.point_of_sale,
            iconBg: p.flatTealBg,
            iconFg: p.flatTealFg,
            value: s.sale,
            valueColor: p.textDark,
            hidden: _isHidden(hide, 'sale'),
            onTap: () => _tapAmount(hide, 'sale', openReport),
            onLongPress: openReport,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _miniCard(
            p,
            label: Loc.t('To get', 'لینے ہیں'),
            icon: Icons.south_west,
            iconBg: p.flatBlueBg,
            iconFg: p.flatBlueFg,
            value: _toGet,
            valueColor: p.textDark,
            hidden: _isHidden(hide, 'get'),
            onTap: () => _tapAmount(hide, 'get', openParties),
            onLongPress: openParties,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _miniCard(
            p,
            label: Loc.t('To give', 'دینے ہیں'),
            icon: Icons.north_east,
            iconBg: p.flatCoralBg,
            iconFg: p.flatCoralFg,
            value: _toGive,
            valueColor: p.textDark,
            hidden: _isHidden(hide, 'give'),
            onTap: () => _tapAmount(hide, 'give', openParties),
            onLongPress: openParties,
          ),
        ),
      ]),
    ]);
  }

  Widget _miniCard(
    AppPalette p, {
    required String label,
    required IconData icon,
    required Color iconBg,
    required Color iconFg,
    required double value,
    required Color valueColor,
    required bool hidden,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
  }) {
    return Material(
      color: p.cardWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: p.border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 98),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(9)),
                child: Icon(icon, size: 16, color: iconFg),
              ),
              const SizedBox(height: 8),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  hidden ? 'Rs ••••' : rsText(value),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: hidden ? p.textMuted : valueColor,
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────── Nayi Sale

  Widget _saleButton(AppPalette p) {
    final bg = p.premium ? p.accent : p.teal;
    final fg = p.premium ? p.onAccent : Colors.white;
    final chip = p.premium ? p.onAccent : Colors.white.withValues(alpha: 0.18);
    final chipFg = p.premium ? p.accent : Colors.white;
    return Semantics(
      button: true,
      label: Loc.t('New sale. Long press for quick sale', 'نئی سیل۔ کوئیک سیل کے لیے دیر تک دبائیں'),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _push(const SaleScreen()),
          onLongPress: () => _push(const SaleScreen(openQuickSale: true)),
          child: Container(
            constraints: const BoxConstraints(minHeight: 70),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: chip, borderRadius: BorderRadius.circular(14)),
                child: Icon(Icons.shopping_cart_outlined, color: chipFg, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(Loc.t('New Sale', 'نئی سیل'),
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: fg)),
                  const SizedBox(height: 2),
                  Text(Loc.t('Long press: Quick Sale', 'دیر تک دبائیں: کوئیک سیل'),
                      style: TextStyle(fontSize: 12.5, color: fg.withValues(alpha: 0.75))),
                ]),
              ),
              Icon(Icons.add_rounded, color: fg, size: 26),
            ]),
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────── Wasooli patti

  Widget _wasooliStrip(AppPalette p) {
    final w = _wasooli ?? WasooliProgress.empty;
    final accent = p.premium ? p.accent : p.flatAmberFg;
    return Container(
      decoration: BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border),
      ),
      child: Column(children: [
        InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _set(() => _wasooliOpen = !_wasooliOpen),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text(Loc.t("Today's collection", 'آج کی وصولی'),
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.textDark)),
                    ),
                    Text(
                      w.total == 0
                          ? Loc.t('Nothing due', 'کچھ نہیں')
                          : '${w.done} / ${w.total} ${Loc.t('parties', 'پارٹیاں')}',
                      style: TextStyle(fontSize: 12.5, color: p.textMuted),
                    ),
                    Icon(_wasooliOpen ? Icons.expand_less : Icons.expand_more, size: 20, color: p.textMuted),
                  ]),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: w.fraction,
                      minHeight: 6,
                      color: accent,
                      backgroundColor: p.border,
                    ),
                  ),
                ]),
              ),
              const SizedBox(width: 12),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: accent,
                  side: BorderSide(color: accent),
                  minimumSize: const Size(64, 44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => _push(const WasooliRunScreen()),
                child: Text(Loc.t('Start', 'شروع')),
              ),
            ]),
          ),
        ),
        if (_wasooliOpen && _focus != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: TodaysCollectionCard(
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
          ),
      ]),
    );
  }

  /// Admin: kuch parties ka STORED balance asal ledger (bills + payments) se farq. Screens par baqaya ledger se hi
  /// dikhta hai (sahi), lekin stored number sync / purane hisaab mein jata hai — ek tap mein theek.
  /// Database file mein kharabi (quick_check) — sab se pehle backup, phir support.
  Widget _dbHealthStrip(AppPalette p) => Material(
        color: AppTone.bad.bg,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(Loc.t('Database problem', 'ڈیٹا بیس میں خرابی')),
              content: SingleChildScrollView(
                child: Text(
                  '${Loc.t('The data file has a problem. Take a backup NOW (Settings > Backup), keep using carefully and contact support.', 'ڈیٹا فائل میں خرابی ہے۔ ابھی بیک اپ لیں (Settings > Backup)، احتیاط سے چلائیں اور سپورٹ سے رابطہ کریں۔')}\n\n${(_dbProblems ?? const []).join('\n')}',
                ),
              ),
              actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('OK', 'ٹھیک ہے')))],
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(children: [
              Icon(Icons.warning_amber_rounded, color: AppTone.bad.fg),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  Loc.t('Database problem — take a backup now', 'ڈیٹا بیس میں خرابی — ابھی بیک اپ لیں'),
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTone.bad.fg),
                ),
              ),
              Icon(Icons.chevron_right, color: AppTone.bad.fg),
            ]),
          ),
        ),
      );

  Widget _driftStrip(AppPalette p) => Material(
        color: p.flatCoralBg,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          child: Row(children: [
            Icon(Icons.rule, color: p.flatCoralFg),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                Loc.t('Balance check: $_drift part(ies) need fixing', 'حساب چیک: $_drift پارٹی کا بیلنس ٹھیک کرنا ہے'),
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.flatCoralFg),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: p.flatCoralFg, minimumSize: const Size(64, 44)),
              onPressed: () async {
                try {
                  final r = await PartyRepository.instance.recalculateBalances();
                  _toast(Loc.t('Fixed: ${r.customersFixed + r.suppliersFixed}', 'ٹھیک ہو گئے: ${r.customersFixed + r.suppliersFixed}'));
                } catch (e) {
                  _toast('$e');
                }
                await _refresh();
              },
              child: Text(Loc.t('Fix', 'ٹھیک کریں'), style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ]),
        ),
      );

  /// Customers ka "baad mein dena" maal baqi — bhoolna nahi (tap => list).
  Widget _laterStrip(AppPalette p) => Material(
        color: p.flatAmberBg,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _push(const LaterGoodsScreen()),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(children: [
              Icon(Icons.inventory_2_outlined, color: p.flatAmberFg),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  Loc.t('Goods to give: $_laterCount item(s)', 'باقی مال دینا ہے: $_laterCount آئٹم'),
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.flatAmberFg),
                ),
              ),
              Icon(Icons.chevron_right, color: p.flatAmberFg),
            ]),
          ),
        ),
      );

  /// Advance wale orders jo AAJ dene hain — "kis ka order kis din" bhoolein nahi. Tap => Orders.
  Widget _ordersStrip(AppPalette p) {
    final n = _ordersToday.length;
    final names = orderAlertBody(_ordersToday, maxNames: 3);
    return Material(
      color: AppTone.warn.bg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _push(const CustomerOrdersScreen()),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(children: [
            Icon(Icons.local_shipping_outlined, color: AppTone.warn.fg),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(Loc.t('Orders to deliver today: $n', 'آج آرڈر دینے ہیں: $n'),
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTone.warn.fg)),
                Text(names,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: AppTone.warn.fg)),
              ]),
            ),
            Icon(Icons.chevron_right, color: AppTone.warn.fg),
          ]),
        ),
      ),
    );
  }

  /// Suppliers se abhi na mila maal ("Baad mein aayega") — tap => list.
  Widget _laterInStrip(AppPalette p) => Material(
        color: AppTone.info.bg,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _push(const PurchaseLaterScreen()),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(children: [
              Icon(Icons.local_shipping_outlined, color: AppTone.info.fg),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  Loc.t('Goods to receive: $_laterInCount item(s)', 'مال آنا باقی: $_laterInCount آئٹم'),
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTone.info.fg),
                ),
              ),
              Icon(Icons.chevron_right, color: AppTone.info.fg),
            ]),
          ),
        ),
      );

  // ─────────────────────────────── fauri kaam

  Widget _homeTile(AppPalette p, _Action a) {
    final iconBg = p.premium ? p.accentSoft : a.bg;
    final iconFg = p.premium ? p.accent : a.fg;
    final edge = p.border;
    return Material(
      color: p.cardWhite,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: edge)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _run(a),
        child: Stack(children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(13)),
                  child: Icon(a.icon, size: 20, color: iconFg),
                ),
                const SizedBox(height: 8),
                Text(
                  Loc.t(a.en, a.ur).replaceAll('\n', ' '),
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, height: 1.2, fontWeight: FontWeight.w700, color: p.textDark),
                ),
              ]),
            ),
          ),
          if (a.badge > 0)
            PositionedDirectional(
              top: 7,
              end: 8,
              child: Container(
                constraints: const BoxConstraints(minWidth: 20),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: p.premium ? p.accent : _DashboardScreenState._partyRed,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  a.badge > 99 ? '99+' : '${a.badge}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: p.premium ? p.onAccent : Colors.white,
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  /// "Mazeed": baqi kaam (Daily Bills, Amanat, Backup, Day book, Logout …) neeche sheet mein.
  Future<void> _openMore(AppPalette p, List<_Action> more) async {
    final picked = await showModalBottomSheet<_Action>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), children: [
          for (final a in more)
            ListTile(
              leading: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: p.premium ? p.accentSoft : a.bg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(a.icon, size: 19, color: p.premium ? p.accent : a.fg),
              ),
              title: Text(Loc.t(a.en, a.ur).replaceAll('\n', ' ')),
              subtitle: Text(Loc.t(a.subEn, a.subUr)),
              onTap: () => Navigator.pop(ctx, a),
            ),
        ]),
      ),
    );
    if (picked != null && mounted) _run(picked);
  }
}
