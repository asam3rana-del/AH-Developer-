import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../theme/theme_manager.dart';
import 'error_log.dart';
import '../utils/loc.dart';
import '../utils/voice_parse.dart';

/// AWAZ SE ITEM (Dec 2026): Sale / Purchase / Products ke search mein mic. Phone ki apni awaz-pehchaan
/// (Android: Google; iPhone: Apple) — `speech_to_text`. Pehle sirf Android / iPhone; PC par mic button nahi dikhta.
///
/// * Dukaan ke zyada tar naam Urdu likhai mein => Urdu (ur_PK) mein suno; warna English (Pakistan / India) — Roman
///   naam ("cheeni", "rice") sab se achhe milte hain.
/// * Internet aam taur par chahiye; phone mein language offline download ho to bina internet bhi.
/// * Koi ghalti app nahi rokti — mic na chale to paigham, baqi sab wese hi.
class VoiceInput {
  VoiceInput._();

  static final SpeechToText _stt = SpeechToText();
  static bool _inited = false;
  static bool _available = false;
  static String? _enLocale, _urLocale;

  static bool get supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static Future<bool> _init() async {
    if (_inited) return _available;
    _inited = true;
    try {
      _available = await _stt.initialize(onError: (_) {}, onStatus: (_) {});
      if (_available) {
        final ids = (await _stt.locales()).map((l) => l.localeId).toList();
        String? pick(List<String> prefs) {
          for (final p in prefs) {
            for (final id in ids) {
              if (id.replaceAll('-', '_').toLowerCase() == p.toLowerCase()) return id;
            }
          }
          return null;
        }

        _enLocale = pick(['en_PK', 'en_IN', 'en_GB', 'en_US']);
        _urLocale = pick(['ur_PK', 'ur_IN']);
      }
    } catch (_) {
      _available = false;
    }
    return _available;
  }

  /// Sheet khol kar ek baat suno; jo bola wapas (cancel / na samjha => null).
  static Future<String?> listen(BuildContext context, {bool urdu = false}) async {
    if (!supported) return null;
    final ok = await _init();
    if (!context.mounted) return null;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(Loc.t('Voice is not available on this phone (allow the microphone / install Google app).',
              'اس فون پر آواز دستیاب نہیں (مائیک کی اجازت دیں / گوگل ایپ انسٹال کریں)۔'))));
      return null;
    }
    final locale = urdu ? (_urLocale ?? _enLocale) : (_enLocale ?? _urLocale);
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (_) => _ListenSheet(stt: _stt, localeId: locale),
    );
  }

  /// Search ke dabbe mein lagne wala chhota mic (PC par null).
  /// [urdu]: dabane par poocha jata hai (har rebuild par nahi) — dukaan ke naam Urdu likhai mein hon to true.
  static Widget? button(BuildContext context, void Function(String spoken) onSpoken, {bool Function()? urdu}) {
    if (!supported) return null;
    return IconButton(
      tooltip: Loc.t('Speak item name', 'آئٹم کا نام بولیں'),
      icon: const Icon(Icons.mic_none_rounded),
      onPressed: () async {
        final t = await listen(context, urdu: urdu?.call() ?? false);
        if (t != null && t.trim().isNotEmpty) onSpoken(t.trim());
      },
    );
  }

  /// Aam search dabba (Stock, Label, Rates, Dashboard…): bola hua naam — miqdaar / "kilo" wagera nikal kar —
  /// controller mein, phir [onChanged] (list filter). [focus] = autocomplete ki list khul jaye. PC par null.
  static Widget? searchMic(BuildContext context, TextEditingController ctrl,
      {ValueChanged<String>? onChanged, FocusNode? focus}) {
    return button(context, (spoken) {
      final q = voiceSearchText(spoken);
      ctrl.value = TextEditingValue(text: q, selection: TextSelection.collapsed(offset: q.length));
      onChanged?.call(q);
      focus?.requestFocus();
    });
  }

  /// Barcode aur mic dono ek saath (jo jo is phone par ho).
  static Widget? withScan(Widget? scan, Widget? mic) {
    if (scan == null) return mic;
    if (mic == null) return scan;
    return Row(mainAxisSize: MainAxisSize.min, children: [mic, scan]);
  }

  /// Kai milte julte items => ek tap se chunao. Sirf ek / saaf pehla => seedha wahi (sheet nahi).
  static Future<T?> pickMatch<T>(BuildContext context, String query, List<T> ranked, String Function(T) name) async {
    if (ranked.isEmpty) return null;
    if (voiceIsConfident(query, ranked.map(name).toList())) return ranked.first;
    return showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('"$query" — ${Loc.t('which one?', 'کون سا؟')}',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ),
          for (final r in ranked)
            ListTile(
              leading: const Icon(Icons.inventory_2_outlined),
              title: Text(name(r)),
              onTap: () => Navigator.pop(ctx, r),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }
}

