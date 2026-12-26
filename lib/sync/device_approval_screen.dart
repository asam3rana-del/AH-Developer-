import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import '../services/demo_mode.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import 'branch_config_store.dart';
import 'settings_sync.dart';
import 'sync_repository.dart';
import 'sync_types.dart';

/// App ke andar naya phone / PC jorna — Firebase Console kholne ki zaroorat nahi.
///  * Naya device: Cloud Sync Setup mein [JoinRequestCard] → "Maalik se ijazat maangein" (join_requests/{uid}).
///  * Maalik ka device (branch_members mein owner: true): [DeviceApprovalScreen] → manzoor (role ke saath) / radd,
///    aur staff ka purana phone hatana.
/// Pehla maalik device ek dafa Console se hi banta hai (owner: true) — us ke baad sab app se.

/// Cloud tayyar ho to [DeviceApproval] (warna saaf paighaam ke saath ArgumentError).
Future<DeviceApproval> deviceApprovalApi() async {
  if (DemoMode.enabled) throw ArgumentError(Loc.t('Not available in Demo mode.', 'ڈیمو موڈ میں نہیں۔'));
  if (!BranchConfigStore.isConfigured() || !await SettingsSync.cloudConfigured()) {
    throw ArgumentError(Loc.t('Set up Cloud Sync and Branch Code first (Settings > Cloud Sync Setup).',
        'پہلے کلاؤڈ سنک اور برانچ کوڈ لگائیں (Settings > Cloud Sync Setup)۔'));
  }
  final b = SyncRepository.backend;
  if (b case final DeviceApproval api) return api;
  throw ArgumentError(Loc.t('Cloud sync is not ready.', 'کلاؤڈ سنک تیار نہیں۔'));
}

/// Ghalti ka saaf paighaam (permission = maalik nahi / rules purani).
String deviceApprovalError(Object e, {bool owner = true}) {
  final t = '$e'.toLowerCase();
  if (t.contains('permission') || t.contains('denied')) {
    return owner
        ? Loc.t(
            'Firebase did not allow this. Only the owner device (branch_members: owner = true) can approve phones — and the latest Firebase rules must be published.',
            'Firebase نے اجازت نہیں دی۔ صرف مالک کی ڈیوائس (branch_members میں owner = true) فون منظور کر سکتی ہے — اور نئے Firebase رولز پبلش ہونے چاہئیں۔')
        : Loc.t('Firebase did not allow this — the latest Firebase rules may not be published yet.',
            'Firebase نے اجازت نہیں دی — شاید نئے Firebase رولز ابھی پبلش نہیں ہوئے۔');
  }
  if (e is ArgumentError) return '${e.message}';
  if (e is StateError) return e.message;
  final s = '$e';
  return s.length > 200 ? '${s.substring(0, 200)}…' : s;
}

String _roleLabel(String r) => switch (r) {
      'admin' => Loc.t('Admin (everything)', 'ایڈمن (سب کچھ)'),
      'manager' => Loc.t('Manager', 'مینیجر'),
      _ => Loc.t('Cashier (limited)', 'کیشیئر (محدود)'),
    };

String _shortId(String id) => id.length <= 10 ? id : '${id.substring(0, 6)}…${id.substring(id.length - 4)}';

