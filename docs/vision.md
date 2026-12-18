# Vision: Rudero

Status: draft · 2026-11-19 · Owner: Sebastian Rettig

## 1. In one sentence

A simple, private, free app that turns an iPhone, iPad or Mac into a modern training computer for SportPlus Cardiofit rowing machines, so they stay useful after the vendor app disappeared from the stores.

## 2. Problem

SportPlus sold Bluetooth rowing machines with a "Cardiofit" console (for example SP-MR-009-iE). The vendor app ("Cardiofit", developed by Sayhong/appfit.biz) was removed from the App Store and Google Play around 2019. It also had serious connection problems on iOS. Today's owners can choose between:

- the console display alone (no history, no programs, no heart rate strap), or
- subscription platforms such as Kinomap, which SportPlus now recommends. They are expensive and heavyweight for someone who just wants to row and track progress.

Old hardware is affected too. An iPad 6th generation, for example, cannot go past iPadOS 17.7, and many current fitness apps no longer support it.

## 3. Target users

- **Primary:** owners of a SportPlus Cardiofit rower (motorised resistance, device type `0x52`) who train at home and want a training computer that is reliable and free of subscriptions.
- **Secondary:** owners of the manual-brake variant (`0x56`), who get every display and tracking feature but no resistance control.
- **The author:** rows with an iPad 6th generation (iPadOS 17.7) and wants to keep using it.

## 4. Product principles

1. **Keep it simple.** Each feature has to be explainable in one sentence. Platform defaults beat custom UI. No feature exists only because a competitor has it. The whole app is built by one developer in a small number of sessions.
2. **Reliable connection first.** If the rower connects reliably, users will forgive missing features. If it doesn't, nothing else matters. The connection logic is our own proven approach. We do not copy the original app's flow.
3. **Private by default.** There is no server operated by the author, no account, no analytics and no tracking. Data stays on the device. It goes to Apple Health or iCloud only after the user has explicitly agreed.
4. **Generous.** Every feature is free. Supporting the developer is optional and is never a condition for using anything.
5. **Honest numbers.** We show what the console measures. Derived values (pace, the optional calorie estimate from heart rate) are marked as derived. We don't show made-up metrics (no estimated watts).
6. **Open.** The source code is on GitHub under the EUPL 1.2 (copyleft), with an additional permission for distribution through app stores (see `LICENSE`). The App Store build is published under the author's name.

## 5. What the app is

- **Training computer:** live strokes, stroke rate, distance, pace/500 m, calories, heart rate, time and resistance, in large type that can be read from the seat.
- **Workouts:** free rowing; targets by time, distance, calories or strokes; intervals; the 10 classic resistance programs from the original app plus custom ones; heart-rate-controlled programs; racing against a ghost or a target pace; spoken announcements; a pleasant-sounding stroke-rate pacer that is still audible over the rower.
- **Row while watching:** next to YouTube or another app (iPad Split View / Slide Over, small Mac window), with a compact layout that shows what matters and keeps recording in the background. Optionally the key values float above a full-screen video via Picture in Picture (subject to a spike and App Review).
- **Logbook:** history, charts per workout, statistics, personal bests, a weekly goal with a streak; any workout can be exported as CSV, TCX or FIT.
- **Ecosystem (opt-in):** saving workouts to Apple Health, syncing between devices via the user's own iCloud.
- **Everywhere:** iPhone, iPad (from iPadOS 17, including the iPad 6th generation) and Mac (from macOS 14). Each device can connect to the rower itself.
- **Demo mode:** a simulated rower so anyone can try the app (including App Review) without the hardware.
- **Built to be checked:** in debug builds a state gallery renders every screen in every state, including edge cases, on the real device.

## 6. What the app is not (non-goals)

- No support for other machines: no FTMS rowers, no Cardiofit bikes, ellipticals or treadmills, no classic Bluetooth (SPP) consoles.
- No video, maps, virtual worlds, multiplayer or social features.
- No Apple Watch app; heart rate comes from the console grips or a Bluetooth chest strap.
- No Strava or other third-party sync. Users can export a workout file and upload it themselves.
- No multiple user profiles on one device.
- No subscriptions, no ads, no paywalled features, no server.

## 7. Positioning

Subscription platforms cover many machines with video and social features; Rudero covers one family of machines and nothing else.

Rudero is not trying to be an entertainment platform. It wants to be the best *plain training computer* for one specific family of machines.

## 8. Monetisation

- The app is free in full.
- A **tip jar** (three consumable in-app purchases, e.g. small / medium / large) sits in Settings.
- The app suggests a tip **once**, after the 10th saved workout, with a friendly, dismissible note that never comes back. There is no nagging, no badges and no gated features.

## 9. Platform and technology direction

- Swift, SwiftUI, a single multiplatform target (iOS, iPadOS, macOS native, not Catalyst), Universal Purchase.
- Deployment target **iOS/iPadOS 17.0, macOS 14.0**: this is the ceiling of the iPad 6th generation and it unlocks SwiftData, Observation and Swift Charts.
- Apple frameworks only: CoreBluetooth, SwiftData (+ CloudKit), Swift Charts, HealthKit, StoreKit 2, AVSpeechSynthesizer. No third-party dependencies.
- The protocol knowledge comes from [`cardiofit-protocol.md`](cardiofit-protocol.md).

## 10. Languages

English (base), German, French, Italian, Spanish (the languages of the SportPlus rower manuals), plus Dutch and Polish.

## 11. Success criteria

1. The author rows several times a week with the app on the iPad 6th generation and does not miss the console display.
2. Connecting takes no thought: switch the rower on, open the app, it connects within 10 seconds, every time.
3. Version 1.0 is on the App Store (iOS, iPadOS, macOS) with every feature in [`requirements.md`](requirements.md).
4. The tips cover the Apple Developer fee within the first 12 months.
5. At least one other Cardiofit owner reports success (App Store review or GitHub issue).

## 12. Risks

| Risk | Mitigation |
|---|---|
| Only one test device; console variants may behave differently | Robust parsing and fallbacks (resistance 1–24 when device info is missing); ask users for logs via GitHub |
| App Review cannot test without hardware | Demo mode, review notes with a video |
| Trademark ("Cardiofit", "SportPlus") | Use the names only descriptively ("for SportPlus Cardiofit rowers"), never in the app name or icon; disclaimer "not affiliated" |
| The full 1.0 scope competes with "few sessions" | Strict KISS: platform UI, no custom design system, build in the order of the use case groups |
| Tip income too low | See §8 |
| Picture in Picture with self-rendered content may be rejected as misuse of the background mode (guideline 2.5.4) or conflict with YouTube's audio | Spike on the iPad first; the feature is isolated and can be dropped without affecting the release (UC-29) |

## 13. Open questions

- Final app name (must not contain third-party trademarks).
- Whether the console needs the `0x40` user-data command, and whether it sets the console-button bits in status byte 9/10 (needs a capture with our own app).
- Prices of the three tip levels.
- Who proofreads the French, Italian, Spanish, Dutch and Polish translations.
