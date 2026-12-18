import SwiftUI

/// Display settings of the live screen (UC-09 AC2, UC-26 AC2): main value and, in the compact
/// layout, the three secondary slots. A `Form` with inline pickers instead of a `Menu`: a menu's
/// content is rebuilt by every 1 s refresh of the live screen, which closes it on macOS and resets
/// its scroll position on iPad. The view is `Equatable` on its displayed values, so the refresh
/// does not touch it while it is open.
struct LiveDisplaySettingsView: View, Equatable {
    var hero: LiveMetric
    var compactSecondary: [LiveMetric]
    /// Shows the slot pickers; only the compact layout has secondary slots.
    var showsCompactSlots: Bool
    /// Number of slots the layout on screen shows: 3 compact, 2 in the landscape rails layout.
    var compactSlotCount = 3
    /// Picture in Picture (UC-29 AC4); the section exists only where the device supports it.
    var pipSupported = false
    var pipActive = false
    var pipPossible = false
    var pipAutoStart = true
    var pipStartFailed = false
    /// The PiP drawing of this device; the third slot is not in the iPhone's PiP (S11a Decision 6).
    var pipVariant: PiPLayoutVariant?
    /// The iPad's PiP format picker below the switches (UC-29 AC9d, same setting as Settings → Display).
    var pipFormatOffered = false
    var pipFormat = PiPFormat.standard
    var onSetHero: (LiveMetric) -> Void = { _ in }
    var onSetCompactSecondary: (Int, LiveMetric) -> Void = { _, _ in }
    var onSetPiP: (Bool) -> Void = { _ in }
    var onSetPiPAutoStart: (Bool) -> Void = { _ in }
    var onSetPiPFormat: (PiPFormat) -> Void = { _ in }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.hero == rhs.hero && lhs.compactSecondary == rhs.compactSecondary
            && lhs.showsCompactSlots == rhs.showsCompactSlots && lhs.compactSlotCount == rhs.compactSlotCount
            && lhs.pipSupported == rhs.pipSupported && lhs.pipActive == rhs.pipActive
            && lhs.pipPossible == rhs.pipPossible && lhs.pipAutoStart == rhs.pipAutoStart
            && lhs.pipStartFailed == rhs.pipStartFailed && lhs.pipVariant == rhs.pipVariant
            && lhs.pipFormatOffered == rhs.pipFormatOffered && lhs.pipFormat == rhs.pipFormat
    }

    /// Number of slot pickers: with PiP always three (PiP shows three values), else the layout's.
    static func slotPickerCount(pipSupported: Bool, showsCompactSlots: Bool, compactSlotCount: Int) -> Int {
        if pipSupported { return 3 }
        return showsCompactSlots ? min(max(compactSlotCount, 0), 3) : 0
    }

    /// "Show Picture in Picture" is off-limits while PiP is neither possible nor open.
    static func pipSwitchDisabled(possible: Bool, active: Bool) -> Bool { !possible && !active }

    enum PiPFooter: Equatable { case normal, failed, unavailable }

    static func pipFooter(startFailed: Bool, possible: Bool, active: Bool) -> PiPFooter {
        if startFailed { return .failed }
        return pipSwitchDisabled(possible: possible, active: active) ? .unavailable : .normal
    }

    var body: some View {
        Form {
            if pipSupported { pipSection }
            picker("Main value", selection: hero, slot: nil, unavailable: [])
            let pickers = Self.slotPickerCount(pipSupported: pipSupported, showsCompactSlots: showsCompactSlots,
                                               compactSlotCount: compactSlotCount)
            if pickers > 0 {
                let slots = LiveMetric.compactSlots(hero: hero, selection: compactSecondary)
                ForEach(0..<pickers, id: \.self) { index in
                    // Metrics shown as the hero or in another slot are not selectable (UC-09 AC2).
                    var used = Set(slots)
                    used.insert(hero)
                    used.remove(slots[index])
                    return picker(Self.slotTitle(index: index, variant: pipSupported ? (pipVariant ?? .regular) : nil).key, selection: slots[index], slot: index, unavailable: used)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var pipSection: some View {
        let disabled = Self.pipSwitchDisabled(possible: pipPossible, active: pipActive)
        return Section {
            Toggle("Show Picture in Picture", isOn: Binding(get: { pipActive }, set: { onSetPiP($0) }))
                .disabled(disabled)
                .accessibilityIdentifier("display.pip")
            Toggle("Start when leaving Rudero", isOn: Binding(get: { pipAutoStart }, set: { onSetPiPAutoStart($0) }))
                .accessibilityIdentifier("display.pipAutoStart")
            if pipFormatOffered {
                Picker("Format", selection: Binding(get: { pipFormat }, set: { onSetPiPFormat($0) })) {
                    ForEach(PiPFormat.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("display.pipFormat")
            }
        } header: {
            Text("Picture in Picture")
        } footer: {
            switch Self.pipFooter(startFailed: pipStartFailed, possible: pipPossible, active: pipActive) {
            case .normal:
                Text("Your live values float over other apps, such as a video. Play/pause in the floating window pauses the workout.")
            case .failed:
                Text("Picture in Picture could not start. Try again.").foregroundStyle(.red)
            case .unavailable:
                Text("Picture in Picture is not available right now.").foregroundStyle(.red)
            }
        }
    }

    /// `slot` nil = main value, else the index of the compact slot.
    private func picker(_ title: LocalizedStringKey, selection: LiveMetric, slot: Int?,
                        unavailable: Set<LiveMetric>) -> some View {
        Section {
            Picker(title, selection: Binding(get: { selection }, set: { select($0, slot: slot) })) {
                ForEach(LiveMetric.allCases) { metric in
                    let disabled = unavailable.contains(metric)
                    Text(metric.title)
                        .foregroundStyle(disabled ? .secondary : .primary)
                        .selectionDisabled(disabled)
                        .accessibilityIdentifier("display.\(slot.map(String.init) ?? "hero").\(metric.rawValue)")
                        .tag(metric)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text(title)
        }
    }

    private func select(_ metric: LiveMetric, slot: Int?) {
        if let slot {
            // Fallback where `selectionDisabled` has no effect (macOS radio group).
            let slots = LiveMetric.compactSlots(hero: hero, selection: compactSecondary)
            guard metric == slots[slot] || (metric != hero && !slots.contains(metric)) else { return }
            onSetCompactSecondary(slot, metric)
        } else {
            onSetHero(metric)
        }
    }

    enum SlotTitle: Equatable {
        case value1PiP, value2PiP, value3PiP, value3Compact, compact1, compact2, compact3

        var key: LocalizedStringKey {
            switch self {
            case .value1PiP: "Value 1 · Compact layout and Picture in Picture"
            case .value2PiP: "Value 2 · Compact layout and Picture in Picture"
            case .value3PiP: "Value 3 · Compact layout and Picture in Picture"
            case .value3Compact: "Value 3 · Compact layout"
            case .compact1: "Compact slot 1"
            case .compact2: "Compact slot 2"
            case .compact3: "Compact slot 3"
            }
        }
    }

    /// `variant` is nil without PiP; the iPhone's PiP shows only two values, so slot 3 serves the compact layout only.
    static func slotTitle(index: Int, variant: PiPLayoutVariant?) -> SlotTitle {
        guard let variant else { return [.compact1, .compact2, .compact3][min(max(index, 0), 2)] }
        switch index {
        case 0: return .value1PiP
        case 1: return .value2PiP
        default: return variant == .phone ? .value3Compact : .value3PiP
        }
    }
}

/// Sheet chrome (own navigation stack, title, Done) around `LiveDisplaySettingsView`.
struct LiveDisplaySettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    var settings: LiveDisplaySettingsView

    var body: some View {
        NavigationStack {
            settings
                .equatable()
                .navigationTitle(Text("Display"))
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 320, minHeight: 420)
        #endif
        .presentationDetents([.medium, .large])
    }
}

#if DEBUG
#Preview("Display settings: full") {
    LiveDisplaySettingsView(hero: .distance, compactSecondary: [.time, .pace, .heartRate], showsCompactSlots: false)
}
#Preview("Display settings: compact") {
    LiveDisplaySettingsView(hero: .distance, compactSecondary: [.time, .pace, .heartRate], showsCompactSlots: true)
}
#Preview("Display settings: landscape (2 slots)") {
    LiveDisplaySettingsView(hero: .distance, compactSecondary: [.time, .pace, .heartRate], showsCompactSlots: true,
                            compactSlotCount: 2)
}
#Preview("Display settings: Picture in Picture") {
    LiveDisplaySettingsView(hero: .distance, compactSecondary: [.time, .pace, .heartRate], showsCompactSlots: false,
                            pipSupported: true, pipPossible: true, pipVariant: .regular)
}
#Preview("Display settings: Picture in Picture (iPhone)") {
    LiveDisplaySettingsView(hero: .distance, compactSecondary: [.time, .pace, .heartRate], showsCompactSlots: false,
                            pipSupported: true, pipPossible: true, pipVariant: .phone)
}
#Preview("Display settings: Picture in Picture, iPad format wide") {
    LiveDisplaySettingsView(hero: .distance, compactSecondary: [.time, .pace, .heartRate], showsCompactSlots: false,
                            pipSupported: true, pipPossible: true, pipVariant: .wide, pipFormatOffered: true,
                            pipFormat: .wide)
}
#Preview("Display settings: Picture in Picture active") {
    LiveDisplaySettingsView(hero: .distance, compactSecondary: [.time, .pace, .heartRate], showsCompactSlots: false,
                            pipSupported: true, pipActive: true, pipPossible: true)
}
#Preview("Display settings: Picture in Picture failed") {
    LiveDisplaySettingsView(hero: .distance, compactSecondary: [.time, .pace, .heartRate], showsCompactSlots: false,
                            pipSupported: true, pipPossible: true, pipStartFailed: true)
}
#Preview("Display settings: Picture in Picture unavailable") {
    LiveDisplaySettingsView(hero: .distance, compactSecondary: [.time, .pace, .heartRate], showsCompactSlots: false,
                            pipSupported: true)
}
#Preview("Display settings sheet") {
    LiveDisplaySettingsSheet(settings: LiveDisplaySettingsView(
        hero: .pace, compactSecondary: [.time, .distance, .heartRate], showsCompactSlots: true))
}
#endif
