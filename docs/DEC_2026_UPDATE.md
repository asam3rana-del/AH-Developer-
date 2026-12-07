# December 2026 — assessment ke baad tabdeeliyan

## Hataya
- `month_cleanup_screen`, `stock_rebuild_screen` (+ un ki repositories) — app mein kahin se nahi khulti thin.
- Bill Scan ke bache hue parser / match files aur tests. Sab `.import-delete.txt` mein (Import zip repo se mitata hai).
- Cloud staff login **rakha** gaya.

## Extra tools on / off
Settings → **Extra tools** (Admin / Manager): Qist, Amanat / Qarz, Dukaan Kiraya, Workers, Bijli Bills, Zakat,
Shell Ledger. OFF = sirf menu / button chhupta hai, **data nahi mitta**. Default sab ON. Har device ki apni setting.
File: `lib/services/extra_tools.dart`.

## Camera se barcode scan (phone / tablet)
- Sale, Purchase ke item box mein 📷 button; Item form ke **Search Tag** mein bhi (company ka barcode tag mein jud jata hai).
- Product ka `barcode` app ka andruni ID hai (`P1733…`) — wahi sticker par chhapta hai. Company ka asal barcode
  (EAN) Search Tag mein. Scan: pehle andruni ID, phir Search Tag ka poora lafz (adhoora match nahi).
- USB / Bluetooth scanner (PC bhi): sticker ka ID ya tag wala barcode likh kar Enter — wahi item.
- Package `mobile_scanner`; Android par "unbundled" model (Google Play services) — APK mein ML model nahi
  (`tools/android_fix.sh`). PC par camera button nahi dikhta.

## Barcode / price stickers
Items → **Stickers**: items chuno, copies, size (label 50×25, 38×25 ya A4 sheet 24), rate (sale / wholesale / nahi),
dukaan ka naam. Print / PDF (Windows printer, Android print). File: `lib/services/label_pdf.dart`.

## Expiry / Claim wapsi
Items → **Expiry Claim** (ya Expiry Report → Claims). Admin / Manager (`stock_adjustment` ijazat).
1. **Naya claim**: item, expire miqdaar (sab se chhoti unit), supplier, katoti %. Stock se nikal jata hai
   (Stock Ledger `DAMAGE`, reference `claim:<id>`). Dikhta hai: qeemat, katoti, kitna milna hai.
2. **Settle** jab supplier de:
   - **Maal** — naya maal stock mein wapas (`ADJUSTMENT`).
   - **Paise** — raqam; chahein to Cash & Bank mein "Cash IN" (income nahi, kyun ke expire maal ka nuqsan bhi
     munafa se nahi kata tha).
   - **Kuch nahi** — poori qeemat nuqsan.
3. Upar: baqi claims aur un ki raqam, mukammal claims ka asal nuqsan.
Naya table / migration nahi — sab `stock_movements` mein (pehle se sync hota hai). Supplier ke khate (balance) ko
ye khud nahi chhedta; agar supplier agle bill mein kaat de to wo bill hi kam raqam ka banega.

## Report muqabla
Din / Hafta / Mahina report mein sale, kharcha, munafa ke neeche ▲/▼ % (pichle din / hafte / mahine se),
WhatsApp text mein bhi.

## Tests
`test/extra_tools_test.dart`, `test/barcode_match_test.dart`, `test/label_pdf_test.dart`,
`test/expiry_claim_test.dart`, `test/expiry_claim_integration_test.dart` (asal DB), `test/daily_report_test.dart`.

## Qist hata di
Qist (installment) Hanna POS se poori hata di — party card ka "Qist" button, qist sheet, Wasooli / Collection
Autopilot mein qist ki tareekh. Ye Hanna Installment ka kaam hai. Purane customers ka `qistPlan` data database
mein pada rehta hai (column / sync nahi chheda, koi migration nahi) — kisi screen par istemal nahi hota.

## Sale / Purchase screens chhote hisson mein (sirf jagah badli)
| File | Kya hai |
|---|---|
| `sale_screen.dart` (~1,240 lines) | state, load, draft, item entry, save, build |
| `sale_screen_dialogs.dart` | return / delete / print / credit / quick sale / hold-recall / due date / split payment / naya customer |
| `sale_screen_ui.dart` | header, customer, item entry, lines, totals, save bar |
| `purchase_screen.dart` (~1,060 lines) | state, draft, item entry, save, delete, build |
| `purchase_screen_dialogs.dart` | naya product, split payment, confirm |
| `purchase_screen_ui.dart` | header, cards, supplier, item entry, lines, totals, save bar |