String _when(Object? ms) {
  final v = ms is num ? ms.toInt() : int.tryParse('$ms');
  if (v == null || v <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(v);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

/// Maalik: naye phone ki darkhwasten + jure hue devices.
class DeviceApprovalScreen extends StatefulWidget {
  const DeviceApprovalScreen({super.key});

  @override
  State<DeviceApprovalScreen> createState() => _DeviceApprovalScreenState();
}

class _DeviceApprovalScreenState extends State<DeviceApprovalScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _me;
  List<Map<String, Object?>> _requests = const [];
  List<Map<String, Object?>> _members = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = await deviceApprovalApi();
      final me = await api.myDeviceUid();
      final reqs = await api.joinRequests();
      final mem = await api.members();
      reqs.sort((a, b) => ((b['at'] as num?) ?? 0).compareTo((a['at'] as num?) ?? 0));
      mem.sort((a, b) => '${a['branchId']}${a['name']}'.compareTo('${b['branchId']}${b['name']}'));
      if (!mounted) return;
      setState(() {
        _me = me;
        _requests = reqs;
        _members = mem;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = deviceApprovalError(e);
        _loading = false;
      });
    }
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _run(Future<void> Function(DeviceApproval api) job, String done) async {
    setState(() => _busy = true);
    try {
      await job(await deviceApprovalApi());
      if (mounted) _toast(done);
    } catch (e) {
      if (mounted) _toast(deviceApprovalError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _load();
  }

  Future<void> _approve(Map<String, Object?> r) async {
    final uid = '${r['id']}';
    final name = TextEditingController(text: '${r['name'] ?? ''}');
    final branch = TextEditingController(text: '${r['branchId'] ?? ''}');
    var role = 'cashier';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(Loc.t('Approve this phone', 'یہ فون منظور کریں')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${Loc.t('Device ID', 'ڈیوائس آئی ڈی')}: ${_shortId(uid)}',
                  style: TextStyle(fontSize: 12, color: ThemeManager.palette.textMuted)),
              const SizedBox(height: 8),
              TextField(controller: name, decoration: InputDecoration(labelText: Loc.t('Name (who uses it)', 'نام (کون استعمال کرے گا)'))),
              TextField(controller: branch, decoration: InputDecoration(labelText: Loc.t('Branch Code', 'برانچ کوڈ'))),
              const SizedBox(height: 10),
              Text(Loc.t('Access', 'اجازت'), style: const TextStyle(fontWeight: FontWeight.w600)),
              for (final r in const ['cashier', 'manager', 'admin'])
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(role == r ? Icons.radio_button_checked : Icons.radio_button_off, color: ThemeManager.palette.teal),
                  title: Text(_roleLabel(r)),
                  onTap: () => setD(() => role = r),
                ),
              Text(
                Loc.t('Cashier: sales and collections only; cannot delete or see profit reports (needs device-roles rules).',
                    'کیشیئر: صرف سیل اور وصولی؛ حذف یا منافع رپورٹ نہیں (device-roles رولز کے ساتھ)۔'),
                style: TextStyle(fontSize: 11, color: ThemeManager.palette.textMuted),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('Cancel', 'منسوخ'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Approve', 'منظور کریں'))),
          ],
        ),
      ),
    );
    final n = name.text.trim();
    final b = branch.text.trim();
    name.dispose();
    branch.dispose();
    if (ok != true) return;
    if (b.length < 2) return _toast(Loc.t('Enter the branch code', 'برانچ کوڈ لکھیں'));
    await _run((api) => api.approveJoin(uid: uid, branch: b, role: role, name: n.isEmpty ? _shortId(uid) : n),
        Loc.t('Approved — the phone can sync now (tap Sync Now on it).', 'منظور — اب وہ فون سنک کر سکتا ہے (اس پر Sync Now دبائیں)۔'));
  }

  Future<bool> _confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(Loc.t('No', 'نہیں'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(Loc.t('Yes', 'ہاں'))),
          ],
        ),
      ) ==
      true;

  Future<void> _reject(Map<String, Object?> r) async {
    if (!await _confirm(Loc.t('Reject request?', 'درخواست رد کریں؟'), '${r['name'] ?? ''} · ${r['branchId'] ?? ''}')) return;
    await _run((api) => api.rejectJoin('${r['id']}'), Loc.t('Request rejected', 'درخواست رد ہو گئی'));
  }

  Future<void> _remove(Map<String, Object?> m) async {
    if (!await _confirm(
        Loc.t('Remove this device?', 'یہ ڈیوائس ہٹائیں؟'),
        Loc.t('${m['name'] ?? _shortId('${m['id']}')} will stop syncing immediately. Its local data stays on that phone.',
            '${m['name'] ?? _shortId('${m['id']}')} کا سنک فوراً بند ہو جائے گا۔ اس فون کا اپنا ڈیٹا اسی پر رہے گا۔'))) {
      return;
    }
    await _run((api) => api.removeMember('${m['id']}'), Loc.t('Device removed', 'ڈیوائس ہٹا دی گئی'));
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return Scaffold(
      appBar: AppBar(
        title: Text(Loc.t('Staff Phones', 'اسٹاف کے فون')),
        actions: [IconButton(onPressed: _busy || _loading ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.all(12), children: [
                if (_error != null)
                  Card(
                    color: p.red.withValues(alpha: 0.08),
                    child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: TextStyle(color: p.red))),
                  ),
                if (_error == null) ...[
                  Text(
                    Loc.t(
                      'On the new phone: Settings > Cloud Sync Setup > fill the same project + branch code > Save > "Ask owner for access". It appears here.',
                      'نئے فون پر: Settings > Cloud Sync Setup > وہی پراجیکٹ + برانچ کوڈ > محفوظ کریں > "مالک سے اجازت مانگیں"۔ وہ یہاں نظر آئے گا۔',
                    ),
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                  const SizedBox(height: 10),
                  _header(Loc.t('Waiting for approval', 'منظوری کے منتظر'), _requests.length),
                  if (_requests.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(Loc.t('No new requests', 'کوئی نئی درخواست نہیں'), style: TextStyle(color: p.textMuted)),
                    ),
                  for (final r in _requests)
                    Card(
                      child: ListTile(
                        leading: Icon(Icons.phone_android, color: p.navyInk),
                        title: Text('${r['name'] ?? ''}'.isEmpty ? _shortId('${r['id']}') : '${r['name']}'),
                        subtitle: Text([
                          '${Loc.t('Branch', 'برانچ')}: ${r['branchId'] ?? ''}',
                          if ('${r['device'] ?? ''}'.isNotEmpty) '${r['device']}',
                          _when(r['at']),
                          'ID ${_shortId('${r['id']}')}',
                        ].join(' · ')),
                        isThreeLine: true,
                        trailing: Wrap(spacing: 0, children: [
                          IconButton(
                            tooltip: Loc.t('Reject', 'رد'),
                            onPressed: _busy ? null : () => _reject(r),
                            icon: Icon(Icons.close, color: p.red),
                          ),
                          IconButton(
                            tooltip: Loc.t('Approve', 'منظور'),
                            onPressed: _busy ? null : () => _approve(r),
                            icon: Icon(Icons.check_circle, color: p.teal),
                          ),
                        ]),
                      ),
                    ),
                  const SizedBox(height: 16),
                  _header(Loc.t('Connected devices', 'جڑی ہوئی ڈیوائسز'), _members.length),
                  for (final m in _members) _memberTile(m),
                ],
              ]),
            ),
    );
  }

  Widget _header(String t, int n) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text('$t ($n)', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
      );

  Widget _memberTile(Map<String, Object?> m) {
    final p = ThemeManager.palette;
    final id = '${m['id']}';
    final owner = m['owner'] == true;
    final me = id == _me;
    final role = '${m['role'] ?? ''}';
    return Card(
      child: ListTile(
        leading: Icon(owner ? Icons.workspace_premium : Icons.smartphone, color: owner ? p.purple : p.navy),
        title: Text([
          '${m['name'] ?? ''}'.isEmpty ? _shortId(id) : '${m['name']}',
          if (me) Loc.t('(this device)', '(یہ ڈیوائس)'),
        ].join(' ')),
        subtitle: Text([
          '${Loc.t('Branch', 'برانچ')}: ${m['branchId'] ?? ''}',
          owner ? Loc.t('Owner', 'مالک') : _roleLabel(role.isEmpty ? 'admin' : role),
          if (m['approvedAt'] != null) _when(m['approvedAt']),
        ].join(' · ')),
        trailing: owner || me
            ? null
            : IconButton(
                tooltip: Loc.t('Remove', 'ہٹائیں'),
                onPressed: _busy ? null : () => _remove(m),
                icon: Icon(Icons.person_remove_outlined, color: p.red),
              ),
      ),
    );
  }
}

