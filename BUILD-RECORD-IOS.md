# Vialera iOS — build record

Built 2026-12-03 by the Vialera iOS lane, following the proven HeartFund iOS
route (Capacitor 7.6.11 + SPM + GitHub Actions macOS runners, manual signing).
**Status: build pipeline fully proven (signed archive + export succeed);
TestFlight upload is gated on ONE web-UI step — creating the App Store
Connect app record, which Apple's API forbids (see "Blocker" below).**

## Identity

- App: Vialera: Peptide Tracker — bundle `com.mergifystudios.pepvault`
- Version 2.1 (MARKETING_VERSION), build 1 (CURRENT_PROJECT_VERSION)
- Team SZ38KCF4FU (BIOWELL SOLUTIONS LLC), iPhone-only (TARGETED_DEVICE_FAMILY=1),
  deployment target iOS 15.0 (raised from the template's 14.0 for StoreKit 2)
- Repo: merg357/vialera-ios (private), HEAD at record time `0e4757d`
- Bundle ID resource: `D6H9XJ8XT2` (capabilities: HEALTHKIT, IN_APP_PURCHASE)
- Provisioning profile: "Vialera App Store", UUID
  `b2458d96-2b01-4936-9331-269c565a16e4`, expires 2027-12-02, saved at the
  apple goal `hidden_files/Vialera-App-Store.mobileprovision`
- Signing cert: Apple Distribution H6W82FWTPQ (same team cert/.p12 as HeartFund)
- ASC app record: **NOT YET CREATED** (API-forbidden; web UI required)

## The web core + the three cuts

`www/index.html` is generated from the Android core
(`~/workspace/pepvault/billing-v2.1-search/app-src/assets/index.html`, 337,796
chars → 305,376) by `scripts/transform-core.py`; every edit is an asserted
exact-match replacement, so the transform fails loudly rather than drifting.
The Android tree was not touched. Cuts applied to the iOS copy only:

1. **Promo codes OUT** (3.1.1): both entry blocks, CSS, the whole promo script
   (checker, salt, both stored-code hashes, device binding, anti-replay
   guard), the renderPro branch. The More sheet's Pro status line is kept via
   a slim replacement renderer (grandfather/subscription text only).
2. **Reconstitution calculator OUT** (1.4.2): tab, screen, `calc()`, wiring.
   Kept, deliberately: the vial form's concentration preview (the user's own
   vial-record arithmetic, not a dose calculator) and glossary definitions.
3. **Prices & Vendors OUT** (1.4.3): the PRICES dataset (~19 KB incl. vendor
   names/URLs), the screen, nav entry, first-run disclosure modal + its hook
   script, renderers, and every listing/UI mention. The Retatrutide research
   view keeps its investigational warning banner (the exact warning string is
   inlined where it previously read from the removed dataset).

Plus platform copy swaps (Google Play → App Store etc.), viewport-fit=cover +
safe-area header handling (Android padded natively; iOS CSS does it).

SHA-256: www/index.html `d4b0965a…f0c`, transform-core.py `09c940f0…5f13`,
VialeraBridgePlugin.swift `f11c26fb…ea0`, StoreKitManager.swift `6c4b97e3…90a5`.

## Native bridge (Swift Capacitor plugin)

All 24 Android `@JavascriptInterface` methods re-implemented with identical
JS names via a document-start `window.AndroidBridge` shim
(`VialeraBridgePlugin.swift`). Design notes:

- **Synchronous returns**: iOS has no sync JS→native channel, so the shim
  serves the sync methods (photo/lab reads, hcStatus, billingState,
  notifGranted, canExact, exportPhotosZip's message) from an in-page mirror
  that native seeds at document start (all stored files as data URLs, same
  12 MB cap as Android) and updates on every mutation/capture/import. All
  mutations also persist natively (app-private Documents store, same
  id+extension naming as Android).
- **Reminders**: full port of Reminders.java's due-date logic onto
  UNUserNotificationCenter. iOS runs no code at fire time, so each reminder
  arms its next TWO occurrences and re-arms on sync/foreground/notification
  interaction; snooze (+15 min) and Log-it actions mirror Android, with the
  log/navigation hand-off delivered to the page via `__pvReminderLog` /
  `__pvReminderNav`. Low-vial alerts keep the once-per-vial-per-date rule.
  Exact-alarm APIs don't exist on iOS; `canExact()` returns true and the
  settings row is hidden by the core's own logic.
- **Billing**: StoreKit 2 behind the identical `__onBilling` JSON contract
  (statuses unknown/connecting/ready/unavailable; owned[]; products{id:{price}}).
  Products `pro_monthly` / `pro_yearly` (ASC subscriptions $0.99/mo, $9.99/yr —
  creation pending the app record, see below). No iOS grandfathering concept
  invented; the core's grandfather logic simply never triggers on iOS.
- **HealthKit**: read-only steps (7-day), latest weight (kg→lb as Android),
  sleep (7-day), same status/summary JSON shapes and `__pvHealth` push.
  HealthKit capability enabled on the App ID; `App.entitlements` mirrors the
  API-generated profile's grant (incl. `healthkit.access: [health-records]` —
  declared because the profile grants it; the app never requests clinical
  record types).
