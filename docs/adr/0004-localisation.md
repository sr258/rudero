# ADR 0004: Localisation

Status: accepted (S01).

All user-visible strings live in String Catalogs (`app/Rower/Resources/Localizable.xcstrings`, `InfoPlist.xcstrings`); English is the base language and the catalogs are edited by hand as JSON. The catalogs declare seven regions (en, de, fr, it, es, nl, pl) from the start, so those languages are known to the system; missing translations fall back to English. Views use localized keys (`Text("…")`, `LocalizedStringKey`, `LocalizedStringResource`) and never `String(localized:)`, because that lets the state gallery switch the language through `.environment(\.locale, …)`. Limitation: strings resolved outside the SwiftUI environment (e.g. `String(localized:)` in logic or system dialogs) ignore that switch; this is acceptable for the gallery. Developer-only text (gallery chrome, state names, spike UI) uses `Text(verbatim:)`, is not translated and is not part of Release builds.