class _ListenSheet extends StatefulWidget {
  final SpeechToText stt;
  final String? localeId;
  const _ListenSheet({required this.stt, required this.localeId});

  @override
  State<_ListenSheet> createState() => _ListenSheetState();
}

class _ListenSheetState extends State<_ListenSheet> {
  String _words = '';
  bool _listening = false;
  String? _error;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    widget.stt.errorListener = _onError;
    _start();
  }

  Future<void> _start() async {
    setState(() {
      _words = '';
      _error = null;
      _listening = true;
    });
    try {
      await widget.stt.listen(
        onResult: _onResult,
        localeId: widget.localeId,
        listenFor: const Duration(seconds: 10),
        pauseFor: const Duration(seconds: 3),
      );
    } catch (e) {
      _onError(SpeechRecognitionError('$e', true));
    }
  }

  void _onResult(SpeechRecognitionResult r) {
    if (!mounted || _closed) return;
    setState(() => _words = r.recognizedWords);
    if (r.finalResult) {
      _listening = false;
      if (_words.trim().isNotEmpty) {
        _closed = true;
        Navigator.of(context).pop(_words.trim());
      } else {
        setState(() => _error = Loc.t('Did not catch that — tap the mic and speak again.', 'سمجھ نہیں آیا — مائیک دبا کر دوبارہ بولیں۔'));
      }
    }
  }

  void _onError(SpeechRecognitionError e) {
    if (!mounted || _closed) return;
    setState(() {
      _listening = false;
      _error = e.errorMsg.contains('no_match') || e.errorMsg.contains('speech_timeout')
          ? Loc.t('Did not catch that — tap the mic and speak again.', 'سمجھ نہیں آیا — مائیک دبا کر دوبارہ بولیں۔')
          : e.errorMsg.contains('network')
              ? Loc.t('Internet needed for voice (or download the language offline in phone settings).',
                  'آواز کے لیے انٹرنیٹ چاہیے (یا فون کی سیٹنگ میں زبان آف لائن ڈاؤن لوڈ کریں)۔')
              : Loc.t('Microphone problem: ${e.errorMsg}', 'مائیک کا مسئلہ: ${e.errorMsg}');
    });
  }

  @override
  void dispose() {
    _closed = true;
    widget.stt.cancel().catchError((Object e, StackTrace st) => ErrorLog.note('voice cancel', e, st));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          GestureDetector(
            onTap: _listening ? null : _start,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: _listening ? 92 : 78,
              height: _listening ? 92 : 78,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _listening ? p.accent : p.accentSoft,
              ),
              child: Icon(_listening ? Icons.mic_rounded : Icons.mic_none_rounded,
                  size: 40, color: _listening ? p.onAccent : p.navyInk),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            _error ??
                (_words.isEmpty
                    ? Loc.t('Speak the item, e.g. "cheeni 2 kilo"', 'آئٹم بولیں، مثلاً "چینی دو کلو"')
                    : _words),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: _words.isEmpty || _error != null ? 15 : 20,
              fontWeight: _words.isEmpty ? FontWeight.normal : FontWeight.bold,
              color: _error != null ? p.red : p.textDark,
            ),
          ),
          if (!_listening && _error == null && _words.isNotEmpty) ...[
            const SizedBox(height: 12),
            FilledButton(onPressed: () => Navigator.pop(context, _words.trim()), child: Text(Loc.t('Use', 'استعمال کریں'))),
          ],
        ]),
      ),
    );
  }
}
