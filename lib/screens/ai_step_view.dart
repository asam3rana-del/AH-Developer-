import 'package:flutter/material.dart';

import '../models/product.dart';
import '../services/ai_memory.dart';
import '../services/voice_input.dart';
import '../theme/theme_manager.dart';
import '../utils/command_parse.dart';
import '../utils/loc.dart';
import '../utils/money_format.dart';
import '../utils/rate_mode.dart';
import '../utils/sale_cart.dart' show defaultUnitFor, formatQty, formatAmount;
import '../utils/voice_parse.dart' show mostlyUrduNames, voiceScore;
import '../widgets/app_ui.dart';
import 'sale_screen.dart';

/// HANNA AI — QADAM BA QADAM (Dec 16): ek lamba jumla nahi. 1) customer bolein => qareeb ke naam, tap.
/// 2) ek ek item bolein => 3 milte julte, tap (pakka ho to khud judta hai). 3) Sale mein kholein.
/// Har qadam par sirf ek list (customers YA items) se milan — mic ki galti ek tap se theek.
/// Jo tap kiya woh AiMemory mein yaad: agli dafa wahi galat suna lafz seedha sahi naam.
class AiStepView extends StatefulWidget {
  final List<Product> products;
  final List<String> customers;
  final Map<String, String> customerRateType; // naam (lowercase) => rateType
  final List<String> recentCustomers; // haal ki sale wale — pehle qadam par ek tap
  final VoidCallback onReload;
  const AiStepView(
      {super.key,
      required this.products,
      required this.customers,
      required this.customerRateType,
      this.recentCustomers = const [],
      required this.onReload});

  @override
  State<AiStepView> createState() => _AiStepViewState();
}

class _AiStepViewState extends State<AiStepView> {
  final _ctrl = TextEditingController();

  /// null = abhi chuna nahi; '' = walk-in.
  String? _party;
  RateMode _mode = RateMode.retail;
  String _heard = ''; // aakhri suna hua (party / item)
  List<String> _partyChoices = const [];
  ItemGuess? _guess;

  /// Ek saath kai item bole — jo pakke nahi, woh ek ek kar ke yahan se aate hain.
  final _pending = <ItemGuess>[];

  /// Customer wale qadam par poora jumla ("Qasir ko 2 kilo patte") — items customer chunne ke baad.
  String? _itemsAfterParty;
  final _lines = <CmdItem>[];
  String? _note;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ input

  Future<void> _mic() async {
    final heard = await VoiceInput.listen(context,
        urdu: mostlyUrduNames(_party == null ? widget.customers : widget.products.map((p) => p.name)));
    if (heard.isNotEmpty) await _input(heard);
  }

  Future<void> _input(List<String> heard) async {
    final said = heard.where((h) => h.trim().isNotEmpty).toList();
    if (said.isEmpty) return;
    _ctrl.clear();
    final learned = await AiMemory.load();
    if (!mounted) return;
    if (_party == null) {
      // Poora jumla bola ("Qasir ko 2 kilo patte") => customer alag, items baad mein khud.
      final split = splitPartySentence(said.first);
      final partyHeard = split == null ? said : [split.$1];
      final spoken = spokenPartyText(partyHeard.first);
      final choices = rankPartyNames(partyHeard, widget.customers, learned: learned);
      setState(() {
        _heard = spoken;
        _partyChoices = choices;
        _itemsAfterParty = split?.$2;
        _note = choices.isEmpty
            ? Loc.t('No customer like "$spoken" — tap Walk-in, a new name, or search the list.',
                '"$spoken" جیسا کوئی کسٹمر نہیں — واک اِن، نیا نام، یا لسٹ سے تلاش کریں۔')
            : null;
      });
      // Seekha hua naam => seedha chun lo.
      final taught = learned['p:${learnKey(spoken)}'];
      if (taught != null && choices.isNotEmpty && choices.first == taught) _pickParty(taught, learn: false);
      return;
    }
    _takeItems(guessItemsText(said, widget.products, learned: learned), said.first);
  }

