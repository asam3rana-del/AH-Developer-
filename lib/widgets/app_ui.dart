import 'package:flutter/material.dart';

import '../theme/theme_manager.dart';
import '../utils/loc.dart';

/// HANNA DESIGN SYSTEM (Step 4) — poori app ke liye EK jaisa:
///  * [AppText]  — sirf 6 font size (har screen apna 12.7 / 13.3 na banaye).
///  * [AppTone]  — kaam ke rang (acha / bura / dhyan / maloomat / khaas) theme ke mutabiq: Light, Dark, Premium
///                 teeno mein parhe jate hain. Screens `Color(0xFF...)` ki jagah yahi lein.
///  * [AppToast] — neeche chhota paigham: pichla hata kar, screen band ho chuki ho to kuch nahi; error par laal nishan.
///  * [AppDialogs.confirm] — "Pakka?" wala dialog, ek hi shakal (khatarnak kaam par laal button).
/// Raqam ka format: `utils/money_format.dart` (rsText) — wahi rahega.

/// Font size ki seerhi. Naya code inhi mein se le.
class AppText {
  AppText._();
  static const double caption = 11.5; // chhoti wazahat, chip, tareekh
  static const double small = 12.5; // label, section ka naam
  static const double body = 14; // aam likhai
  static const double title = 16; // card / row ka naam
  static const double heading = 19; // screen / dialog ka unwan
  static const double display = 26; // bari raqam

  static const all = [caption, small, body, title, heading, display];
}

/// Kaam ke rang — har theme mein sahi contrast. `fg` likhai / icon, `bg` narm pas-manzar (chip, strip).
class AppTone {
  final Color fg, bg;
  const AppTone(this.fg, this.bg);

  static AppPalette get _p => ThemeManager.palette;

  /// Acha / wasool / paisa mila.
  static AppTone get good => AppTone(_p.flatTealFg, _p.flatTealBg);

  /// Bura / late / nuqsan.
  static AppTone get bad => AppTone(ThemeManager.isDark.value ? _p.red : _p.redDark, _p.flatCoralBg);

  /// Dhyan do / aaj / thora late.
  static AppTone get warn => AppTone(_p.flatAmberFg, _p.flatAmberBg);

  /// Maloomat / wada / neela.
  static AppTone get info => AppTone(_p.flatBlueFg, _p.flatBlueBg);

  /// Khaas (purple) — wada, special.
  static AppTone get special => AppTone(_p.flatPurpleFg, _p.flatPurpleBg);

  /// Bebas / koi rang nahi.
  static AppTone get neutral => AppTone(_p.textMuted, _p.fieldFill);

  /// Brand ke rang jo har theme mein wese hi rehte hain.
  static const whatsApp = Color(0xFF25D366);
  static const pdf = Color(0xFFD64545);

  /// WhatsApp gol button ka narm pas-manzar (dark mein gehra, light mein halka hara).
  static Color get whatsAppSoft => ThemeManager.isDark.value ? const Color(0xFF14291F) : const Color(0xFFDDF6E8);
}

enum ToastKind { info, success, error }

class AppToast {
  AppToast._();

  /// Paigham dikhao. [context] ki screen band ho chuki ho to chup-chaap kuch nahi.
  static void show(BuildContext context, String message,
      {ToastKind kind = ToastKind.info, int seconds = 3, SnackBarAction? action}) {
    if (!context.mounted) return;
    final m = ScaffoldMessenger.maybeOf(context);
    if (m == null) return;
    final icon = switch (kind) {
      ToastKind.success => Icons.check_circle_rounded,
      ToastKind.error => Icons.error_rounded,
      ToastKind.info => null,
    };
    final iconColor = kind == ToastKind.error ? const Color(0xFFFF8A8A) : const Color(0xFF7EE2B8);
    m
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        duration: Duration(seconds: seconds),
        action: action,
        content: icon == null
            ? Text(message)
            : Row(children: [
                Icon(icon, size: 20, color: iconColor),
                const SizedBox(width: 10),
                Expanded(child: Text(message)),
              ]),
      ));
  }

  static void success(BuildContext context, String message) => show(context, message, kind: ToastKind.success);
  static void error(BuildContext context, String message) => show(context, message, kind: ToastKind.error, seconds: 4);
}

class AppDialogs {
  AppDialogs._();

  /// Haan => true; Nahi / bahar tap => false. [danger] par OK button laal.
  static Future<bool> confirm(BuildContext context,
      {required String title, required String message, String? okLabel, String? cancelLabel, bool danger = false}) async {
    final p = ThemeManager.palette;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false), child: Text(cancelLabel ?? Loc.t('Cancel', 'منسوخ'))),
          FilledButton(
            style: danger ? FilledButton.styleFrom(backgroundColor: p.red, foregroundColor: Colors.white) : null,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(okLabel ?? Loc.t('OK', 'ٹھیک ہے')),
          ),
        ],
      ),
    );
    return ok == true;
  }
}
