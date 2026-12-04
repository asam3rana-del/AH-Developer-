import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/due_followup_repository.dart';
import '../db/wasooli_repository.dart';
import '../models/due_followup.dart';
import '../models/wasooli_plan.dart';
import '../utils/loc.dart';
import '../utils/wasooli_report.dart';
import 'whatsapp_sender.dart';

/// Wasooli ke chhote kaam jo list aur "ek ek party" dono jagah lagte hain.

/// "Kal": aaj baat nahi bani / aaj nahi — kal phir list mein. Aaj ke kaam mein "ho gaya" gina jata hai.
Future<void> wasooliKal(WasooliRow r) async {
  final id = r.party.partyId;
  if (id == null) return;
  final t = DateTime.now();
  await DueFollowUpRepository.instance.add(
    partyId: id,
    partyName: r.party.partyName,
    method: FollowUpMethod.note,
    outcome: FollowUpOutcome.noAnswer,
    nextFollowUp: DateTime(t.year, t.month, t.day + 1).millisecondsSinceEpoch,
    note: 'Kal',
  );
}

const _reportPhoneKey = 'wasooli_report_phone';

/// Aaj ki wasooli report malik ke WhatsApp par. Number pehli dafa poochh kar yaad rakhta hai
/// ([changeNumber] = dobara poochho).
Future<void> sendWasooliReport(BuildContext context, {WasooliDay? day, bool changeNumber = false}) async {
  final prefs = await SharedPreferences.getInstance();
  var phone = changeNumber ? '' : (prefs.getString(_reportPhoneKey) ?? '');
  if (phone.trim().isEmpty) {
    if (!context.mounted) return;
    final entered = await askWhatsAppNumber(context);
    if (entered == null) return;
    phone = entered;
    await prefs.setString(_reportPhoneKey, phone);
  }
  final d = day ?? await WasooliRepository.instance.load();
  final shop = await loadShopHeader();
  final text = buildWasooliReport(
    rows: d.rows,
    paidToday: d.paidToday,
    nowMillis: DateTime.now().millisecondsSinceEpoch,
    shop: shop.name,
  );
  if (!context.mounted) return;
  await sendOnWhatsApp(context, phone: phone, text: text);
}

/// Report ka number badalna (lambi dabane par).
Future<void> changeWasooliReportNumber(BuildContext context) => sendWasooliReport(context, changeNumber: true);

String wasooliReportHint() => Loc.t('Send today\'s report on WhatsApp', 'آج کی رپورٹ واٹس ایپ پر');