/// Cloud Sync Setup ke andar: is device ki halat (jura hua / darkhwast bheji / kuch nahi) + "ijazat maangein".
class JoinRequestCard extends StatefulWidget {
  const JoinRequestCard({super.key});

  @override
  State<JoinRequestCard> createState() => _JoinRequestCardState();
}

class _JoinRequestCardState extends State<JoinRequestCard> {
  bool _loading = true;
  bool _busy = false;
  Map<String, Object?>? _member;
  Map<String, Object?>? _request;
  String? _error;
  final _name = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = await deviceApprovalApi();
      final mem = await api.myMembership();
      final req = mem == null ? await api.myJoinRequest() : null;
      if (!mounted) return;
      setState(() {
        _member = mem;
        _request = req;
        if (req != null && _name.text.isEmpty) _name.text = '${req['name'] ?? ''}';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = deviceApprovalError(e, owner: false);
        _loading = false;
      });
    }
  }

  Future<void> _send() async {
    final n = _name.text.trim();
    if (n.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Loc.t('Write your name first', 'پہلے اپنا نام لکھیں'))));
      return;
    }
    setState(() => _busy = true);
    try {
      final api = await deviceApprovalApi();
      final device = Platform.isWindows ? 'Windows PC' : (Platform.isAndroid ? 'Android' : Platform.operatingSystem);
      await api.requestJoin(branch: BranchConfigStore.current, name: n.length > 60 ? n.substring(0, 60) : n, device: device);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(Loc.t('Request sent — ask the owner to open "Staff Phones" and approve.',
                'درخواست بھیج دی — مالک سے کہیں "اسٹاف کے فون" کھول کر منظور کریں۔'))));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(deviceApprovalError(e, owner: false))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    Widget body;
    if (_loading) {
      body = Text(Loc.t('Checking access…', 'اجازت چیک ہو رہی ہے…'), style: TextStyle(color: p.textMuted, fontSize: 12));
    } else if (_error != null) {
      body = Row(children: [
        Expanded(child: Text(_error!, style: TextStyle(color: p.textMuted, fontSize: 11.5))),
        IconButton(onPressed: _load, icon: const Icon(Icons.refresh, size: 18)),
      ]);
    } else if (_member != null) {
      final owner = _member!['owner'] == true;
      final b = '${_member!['branchId'] ?? ''}';
      final wrong = b.isNotEmpty && b != BranchConfigStore.current;
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.verified, color: p.teal, size: 18),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              owner
                  ? Loc.t('This is the OWNER device (branch $b)', 'یہ مالک کی ڈیوائس ہے (برانچ $b)')
                  : Loc.t('Approved for branch $b', 'برانچ $b کے لیے منظور'),
              style: TextStyle(color: p.teal, fontWeight: FontWeight.w600),
            ),
          ),
        ]),
        if (wrong)
          Text(
            Loc.t('Branch Code above differs from the approved branch "$b" — sync will be refused.',
                'اوپر کا برانچ کوڈ منظور شدہ برانچ "$b" سے مختلف ہے — سنک رد ہوگا۔'),
            style: TextStyle(color: p.red, fontSize: 11.5),
          ),
      ]);
    } else {
      final sent = _request != null;
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          sent
              ? Loc.t('Request sent (${_when(_request!['at'])}) — waiting for the owner to approve.',
                  'درخواست بھیجی گئی (${_when(_request!['at'])}) — مالک کی منظوری کا انتظار۔')
              : Loc.t('This device is not approved yet. Write your name and ask the owner for access.',
                  'یہ ڈیوائس ابھی منظور نہیں۔ اپنا نام لکھ کر مالک سے اجازت مانگیں۔'),
          style: TextStyle(fontSize: 12, color: sent ? p.purple : p.textMuted),
        ),
        TextField(
          controller: _name,
          maxLength: 60,
          decoration: InputDecoration(isDense: true, counterText: '', labelText: Loc.t('Your name', 'آپ کا نام')),
        ),
        const SizedBox(height: 6),
        Row(children: [
          FilledButton.icon(
            onPressed: _busy ? null : _send,
            icon: const Icon(Icons.how_to_reg, size: 18),
            label: Text(sent ? Loc.t('Send again', 'دوبارہ بھیجیں') : Loc.t('Ask owner for access', 'مالک سے اجازت مانگیں')),
          ),
          const SizedBox(width: 6),
          IconButton(tooltip: Loc.t('Check again', 'دوبارہ چیک'), onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh)),
        ]),
      ]);
    }
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: p.textMuted.withValues(alpha: 0.3)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(Loc.t('Branch access', 'برانچ تک رسائی'), style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        body,
      ]),
    );
  }
}