Dart `part` files + private `extension` (ek hi library — private fields wahi). Code **ek lafz nahi badla**,
sirf `setState(` => `_set(` (extension `@protected` setState seedha nahi bula sakti; `_set` wahi setState chalata hai,
sale ka draft-save bhi). Purchase ke `_kBlue` / `_kGreen` rang class se top-level par (extension static nahi dekh sakti).
Script se check kiya: moved code + baqi code = asal file (sirf upar wali tabdeeli).

## Stock nuqsan munafe mein (pehle nahi tha)
- Reports ka P&L, Din / Hafta / Mahina report aur Balance Sheet ka "Net Profit" ab **stock nuqsan** ghatate hain:
  `DAMAGE` (Stock Adjustment "Damage" + Expiry Claim) ki lagat − claim wapsi (wapas maal ki lagat + mile paise).
- Claim ek mahine, wapsi agle mahine => agle mahine "(+) Claim recovery".
- Recount wali "Correction" shamil nahi (ginti ki ghalti, nuqsan nahi).
- File: `lib/db/stock_loss.dart`; `ProfitLoss.stockLoss`. Purana P&L code (`buildProfitLoss` bina stockLoss) waisa hi.
- Balance Sheet ka "Capital" balancing figure hai — is liye totals barabar rehte hain, ab munafa asal hai.

## Khata adjustment (bina cash)
Party ka khata → ⋮ / menu → **Bakaya adjust karein (bina cash)** (sirf Admin).
- **Kam karein**: customer ko rayat / credit note, supplier ne claim ke paise bill mein kaat diye, supplier ki rayat.
- **Barhayein**: purana hisaab ya charge jo kisi bill mein nahi.
- Sirf party ka balance badalta hai — **galla, bank, bill kuch nahi**. `payments` row, `method = 'adjustment'`,
  reference `manual-adj-…` (orphan cleanup nahi chhedta). Sync payment ki tarah.
- Payments Report, aaj ki wasooli (Wasooli / Autopilot) aur Din ki report ki "wasooli" mein **nahi** ginta.
- Edit nahi (delete kar ke nayi) — delete Recycle Bin mein, balance wapas.
- Expiry Claim → Settle → Paise: supplier ne bill mein kaata ho to "Cash & Bank" ka tick hatayein aur supplier ke
  khate mein adjustment karein.

Tests: `test/stock_loss_test.dart`, `test/party_adjustment_test.dart` (asal DB), `test/expiry_claim_integration_test.dart`.

## CI mazbooti (workflows — `.github/workflows/` mein haath se upload)
- **import-zip.yml**: commit GitHub ki asal Actions-bot pehchaan se (`github-actions[bot]`); push 3 dafa koshish
  (15 / 30 sec ruk kar); `pubspec.lock` hamesha artifact "pubspec-lock" mein bhi (push na ho to haath se upload).
- **Node 24**: purane actions naye kiye — checkout v5, setup-java v5, setup-node v6, setup-python v6,
  upload/download-artifact v7 (sab workflows). "Node.js 20 is deprecated" warning khatam.
- **iOS build** ab sirf "Run workflow" mein **build_ios** tick par (Mac ke minute mehnge; push / import par nahi).
- **Smoke tests** (`test/smoke/`, tag `smoke`, `dart_test.yaml`): Sale, Purchase, Expiry Claim, Stickers aur
  Din/Hafta/Mahina report asal DB par khulti hain. Pehle alag na rokne wala qadam tha; ab
  **gate** hai (`continue-on-error` hata diya) — smoke fail => build / release ruk jati hai.

## Mazeed tests (2026-12-01 raat)
- **Update download** ka asal kaam `lib/services/resumable_download.dart` mein alag (UI se azad); `AppUpdate`
  wahi chalata hai — rawaiyya wahi. `test/resumable_download_test.dart` asal local HTTP server par: seedha
  download, net beech mein toote to `.part` bachna aur agli dafa `Range` se aage, redirect ke baad bhi Range,
  server Range na maane, `.part` pehle hi poori (416), poori file pehle se (koi request nahi), ghalat sha, cancel.
- **Smoke** (`test/smoke/screens_smoke_test.dart`) ab 20 screens / sizes: Sale + Purchase chhote phone (360dp)
  aur tablet par bhi; Items, Reports, Parties, Customer ka khata, Cash, Expense, Stock / Low stock / Expiry
  report, Wasooli, Day book, Payments, Amanat.