  /// Bole hue items: pakke khud bill mein, baqi ek ek kar ke tap ke liye; na mile wale note mein.
  void _takeItems(List<ItemGuess> guesses, String heardText) {
    final missing = <String>[];
    final unsure = <ItemGuess>[];
    final auto = <CmdItem>[];
    for (final g in guesses) {
      if (g.ranked.isEmpty) {
        missing.add(g.query);
      } else if (g.confident) {
        auto.add(g.pick(g.ranked.first.$1));
      } else {
        unsure.add(g);
      }
    }
    if (guesses.isEmpty) missing.add(heardText);
    setState(() {
      _lines.addAll(auto);
      _pending.addAll(unsure);
      _guess ??= _pending.isNotEmpty ? _pending.removeAt(0) : null;
      _note = missing.isEmpty
          ? null
          : Loc.t('Not found: ${missing.join(', ')} — say again or search the list.',
              'نہیں ملا: ${missing.join('، ')} — دوبارہ بولیں یا لسٹ سے تلاش کریں۔');
    });
  }

  void _pickParty(String name, {bool learn = true}) {
    if (learn && _heard.isNotEmpty && name.isNotEmpty) AiMemory.rememberParty(_heard, name);
    final t = widget.customerRateType[name.trim().toLowerCase()] ?? '';
    final after = _itemsAfterParty;
    setState(() {
      _party = name;
      _mode = t.isEmpty ? RateMode.retail : rateModeFromString(t);
      _partyChoices = const [];
      _note = null;
      _heard = '';
      _itemsAfterParty = null;
    });
    if (after != null && after.trim().isNotEmpty) {
      AiMemory.load().then((learned) {
        if (mounted) _takeItems(guessItemsText([after], widget.products, learned: learned), after);
      });
    }
  }

  void _nextGuess() => _guess = _pending.isNotEmpty ? _pending.removeAt(0) : null;

  void _addItem(Product p, {bool learn = true}) {
    final g = _guess;
    if (g == null) return;
    if (learn) AiMemory.rememberItem(g.query, p.barcode);
    setState(() {
      _lines.add(g.pick(p));
      _nextGuess();
    });
  }

  void _skipGuess() => setState(_nextGuess);