- **PDF**: the clinician summary is rendered with the same layout numbers as
  Android's PdfShare (A4, margins, type sizes) and shared via the share sheet.
- **Home-screen widget: DEFERRED** (explicitly, per the port plan — the one
  genuinely new iOS piece; needs an app-group + widget extension target).

## QC (all local, repeatable)

- `qc/harness.mjs` (jsdom + the EXACT shim extracted from the Swift source +
  a mock native side): **40 passed, 0 failed** — bridge surface (24 methods),
  file-store round-trips, Health/permission sync returns, the full tier flow
  over `__onBilling` (free → priced → owned → Pro, tier record persisted),
  all 16 remaining tabs navigate, renderAll() end-to-end, reminder payload
  shape matches Reminders.java's contract, cuts verified in the live DOM.
- **Cut scan** over shipped bytes: promo hashes/salt/checker, calculator ids,
  PRICES dataset + vendor names, "Google Play"/"Play Store" — all absent.
- **No-dosing-recommendations scan**: 2 hits, both adjudicated clean — a
  cited TRIUMPH-1 trial-protocol description in the research view (trial
  reporting, not advice) and a negation disclaimer ("…not a dosing guide").
  Disclaimers present: "gives no dose recommendations" (summary export),
  "talk to a qualified clinician" (in-app footer + library).

## CI evidence (merg357/vialera-ios, workflow "iOS build")

- Compile-proof GREEN: run **47221656531** (`** ARCHIVE SUCCEEDED **`, commit
  6077506) and run **47222671579** on HEAD `0e4757d`.
- Signed run **47222671205** (HEAD): archive signed with "Vialera App Store"
  profile + Apple Distribution identity, **`** EXPORT SUCCEEDED **`**, then
  altool stopped with the app-record error below.
- Fix history (all in git log): StoreKit 2 availability → deployment target
  15.0; iOS 26 SDK `compression_stream` memberwise init (no zero-arg init),
  non-optional pointer fields, 2-arg field-based `compression_stream_process`,
  Swift exclusivity on the dst buffer; export "HealthKit feature" error →
  root cause was the ExportOptions `provisioningProfiles` key corrupted by
  the template adaptation (`com.mergifystudios.vialera` instead of
  `com.mergifystudios.pepvault`), so export never consulted the profile.

## Blocker — the one web-UI step (for the parent/browser lane)

Creating an app record is forbidden via the ASC API
(`POST /v1/apps` → 403 "The resource 'apps' does not allow 'CREATE'").
altool confirms: `Cannot determine the Apple ID from Bundle ID
'com.mergifystudios.pepvault' and platform 'IOS'`.

**Needed (App Store Connect web UI, ~2 minutes):** My Apps → + → New App →
iOS, name **Vialera: Peptide Tracker**, primary language English (U.S.),
bundle ID **com.mergifystudios.pepvault**, SKU **vialera-ios**, Full Access.

Immediately after that, this lane can finish without any further UI:
1. Create subscription group "Vialera Pro" + `pro_monthly` ($0.99) and
   `pro_yearly` ($9.99) with localizations (copy in appstore/listing.md) — API.
2. Re-dispatch the signed workflow → altool upload → build appears in ASC.
3. Verify processingState VALID via API; answer export compliance
   (usesNonExemptEncryption already false in Info.plist).
4. Attach the build to TestFlight (internal testing).

## App Store pack (in repo `appstore/`)

- `listing.md` — name/subtitle/description/keywords with the three cuts
  reflected; subscription copy; privacy/support URLs (mergify.fwh.is pages,
  live); privacy declaration = Data Not Collected.
- `review-notes.md` — 1.4.1/1.4.2/1.4.3 posture, HealthKit justification,
  subscription notes for the reviewer.
- `screenshot-plan.md` — iPhone 6.9" set of 6 (capture at submission time).

## Deferred items (explicit)

- **Home-screen widget** — deferred this pass (see above).
- **ASC app record + subscriptions + TestFlight upload** — gated on the one
  web-UI step above; everything downstream is API/CI and ready.
- **Screenshots** — submission-time item (plan written).
- **App Review submission** — out of scope for this pass by instruction.