- Dono `smoke` tag mein — ab build ka **gate** (fail => build rukti hai).

## Baqi assessment items (2026-12-01 raat)
- **Error log** (`lib/services/error_log.dart`): jo ghaltiyan pehle chupke se nigli jati thin ab darj — khud-ba-khud
  backup fail (BackupHelper.lastError), backup scheduler, background (WorkManager) kaam, VACUUM fallback, PC
  backup copy. "App crashed" dialog nahi; Dashboard khulne par Cloud Sync ho to developer ko (crash_reports).
  Settings (Admin) > About ke neeche **Error log** — dekhein / WhatsApp / saaf.
- **CI**: `flutter analyze` ka output save; Summary mein "Analyzer: N warnings" + list (build nahi rukta). Saaf hone
  ke baad `--no-fatal-warnings` hata diya — ab warning bhi build rokti hai (infos theek). (`set -o pipefail` — analyze ka error ab bhi build rokta hai.)
- **Kam stock => order list**: Low Stock / Stock report > "Order list (WhatsApp)" (Admin / Manager). Har item us
  supplier ke paas jis se aakhri dafa liya; mashwara qty = reorder level ka dugna − stock; supplier ka phone ho to
  seedha WhatsApp, warna Share / Copy. `lib/db/reorder_list_repository.dart`.
- **Extra tools pehli dafa**: purani dukaan (koi sale / item) => sab ON (kuch nahi badla); nayi install => sirf jin
  ka data ho (backup restore) ON, baqi OFF. Ek dafa faisla, phir Settings se jaise chahein.
- **Abhi nahi (jaan boojh kar)**: `sqlite3_flutter_libs` ka naya tareeqa (database ki bunyaad — alag, test ke saath);
  batch-wise expiry (DB badalta hai — alag kaam).

## 2026-12-05 tak naye kaam
- **Returns bill par**: pura asal bill, neeche return lines, phir baqaya. Return ki unit / factor ab return ke
  saath save (DB v42 `returns.unit`, `lineFactor`) — "10 ctn" wali ghalti khatam. Print / PDF / WhatsApp sab mein.
- **Barcode**: Sale / Purchase mein lagatar scan (wohi item => qty +1); Add Item mein barcode scan.
- **Zyada raqam purane hisaab mein**: Sale / Purchase par bill se zyada di gayi raqam poochh kar party ke purane
  baqaye mein general payment (usi transaction mein, reference `INV-old`).
- **Naam-war khata** (DB v39 `sales.forWhom`, v40 `customers.subAccounts`): sirf jin customers par ON ho (cook /
  caterer); har bill par "kis ke liye" naam; payment naam-war bill par lagti hai; naam-war statement / receipt.
- **Wasooli**: aaj ki list (baqi / ho gayi / sab), progress, "Shuru karein" ek-ek party, agli tareekh date picker,
  shaam ki report WhatsApp.
- **Payments**: party list baqaye ke hisaab se; "Lene hain / Dene hain" alag filter.
- **Zakat**: Zakat category ke kharche bhi "paid so far" mein.
- **Raqam** har jagah "Rs 1,210" (`lib/utils/money_format.dart`).
- **Speed**: DB v41 — 10 index (sales / payments / stock_movements / sync_queue wagaira).
- **Sync hifazat**: doosre device se DELETE aaye aur yahan edit abhi upload na hua ho => payment, bijli bill aur
  mazdoor ab chupke se nahi mitte; local copy rehti hai + Audit mein `sync_conflict` (sale / purchase jaisa).
- **Stock milan**: pehle se maujood "Stock Taking" (Items) ab Reports mein bhi ("Stock Count (Milan)") — gin kar
  likhein, farq aur raqam ka asar dikhe, save par `STOCK_TAKE` ledger + audit.
- **Stock nuqsan report**: har damage / adjustment par us waqt ka unit factor save (DB v43
  `stock_movements.factor`) — baad mein packing badle to purani report nahi badalti.
- **Privacy policy**: bill scan (OCR) hata diya gaya tha — ab sirf barcode scan aur party photo likha.

## Premium (Executive) look — 2026-12-06
- **Teesri theme "Premium"** (`ThemeManager.premium`): gehra navy-kala zameen, champagne gold (`#E2C27D`)
  lakeerein / icon / filled buttons (gehri likhai), narm chips. Settings > Appearance: Light / Dark / Premium.
  Naye install aur jin ka Dark mode band tha => Premium khud; Dark wale Dark hi rehte hain (`resolveMode`).
  `isDark` ab bhi chalta hai (Dark + Premium = true) — purana code wahi. Contrast test: `test/theme_mode_test.dart`.
