# Development

## Prerequisites

- macOS with Xcode 27.2 (iOS 27.2 simulator runtime, simulator "iPhone 17").
- XcodeGen: `brew install xcodegen`.

## Commands

Run from the repository root.

- Generate project: `xcodegen generate --spec app/project.yml`
- Logic tests: `swift test --package-path app/RowerKit`
- Build iOS: `xcodebuild -project app/Rower.xcodeproj -scheme Rower -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO -quiet build`
- Build macOS: `xcodebuild -project app/Rower.xcodeproj -scheme Rower -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO -quiet build`
- UI/unit tests app: `xcodebuild -project app/Rower.xcodeproj -scheme Rower -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO -quiet test`
- App unit tests only: `xcodebuild -project app/Rower.xcodeproj -scheme Rower -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO -quiet test -only-testing:RowerTests`
- Gallery snapshots (PNG of every gallery state plus an `index.html` contact sheet): `TEST_RUNNER_SNAPSHOT_DIR=$PWD/.build/snapshots/ios TEST_RUNNER_SNAPSHOT_FILTER=home.,live. xcodebuild -project app/Rower.xcodeproj -scheme Rower -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO -quiet test -only-testing:RowerTests/GallerySnapshotTests`. Without the filter all states are rendered; `TEST_RUNNER_SNAPSHOT_SCHEME=dark` for dark mode.
- Release builds: the iOS and macOS build commands with `-configuration Release` added (gallery and spikes are excluded there)
  - iOS Release: `xcodebuild -project app/Rower.xcodeproj -scheme Rower -configuration Release -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO -quiet build`
  - macOS Release: `xcodebuild -project app/Rower.xcodeproj -scheme Rower -configuration Release -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO -quiet build`

The `.xcodeproj` and the generated `app/Rower/Info.plist` are git-ignored; both come from `app/project.yml`. Re-run the generate command after changing it. The app version comes from `MARKETING_VERSION` in `app/Config/Base.xcconfig`.

## Signing

Command-line builds need no team (`CODE_SIGNING_ALLOWED=NO`). For Xcode runs on a device or Mac:

1. `cp app/Config/Local.xcconfig.example app/Config/Local.xcconfig`
2. Set `DEVELOPMENT_TEAM` to your Apple team id. `Local.xcconfig` is git-ignored; never commit it.

## Running on the iPad 6th generation (iPadOS 17.7)

1. Connect the iPad to the Mac, tap "Trust" on the iPad, and pair it with Xcode (Window > Devices and Simulators). The Developer Mode switch appears on the iPad only after this pairing.
2. On the iPad: Settings > Privacy & Security > Developer Mode > on (restarts the device).
3. Generate the project, open `app/Rower.xcodeproj` in Xcode, select the iPad as destination, press Run. On first launch trust the developer profile on the iPad (Settings > General > VPN & Device Management) if asked.
4. Pass = the app installs, launches and the debugger attaches.

Xcode 27.2 deploys to and debugs the iPad 6 (iPadOS 17.7.10) directly; no older Xcode is needed (see [ADR 0001](adr/0001-architecture.md)).

## State gallery

Debug builds only. Settings (gear button) > Developer > "State gallery". Choose a state, then use the toolbar menus to switch language, light/dark, width and Dynamic Type. Gallery states must not bring their own `NavigationStack` (the gallery's stack would nest it); screens that are presented with navigation chrome are split into a wrapper and a content view, as `SettingsView`/`SettingsForm`. It is absent from Release builds.

## Picture in Picture (iOS)

Production code in `app/Rower/Features/PiP/` (S11): `PiPController` renders `PiPContentView` once per second into an `AVSampleBufferDisplayLayer` hosted 2 × 2 pt behind the live screen (`PiPLayerHost`); the pure rules are in `PiPPlayback`. The S01 spike that proved the approach on the iPad 6 was removed; its result is in [ADR 0003](adr/0003-pip-spike.md). System PiP cannot be driven by UI tests; the PiP content is checked with the `pip.*` gallery states.

## Testing at the rower

Debug builds only. Settings > Developer > "Rower debug" shows everything the device layer knows. Procedure with the real rower:

1. Switch the rower on, open the app. Check the Home states (searching, then "Connected to ...").
2. Open Settings > Developer > Rower debug. Observe the values with the run state *Pause* (idle) and note whether the console sends status frames at all; then switch to *Running* and row a few strokes (SPM, strokes, distance, kcal, grip HR update).
3. Change the level with the stepper and feel or see it on the console; "Last command" shows the sent bytes.
4. Press the console buttons (start, pause, level): flags and values appear; the console reverts to the app's state within 1 s (expected in S02).
5. "Export log" (share sheet) and keep the text as evidence. The log keeps only the last 50 frames (about 15-20 s), so export right after the situation you want to record.

Demo mode (no rower): Settings > Demo mode on, open Rower debug. Values change every second; the run state and level change the sent command. The "Trigger scenario" menu (demo only) runs each scenario once: connection loss and reconnect show state *reconnecting*, counter reset keeps the totals running, malformed/split/merged frames show up in the log, manual rower hides the level stepper, missing device info shows "assumed".

## Forking

The identifiers below belong to the author's Apple developer account. A fork that is signed and distributed needs its own:

- Bundle ids: `bundleIdPrefix` and `PRODUCT_BUNDLE_IDENTIFIER` in `app/project.yml`.
- iCloud container: `iCloud.de.rettig.rower` in `app/Rower/Rower.entitlements`, `app/Rower/Rower-macOS.entitlements` and `WorkoutStore.cloudKitContainerID`.
- Tip products: the product ids in `app/Rower/Tips/TipJar.swift` and `app/StoreKit/Tips.storekit`, created in your own App Store Connect.
- Contact data: whoever distributes a build is the controller under the GDPR, so publish your own privacy policy and set your own contact address in `Local.xcconfig`.

Logger subsystems and the backup format marker (`de.rettig.rower.backup`) can stay; changing the marker would make existing backups unreadable.
