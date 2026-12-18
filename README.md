# Rudero

A free, private training computer for **SportPlus rowing machines with a Cardiofit console**, for iPhone, iPad and Mac.

The vendor's "Cardiofit" app disappeared from the stores. Rudero keeps these rowers useful: it connects over Bluetooth LE, shows what the console measures, sets the resistance and keeps a logbook. No account, no server, no tracking, no subscription.

> Rudero is an independent project and is not affiliated with SportPlus or the makers of the original Cardiofit app. The names are used only to describe which machines the app works with.

## Features

- **Training computer:** strokes, stroke rate, distance, pace per 500 m, calories, heart rate, time and resistance level, readable from the seat.
- **Workouts:** free rowing; targets by time, distance, calories or strokes; intervals; the 10 classic resistance programs plus your own; heart-rate-controlled programs; a ghost or target pace to race against; spoken announcements; a stroke-rate pacer.
- **Row while watching:** a compact layout next to other apps (Split View, small Mac window) and the key values in Picture in Picture above a full-screen video.
- **Logbook:** history, charts, statistics, personal bests, a weekly goal; export as CSV, TCX or FIT.
- **Opt-in ecosystem:** Apple Health, and sync between your devices through your own iCloud.
- **Demo mode:** a simulated rower, so the app can be tried without the machine.
- **Languages:** English, German, French, Italian, Spanish, Dutch, Polish.

Supported machines: Cardiofit rowing machines with motorised resistance (device type `0x52`) and with a manual brake (`0x56`, display only). Other Cardiofit machines (bikes, treadmills, ellipticals) and other rowers (FTMS) are not supported.

## Requirements

- iOS / iPadOS 17.0 or later (including the iPad 6th generation), macOS 14.0 or later
- Building: Xcode 27.2 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Build and test

Run from the repository root:

```sh
xcodegen generate --spec app/project.yml
swift test --package-path app/RowerKit
xcodebuild -project app/Rower.xcodeproj -scheme Rower -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO -quiet build
xcodebuild -project app/Rower.xcodeproj -scheme Rower -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO -quiet build
```

To run on your own device, copy `app/Config/Local.xcconfig.example` to `app/Config/Local.xcconfig` and set your team. More in [docs/development.md](docs/development.md).

## Repository layout

```
app/project.yml          XcodeGen spec (the .xcodeproj is generated, not committed)
app/Config/              shared build settings; Local.xcconfig for your signing team (git-ignored)
app/Rower/               the app: SwiftUI features, Bluetooth device layer, persistence, Health, iCloud
app/RowerKit/            pure Swift package: protocol, session engine, programs, pace, exports (swift test)
app/RowerTests/          app unit tests, including the state gallery snapshots
app/RowerUITests/        UI tests for tap paths
app/StoreKit/            StoreKit configuration for the tip jar (local testing)
docs/                    vision, requirements, architecture decisions, protocol, legal texts
```

`Rower` is the internal code name: folders, targets, the Swift package `RowerKit` and the bundle identifiers keep it. Everything users see is called Rudero.

## Documentation

- [Bluetooth protocol of the Cardiofit console](docs/cardiofit-protocol.md)
- [Vision](docs/vision.md) and [requirements](docs/requirements.md)
- [Architecture decision records](docs/adr/)
- [Development notes](docs/development.md)
- [Privacy policy](docs/privacy.md) · [Datenschutzerklärung](docs/privacy.de.md)
- [Health and safety notice](docs/health-notice.md) · [Gesundheitshinweis](docs/health-notice.de.md)

## How Rudero is built

Rudero is developed with [Claude Code](https://claude.com/claude-code), Anthropic's AI coding agent. Most of the code, tests and documentation were written by Claude. The author decides the requirements and the design, approves every development plan, tests each stage on the real rowing machine with iPhone, iPad and Mac, and approves the result before it is merged.

## Contributing

Bug reports, logs from other Cardiofit consoles and pull requests are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) first.

## Licence

Copyright © 2022–2026 Sebastian Rettig. Licensed under the [European Union Public Licence v. 1.2](LICENSE) or later, with an additional permission for distribution through app stores (see the top of `LICENSE`).