- **Naya phone Dashboard** (`lib/screens/dashboard_home.dart`): salaam + dukaan + tareekh; search; "Aaj ka hisaab" —
  Aaj ki kul sale (bills, cash, kal se %), Munafa (sirf Admin), Lene hain, Dene hain. Raqam default **chhupi**
  ("Rs ••••"), card tap => dikhe / phir chhupe, "Sab dikhao". Settings > Appearance > "Dashboard par raqam chhupi
  rahe" (band => sab dikhe, tap => us ki screen). Bara "Nayi Sale" (lamba dabana = Quick Sale); Wasooli chhoti patti
  (tap => poora card); 8 kaam + "Mazeed" sheet (Daily Bills, Amanat, Backup, Day book, Daily Report, Logout).
  Kam stock aur Wasooli par ginti. PC (Windows) layout wahi, sirf naye rang.
- Smoke: Sale / Reports / Customer khata Premium theme mein bhi.
- 2026-12-06 (2): "Aaj ka hisaab" mein Munafa / Lene / Dene ab **upar**, Aaj ki sale neeche. **Daily Report**
  grid mein (9 tiles: Purchase, Raqam mili, Raqam di, Wasooli, Khata, Items, Daily Report, Kam stock, Reports);
  "Mazeed" ab grid ke neeche poori chaurai ka button.
- 2026-12-06 (3): Sale ka % (kal / pichle arse se) ab **nahi** dikhta — Dashboard sale card, Daily Report screen aur
  WhatsApp report; munafa / kharche ka % wese hi. **Customer / Supplier edit ek tap**: Customers & Suppliers list
  mein har card par ✏️ (aur lamba dabana) => seedha poora edit dialog (`editPartyById`, edit_party_dialog.dart).