  /// Teeno andaaze ghalat => poori list mein se dhoondo (customer ya item). Chuna hua bhi yaad.
  Future<void> _searchList({required bool customers}) async {
    final names = customers ? widget.customers : [for (final p in widget.products) p.name];
    final picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _SearchSheet(
        title: customers ? Loc.t('Choose customer', 'کسٹمر چنیں') : Loc.t('Choose item', 'آئٹم چنیں'),
        names: names,
        initial: customers ? _heard : (_guess?.query ?? ''),
      ),
    );
    if (picked == null || !mounted) return;
    if (customers) {
      _pickParty(names[picked]);
      return;
    }
    final p = widget.products[picked];
    if (_guess != null) {
      _addItem(p);
    } else {
      setState(() => _lines.add(CmdItem(p, 1, null, null, '')));
    }
  }

  /// Miqdaar par tap => seedha number likho.
  Future<void> _typeQty(int i) async {
    final it = _lines[i];
    final ctrl = TextEditingController(text: formatQty(it.qty));
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${it.product.name} (${_unitOf(it)})'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onSubmitted: (t) => Navigator.of(ctx).pop(double.tryParse(t.trim())),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(Loc.t('Cancel', 'منسوخ'))),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(double.tryParse(ctrl.text.trim())), child: Text(Loc.t('OK', 'ٹھیک'))),
        ],
      ),
    );
    ctrl.dispose();
    if (v == null || !mounted) return;
    setState(() {
      if (v <= 0.0001) {
        _lines.removeAt(i);
      } else {
        _lines[i] = CmdItem(it.product, v, it.unit, it.rate, it.heard, spokenUnit: it.spokenUnit);
      }
    });
  }

  void _changeQty(int i, int dir) {
    final it = _lines[i];
    final step = it.qty >= 1 ? 1.0 : 0.25;
    final q = it.qty + dir * step;
    setState(() {
      if (q <= 0.0001) {
        _lines.removeAt(i);
      } else {
        _lines[i] = CmdItem(it.product, q, it.unit, it.rate, it.heard, spokenUnit: it.spokenUnit);
      }
    });
  }

  Future<void> _open() async {
    final party = _party ?? '';
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => SaleScreen(initialCustomer: party, aiItems: List.of(_lines), aiRateMode: _mode)));
    if (!mounted) return;
    setState(() {
      _party = null;
      _lines.clear();
      _guess = null;
      _pending.clear();
      _note = null;
    });
    widget.onReload();
  }

  // ------------------------------------------------------------------ helpers

  String _unitOf(CmdItem it) => it.unit ?? defaultUnitFor(it.product);
  double _rateOf(CmdItem it) =>
      (it.rate ?? 0) > 0 ? it.rate! : it.product.fromPrimaryUnitRate(basePriceFor(it.product, _mode), _unitOf(it));

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final total = _lines.fold<double>(0, (s, it) => s + _rateOf(it) * it.qty);
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 12), children: [
          _stepLabel('1', Loc.t('Customer', 'کسٹمر')),
          _partyBox(p),
          if (_party != null) ...[
            const SizedBox(height: 14),
            _stepLabel('2', Loc.t('Say one item — tap the right one', 'ایک آئٹم بولیں — صحیح والا دبائیں')),
            _guessBox(p),
          ],
          if (_note != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_note!, style: TextStyle(color: p.orange, fontSize: AppText.small)),
            ),
          if (_lines.isNotEmpty) ...[
            const SizedBox(height: 14),
            _stepLabel('3', Loc.t('Bill', 'بل')),
            _billBox(p, total),
          ],
        ]),
      ),
      _inputBar(p),
    ]);
  }

  Widget _stepLabel(String n, String text) {
    final p = ThemeManager.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text('$n · $text', style: TextStyle(color: p.textMuted, fontSize: AppText.small, fontWeight: FontWeight.w600)),
    );
  }

  BoxDecoration _box(AppPalette p, {bool gold = false}) => BoxDecoration(
        color: p.cardWhite,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: gold ? AppBrand.champagne : p.border, width: gold ? 1.5 : 1),
      );

  Widget _partyBox(AppPalette p) {
    if (_party != null) {
      final modeLabel = switch (_mode) {
        RateMode.shopkeeper => Loc.t('Shopkeeper', 'دکاندار'),
        RateMode.wholesale => Loc.t('Wholesale', 'تھوک'),
        RateMode.retail => Loc.t('Retail', 'پرچون'),
      };
      return Container(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        decoration: _box(p, gold: true),
        child: Row(children: [
          Icon(Icons.person_rounded, color: AppBrand.primary, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(_party!.isEmpty ? Loc.t('Walk-in', 'واک اِن') : _party!,
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: AppText.body, color: p.textDark)),
          ),
          PopupMenuButton<RateMode>(
            tooltip: Loc.t('Rate', 'ریٹ'),
            initialValue: _mode,
            onSelected: (m) => setState(() => _mode = m),
            itemBuilder: (_) => [
              PopupMenuItem(value: RateMode.retail, child: Text(Loc.t('Retail', 'پرچون'))),
              PopupMenuItem(value: RateMode.wholesale, child: Text(Loc.t('Wholesale', 'تھوک'))),
              PopupMenuItem(value: RateMode.shopkeeper, child: Text(Loc.t('Shopkeeper', 'دکاندار'))),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Text('$modeLabel ▾', style: TextStyle(color: p.textMuted, fontSize: AppText.small)),
            ),
          ),
          IconButton(
            tooltip: Loc.t('Change customer', 'کسٹمر بدلیں'),
            icon: Icon(Icons.close_rounded, color: p.textMuted),
            onPressed: () => setState(() => _party = null),
          ),
        ]),
      );
    }
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: _box(p),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            _heard.isEmpty
                ? Loc.t('Say the customer\'s name (or tap Walk-in)', 'کسٹمر کا نام بولیں (یا واک اِن دبائیں)')
                : Loc.t('Heard "$_heard" — tap the right one', '"$_heard" سنا — صحیح نام دبائیں'),
            style: TextStyle(color: p.textMuted, fontSize: AppText.small)),
        const SizedBox(height: 8),
        for (final n in _partyChoices)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _choiceTile(p, n, '', () => _pickParty(n), first: n == _partyChoices.first),
          ),
        if (_heard.isEmpty && widget.recentCustomers.isNotEmpty) ...[
          Text(Loc.t('Recent:', 'حالیہ:'), style: TextStyle(color: p.textMuted, fontSize: AppText.caption)),
          const SizedBox(height: 4),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final n in widget.recentCustomers)
              ActionChip(
                label: Text(n),
                side: BorderSide(color: AppBrand.champagne),
                onPressed: () => _pickParty(n, learn: false),
              ),
          ]),
          const SizedBox(height: 8),
        ],
        Wrap(spacing: 8, runSpacing: 6, children: [
          ActionChip(
            avatar: const Icon(Icons.directions_walk_rounded, size: 18),
            label: Text(Loc.t('Walk-in', 'واک اِن')),
            onPressed: () => _pickParty('', learn: false),
          ),
          ActionChip(
            avatar: const Icon(Icons.search_rounded, size: 18),
            label: Text(Loc.t('Search list', 'لسٹ میں تلاش')),
            onPressed: () => _searchList(customers: true),
          ),
          if (_heard.isNotEmpty)
            ActionChip(
              avatar: const Icon(Icons.person_add_alt_rounded, size: 18),
              label: Text(Loc.t('New: $_heard', 'نیا: $_heard')),
              onPressed: () => _pickParty(_heard, learn: false),
            ),
        ]),
      ]),
    );
  }

  Widget _choiceTile(AppPalette p, String title, String trailing, VoidCallback onTap, {bool first = false}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: first ? AppBrand.champagne : p.border, width: first ? 1.5 : 1),
          ),
          child: Row(children: [
            Expanded(
                child: Text(title,
                    style: TextStyle(fontSize: AppText.body, fontWeight: FontWeight.w600, color: p.textDark))),
            if (trailing.isNotEmpty) Text(trailing, style: TextStyle(color: p.textMuted, fontSize: AppText.small)),
          ]),
        ),
      ),
    );
  }

  Widget _guessBox(AppPalette p) {
    final g = _guess;
    if (g == null) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: _box(p),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              Loc.t('Press the mic and say e.g. "supari aadha kilo" or "2 kilo cheeni aur 1 kilo daal"',
                  'مائیک دبا کر بولیں، مثلاً "سپاری آدھا کلو" یا "2 کلو چینی اور 1 کلو دال"'),
              style: TextStyle(color: p.textMuted, fontSize: AppText.small)),
          const SizedBox(height: 6),
          ActionChip(
            avatar: const Icon(Icons.search_rounded, size: 18),
            label: Text(Loc.t('Search item list', 'آئٹم لسٹ میں تلاش')),
            onPressed: () => _searchList(customers: false),
          ),
        ]),
      );
    }
    final picks = g.ranked.take(3).toList();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: _box(p),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(Loc.t('Heard "${g.query}"', '"${g.query}" سنا'), style: TextStyle(color: p.textMuted, fontSize: AppText.small)),
        const SizedBox(height: 8),
        for (var i = 0; i < picks.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: () {
              final it = g.pick(picks[i].$1);
              final rate = _rateOf(it);
              return _choiceTile(
                  p,
                  picks[i].$1.name,
                  '${formatQty(it.qty)} ${_unitOf(it)}${rate > 0 ? ' · ${rsText(rate * it.qty)}' : ''}',
                  () => _addItem(picks[i].$1),
                  first: i == 0);
            }(),
          ),
        Wrap(spacing: 8, runSpacing: 6, children: [
          ActionChip(
            avatar: const Icon(Icons.search_rounded, size: 18),
            label: Text(Loc.t('None — search list', 'کوئی نہیں — لسٹ میں تلاش')),
            onPressed: () => _searchList(customers: false),
          ),
          ActionChip(
            avatar: const Icon(Icons.skip_next_rounded, size: 18),
            label: Text(_pending.isEmpty
                ? Loc.t('Skip', 'چھوڑیں')
                : Loc.t('Skip (${_pending.length} more)', 'چھوڑیں (${_pending.length} اور)')),
            onPressed: _skipGuess,
          ),
        ]),
      ]),
    );
  }

  Widget _billBox(AppPalette p, double total) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: _box(p),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(height: 3, color: AppBrand.champagne),
        for (var i = 0; i < _lines.length; i++)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
            child: Row(children: [
              Expanded(
                  child: Text(_lines[i].product.name,
                      style: TextStyle(fontWeight: FontWeight.w600, color: p.textDark, fontSize: AppText.body))),
              IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _changeQty(i, -1),
                  icon: const Icon(Icons.remove_circle_outline_rounded)),
              InkWell(
                onTap: () => _typeQty(i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                  child: Text('${formatQty(_lines[i].qty)} ${_unitOf(_lines[i])}',
                      style: TextStyle(
                          fontWeight: FontWeight.w600, color: p.navyInk, decoration: TextDecoration.underline)),
                ),
              ),
              IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _changeQty(i, 1),
                  icon: const Icon(Icons.add_circle_outline_rounded)),
              SizedBox(
                width: 70,
                child: Text(formatAmount(_rateOf(_lines[i]) * _lines[i].qty),
                    textAlign: TextAlign.right, style: TextStyle(color: p.textDark)),
              ),
              IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: Loc.t('Remove', 'ہٹائیں'),
                  onPressed: () => setState(() => _lines.removeAt(i)),
                  icon: Icon(Icons.delete_outline_rounded, color: p.red)),
            ]),
          ),
        Divider(height: 1, color: p.border),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(children: [
            Expanded(child: Text(Loc.t('Total (approx.)', 'کل (اندازاً)'), style: TextStyle(fontWeight: FontWeight.w700, color: p.textDark))),
            Text(rsText(total), style: TextStyle(fontWeight: FontWeight.w800, fontSize: AppText.title, color: AppBrand.primary)),
          ]),
        ),
      ]),
    );
  }

  Widget _inputBar(AppPalette p) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        decoration: BoxDecoration(color: p.cardWhite, border: Border(top: BorderSide(color: p.border))),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Expanded(
              child: TextField(
                controller: _ctrl,
                textInputAction: TextInputAction.send,
                onSubmitted: (v) => _input([v]),
                decoration: InputDecoration(
                  hintText: _party == null
                      ? Loc.t('Customer name…', 'کسٹمر کا نام…')
                      : Loc.t('Item, e.g. 2 kilo cheeni…', 'آئٹم، مثلاً 2 کلو چینی…'),
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                ),
              ),
            ),
            IconButton(
              tooltip: Loc.t('Send', 'بھیجیں'),
              onPressed: () => _input([_ctrl.text]),
              icon: Icon(Icons.send_rounded, color: p.navyInk),
            ),
            if (VoiceInput.supported)
              FilledButton(
                onPressed: _mic,
                style: FilledButton.styleFrom(
                  shape: const CircleBorder(),
                  padding: const EdgeInsets.all(12),
                  backgroundColor: AppBrand.champagne,
                  foregroundColor: AppBrand.onFill(AppBrand.champagne),
                ),
                child: const Icon(Icons.mic_rounded),
              ),
          ]),
          if (_lines.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8, right: 4),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _open,
                  style: FilledButton.styleFrom(backgroundColor: p.navy, foregroundColor: Colors.white),
                  icon: const Icon(Icons.point_of_sale_rounded),
                  label: Text(Loc.t('Open in Sale (${_lines.length})', 'سیل میں کھولیں (${_lines.length})')),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Poori list (customer / item) mein likh kar dhoondo — teeno andaaze ghalat hon tab. Wapas: chune hue ka index.
