# Vialera — App Review notes (draft for submission)

## What the app is
Vialera is a personal tracking and education logbook for people who already
follow peptide protocols prescribed or chosen outside the app. It is the iOS
edition of an app live on Google Play since November 2026. All data is stored
locally on the device; there are no accounts, no servers, and no analytics.

## Compliance posture (1.4.1 / 1.4.2 / 1.4.3)
- The app is a logbook: users record doses THEY have already decided on. The
  app never recommends a dose, a compound, or a protocol. A programmatic scan
  for recommendation language runs in QC (see BUILD-RECORD-IOS.md); shipped
  copy states the app "gives no dose recommendations".
- There is NO calculator that computes a dose or draw volume in the iOS build
  (the Android edition's reconstitution calculator was removed for iOS).
- There are NO prices, vendor names, or purchase links anywhere in the iOS
  build (the Android edition's prices/vendors section was removed for iOS).
  Nothing is sold or sourced in the app.
- Educational library entries describe published pharmacology (class,
  half-life, storage, research status) and carry research-status warnings;
  investigational compounds are labeled as such. A disclaimer ("Vialera is a
  personal tracking tool, not a medical device... talk to a qualified
  healthcare professional") appears in the app and in the exportable summary.

## Subscriptions (3.1.1)
- Vialera Pro is sold ONLY as auto-renewable subscriptions through StoreKit
  (pro_monthly $0.99, pro_yearly $9.99). There is no promo-code or external
  unlock mechanism in the iOS build (removed for iOS).
- Free tier limits are enforced in-app; all subscription state comes from
  StoreKit transaction state.

## HealthKit
- Read-only: step count (7-day total), latest body mass, sleep analysis
  (7-day average). Used only to display a summary beside the user's own logs
  on the Check-in screen. Nothing is written to HealthKit, nothing leaves the
  device. If permission is denied, the rest of the app works unchanged.

## Notifications
- Local notifications only (dose reminders, low-vial reminders). No push
  server, no remote notifications.

## Demo / access
- No login or account exists. All features are reachable immediately; the Pro
  tier can be exercised with a Sandbox Apple ID. The free tier demonstrates
  every feature class (limits are counts, not feature locks, except: photo
  logging, level charts, symptom/adherence screens, Health summary, encrypted
  backup — these show an upgrade prompt in the free tier).