- 2026-12-06 (4) **Premium receipts**:
  - Text (WhatsApp / Copy, `bill_text.dart`): `✦ Dukaan ✦`, phone, `═` bhaari / `─` halki lakeerein, title
    (SALE INVOICE / PURCHASE BILL / SALE RETURN …) do bhaari lakeeron ke beech, TOTAL / NET BILL apni `═` patti mein
    ("Rs …"), neeche shukriya + "— Hanna POS —". Labels wahi. WhatsApp par POORA bill ``` (monospace) mein
    (`whatsAppMono`) — columns seedhe. Har line 32 harf (test).
  - PDF (`slip_pdf_service.dart`, sab slips): navy header patti (dukaan safed, malik sunehra, title sunehre kinare
    mein), party + meta ivory card ("BILL TO"), table header navy + sunehri likhai, zebra lines, aakhri bold raqam
    (Net Balance / Total) navy patti mein sunehri, payment info ivory + sunehra kinara, page par patla sunehra frame
    + halka logo watermark, neeche "Hanna POS". Data (`slip_pdf_data.dart`) wahi.
- 2026-12-06 (5) **Maal milao + Baad mein dena** (DB v44 `sale_items.laterQty`):
  - `PackCheckScreen` (Bill Preview > "Maal milao", Sale History bill khol kar): har item tick (tap) ya barcode scan;
    "9 / 12", baqi upar laal. Scan: bill mein na ho => "Ye item bill mein nahi!", poori qty ho chuki => "Ziada!".
    Tick is device par yaad (aakhri 30 bills). Logic PURE: `lib/models/pack_check.dart`.
  - Line ko lamba dabayein / ⏱ => "Baad mein dena" (kitni qty abhi nahi di). `LaterGoodsRepository` — sale dobara
    sync; sale edit par yaad rehta hai (barcode|unit), partial return par line se ziada nahi.
  - `LaterGoodsScreen` "Baqi maal — dena hai": customer-war, "De diya" (poora) / lamba daba kar kuch hissa.
    Customer khata par amber tile, Dashboard par amber patti + Mazeed mein "Baqi maal".
- 2026-12-06 (6) "Baad mein dena" **bill par bhi**: `BillDoc.later` (`BillLater`) — WhatsApp text ("BAAD MEIN DENA
  (abhi nahi diya)" + `* item  qty unit`), thermal receipt (footer se pehle), PDF (alag table). Raqam par asar nahi.
  Bill Preview khud load karta hai; "Maal milao" se wapas aane par foran naya. Khata ki slip share mein bhi.
  Test: `test/bill_later_test.dart`.
- 2026-12-06 (7) Bahar se aaye zip (Hanna-POS-Complete_1) ki tabdeeliyan shamil: PDF par payment ki maloomat ab
  Settings > "Payment details" (`payment_info`, sync) se — khali ho to dabba nahi (`slipPayInfoLinesFrom`, max 4
  lines); "DAILY BILL" title header mein nahi (`slipHiddenTitles`); neeche "Powered by Hanna Solutions";
  Dashboard grid mein Reports ki jagah Daily Bills (Reports ab Mazeed mein); `analysis_options` mein `build/**`;
  `pubspec.lock` mein mobile_scanner.
- 2026-12-06 (8):
  - **Zakat**: ek mahine mein kai payments — mahine ke card mein us ki har payment ki line + "Aur ada karein"
    (tareekh usi mahine mein; `zakatPaymentsInMonth`, `zakatMonthPayDate`). "Save & Pay" poora ho chuke mahine par
    raqam khali chhorta hai.
  - **Daily bill text** baqi bills jaisa premium (`dailyBillText` -> `ReceiptFmt`): ✦ dukaan ✦, DAILY BILL, items,
    "Today's balance" `═` patti; WhatsApp par poora monospace.
  - **Branding** (`lib/utils/branding.dart`, AppInfo se): har bahar jaane wali cheez ke aakhir mein "Powered by
    Hanna Solutions" + 03006296815 — sale / purchase / return / daily bill text, payment slip, thermal receipt,
    PDF (`slipPoweredBy`), Daily Report WhatsApp ("— Hanna POS" hata). Reminders mein nahi.
  - **Settings saaf**: upar screens ki lambi list => chhoti grid (4 / 6 khaane); License ke ilawa har card band
    (tap se khule) — Extra tools samet; groups: Dukaan aur Bill / Login aur Hifazat / Print, Backup aur Sync / App
    / Admin.
- 2026-12-06 (9) **Crash fix** (Settings): "type 'bool' is not a subtype of type 'double?'" (ScrollPosition.
  restoreScrollOffset) — band/khulne wale card ki `PageStorageKey` par ExpansionTile bool likhta tha aur andar ka
  TextField ussi chaabi se scroll offset parhta tha. Ab `ValueKey`. App mein koi aur PageStorageKey nahi.
- 2026-12-06 (10) **Return undo hifazat** (bahar ke review ka sahi nukta): return ke FORAN baad bill ka karobari nishan
  (`ReturnUndoRepository.billFingerprint`: bill status / raqam, items, payments — serverId / dirty / updatedAt nahi)
  snapshot mein. Undo par nishan na mile (beech mein payment / edit / doosre device se sync) => `ReturnUndoBlocked`,
  kuch nahi badalta. Purane snapshot (nishan nahi) pehle jaise. Test: `test/return_undo_guard_test.dart`.
- 2026-12-06 (11) **Live Firestore rules check**: live = PURANI device-roles (196 lines). Kami: (1) `branch_sync`
  heartbeat nahi => har sync poori pull (ziada reads), (2) role spelling ("Cashier " / "casher") = poori ijazat.
  Wajah: `tools/deploy_rules_live.sh` mein rules ki purani copy. Ab script == `firebase/firestore.device-roles.rules`
  (test: `test/rules_deploy_script_test.dart`). Dobara publish karna hai.
- 2026-12-06 (12):
  - **Dashboard**: Aaj ki sale ka bara card hata — ab Lene / Dene jaisa chhota card ("Aaj ki sale · bills"); **Munafa
    Dashboard se khatam**.
  - **Daily Report saada** (`dailyReportLines`, screen + WhatsApp dono): Sale, Udhaar diya, Wasooli, (wapsi),
    Khareed, Supplier ko diya, Kharcha, (nuqsan), Cash aaya / gaya / **bacha**, **Munafa** — ek card, % muqabla /
    gross / "sale par cash" / "udhaar khareed" nahi. Top items 5.
  - **Sync fail recovery tests** (`two_device_sync_test`, test_migration copy bhi): pull se pehle net gaya
    (checkpoint wahi, agli sync sab lati hai), beech mein net gaya (baqi retry 0, double nahi), kharab entry baqi ko
    nahi rokti aur 10 ke baad stuck.
  - **Supplier Performance** (Reports > Party, `supplier_performance_repository.dart`): khareed, bills, ausat,
    wapsi %, rate ka rujhan (pehli -> aakhri, chhoti unit par), sasta kitne items par (2+ supplier wale), aakhri
    khareed, dena baqi; 3 / 6 / 12 mahine / sab. Test: `test/supplier_performance_test.dart` + smoke.
