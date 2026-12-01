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
  Din/Hafta/Mahina report asal DB par khulti hain. Build mein alag qadam, `continue-on-error` — fail ho to warning,
  release nahi rukti. Kuch builds green rahein to gate bana dein.