class _SearchSheet extends StatefulWidget {
  final String title;
  final List<String> names;
  final String initial;
  const _SearchSheet({required this.title, required this.names, this.initial = ''});

  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  late final _q = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  List<int> _hits() {
    final q = _q.text.trim();
    final idx = List<int>.generate(widget.names.length, (i) => i);
    if (q.isEmpty) return idx.take(60).toList();
    final scored = [
      for (final i in idx) (i, widget.names[i].toLowerCase().contains(q.toLowerCase()) ? 2.0 : voiceScore(q, widget.names[i]))
    ]..removeWhere((x) => x.$2 < 0.5);
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final x in scored.take(60)) x.$1];
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final hits = _hits();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.7,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                controller: _q,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: widget.title,
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: VoiceInput.searchMic(context, _q, onChanged: (_) => setState(() {})),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
            Expanded(
              child: hits.isEmpty
                  ? Center(child: Text(Loc.t('Nothing found', 'کچھ نہیں ملا'), style: TextStyle(color: p.textMuted)))
                  : ListView.builder(
                      itemCount: hits.length,
                      itemBuilder: (_, i) => ListTile(
                        title: Text(widget.names[hits[i]], style: TextStyle(color: p.textDark)),
                        onTap: () => Navigator.of(context).pop(hits[i]),
                      ),
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}
