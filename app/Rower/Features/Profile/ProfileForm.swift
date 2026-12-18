import RowerKit
import SwiftUI

/// Parses what the user typed into a profile number field.
enum ProfileInput {
    enum Result: Equatable {
        case empty
        case valid(Int)
        case invalid
    }

    /// Empty text clears the value; digits inside `range` are valid; everything else is invalid.
    static func parse(_ text: String, in range: ClosedRange<Int>) -> Result {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return .empty }
        guard trimmed.allSatisfy(\.isASCII), let value = Int(trimmed), range.contains(value) else { return .invalid }
        return .valid(value)
    }

    /// Shown in red: an entry that more digits cannot make valid (not a number, as many digits as the
    /// upper bound, or above it). A shorter prefix such as "19" for a year is not marked while typing.
    static func showsError(_ text: String, in range: ClosedRange<Int>) -> Bool {
        guard parse(text, in: range) == .invalid else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.allSatisfy(\.isASCII), let value = Int(trimmed), value >= 0 else { return true }
        return trimmed.count >= String(range.upperBound).count || value > range.upperBound
    }

    /// The prompt of an empty field: the allowed range.
    static func rangePrompt(_ range: ClosedRange<Int>) -> String { "\(range.lowerBound)–\(range.upperBound)" }
}

/// The profile rows (UC-21 AC1) as a value view; used in Settings and in onboarding, inside a `Form`.
///
/// The fields are numeric text fields with a number pad instead of menus: the menus held about 530
/// entries and blocked the main thread for 350–570 ms (S09 C8, NFR-24). A value is stored as soon as it
/// is valid; a field left with an invalid entry goes back to the value it had before editing.
struct ProfileForm: View {
    /// Onboarding keeps the intro as the first row; Settings puts it in the section footer and
    /// moves the maximum heart rate hint to the zones footer (S11b Decision 6).
    enum Style { case onboarding, settings }

    var style: Style = .onboarding
    var profile: Profile
    var weightUnit: WeightUnit
    var year: Int = CurrentYear.value
    var onChange: (Profile) -> Void = { _ in }
    var onChangeUnit: (WeightUnit) -> Void = { _ in }
    /// A "Close keyboard" button above the number pad. Onboarding leaves it out: its Done button sits
    /// right above the number pad and the button would float over it (S09 C11 review).
    var keyboardCloseButton = true
    /// No section header: both screens are titled "Profile" (draft B). Onboarding adds a note to the
    /// footer, so the whole form fits above Done and Skip on an iPhone (NFR-21).
    var footerNote: LocalizedStringKey?
    /// Onboarding explains the sex row in the footer (UC-31 AC2).
    var showsCalorieNote = false

    var body: some View {
        Section {
            if style == .onboarding {
                Text("Year of birth, weight, sex and maximum heart rate are used for heart rate zones and calories. Everything is optional and stays on this device unless you turn on Sync via iCloud.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ProfileNumberField(title: "Year of birth", value: profile.birthYear,
                               range: Profile.birthYearRange(in: year), id: "profile.birthYear",
                               keyboardCloseButton: keyboardCloseButton) { value in
                update { $0.birthYear = value }
            }
            if let age = profile.age(in: year) {
                LabeledContent("Age") { Text(age, format: .number) }
            }
            weightField
            ProfileSexRow(sex: profile.sex) { value in
                update { $0.sex = value }
            }
            ProfileNumberField(title: "Maximum heart rate", value: profile.maxHROverride,
                               range: Profile.maxHRRange, emptyPrompt: "Automatic", unit: "bpm",
                               id: "profile.maxHR", keyboardCloseButton: keyboardCloseButton) { value in
                update { $0.maxHROverride = value }
            }
            ProfileNumberField(title: "Resting heart rate", value: profile.restingHR,
                               range: Profile.restingHRRange, unit: "bpm", id: "profile.restingHR",
                               keyboardCloseButton: keyboardCloseButton) { value in
                update { $0.restingHR = value }
            }
            if style == .onboarding {
                NavigationLink("Privacy policy") { PrivacyView() }
                    .accessibilityIdentifier("profile.privacy")
            }
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if style == .settings {
                    Text("Used for heart rate zones and calories. Optional; stays on this device unless you turn on Sync via iCloud.")
                } else {
                    Text("Leave the maximum heart rate empty to use 208 − 0.7 × age.")
                }
                if showsCalorieNote {
                    Text("With year of birth, weight and sex, Rudero estimates calories from your heart rate; the rower's own value does not know who is rowing.")
                }
                if let footerNote { Text(footerNote) }
                if style == .settings { PrivacyFooterLink() }
            }
        }
    }

    /// kg / lb beside the weight field: one row instead of two.
    private var unitPicker: some View {
        Picker("Weight unit", selection: Binding(get: { weightUnit }, set: { onChangeUnit($0) })) {
            Text("kg").tag(WeightUnit.kg)
            Text("lb").tag(WeightUnit.lb)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 96)
    }

    private func update(_ change: (inout Profile) -> Void) {
        var copy = profile
        change(&copy)
        onChange(copy)
    }

    @ViewBuilder private var weightField: some View {
        switch weightUnit {
        case .kg:
            ProfileNumberField(title: "Weight", value: profile.weightKg.map { Int($0.rounded()) },
                               range: Profile.weightRangeKg, id: "profile.weight",
                               keyboardCloseButton: keyboardCloseButton, accessory: unitPicker) { value in
                update { $0.weightKg = value.map(Double.init) }
            }
            .id(WeightUnit.kg)
        case .lb:
            ProfileNumberField(title: "Weight", value: profile.weightKg.map(Profile.pounds(fromKg:)),
                               range: Profile.weightRangeLb, id: "profile.weight",
                               keyboardCloseButton: keyboardCloseButton, accessory: unitPicker) { value in
                update { $0.weightKg = value.map(Profile.kg(fromPounds:)) }
            }
            .id(WeightUnit.lb)
        }
    }
}

/// Label and value of the sex menu (UC-31 AC2): in two lines on a narrow row, in one line from
/// `CalorieSettingRules.sexRowInlineMinWidth`. A `Layout` decides by the proposed width (pure rule,
/// no `ViewThatFits`, no measuring state). The menu has three entries; the number fields stay
/// text fields because their menus held about 530 entries (NFR-24).
struct SexRowLayout: Layout {
    var spacing: CGFloat = 8
    var controlMaxWidth: CGFloat = 300

    private func inline(_ proposal: ProposedViewSize) -> Bool {
        guard let width = proposal.width, width.isFinite else { return true }
        return CalorieSettingRules.sexRowIsInline(width: width)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        if inline(proposal) {
            let label = subviews[0].sizeThatFits(.unspecified)
            let control = subviews[1].sizeThatFits(ProposedViewSize(width: controlMaxWidth, height: nil))
            return CGSize(width: width ?? label.width + spacing + control.width, height: max(label.height, control.height))
        }
        let label = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
        let control = subviews[1].sizeThatFits(ProposedViewSize(width: width, height: nil))
        return CGSize(width: width ?? max(label.width, control.width), height: label.height + spacing + control.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        if inline(ProposedViewSize(width: bounds.width, height: nil)) {
            let controlWidth = controlMaxWidth
            subviews[1].place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing,
                              proposal: ProposedViewSize(width: controlWidth, height: nil))
            subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
                              proposal: ProposedViewSize(width: max(0, bounds.width - controlWidth - spacing), height: nil))
        } else {
            let label = subviews[0].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            subviews[0].place(at: bounds.origin, anchor: .topLeading,
                              proposal: ProposedViewSize(width: bounds.width, height: nil))
            subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY + label.height + spacing), anchor: .topLeading,
                              proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}

/// A settings row that is one menu: the whole row, title included, opens it (S10 Decision 17).
/// VoiceOver reads one element with the title as label and the current value. `stacksWhenNarrow`
/// puts the value below the title on a narrow row (`SexRowLayout`).
struct MenuRow<Items: View>: View {
    let title: LocalizedStringKey
    let value: LocalizedStringKey
    var stacksWhenNarrow = false
    let identifier: String
    @ViewBuilder var items: Items

    private var valueLabel: some View {
        HStack(spacing: 4) {
            Text(value)
            Image(systemName: "chevron.up.chevron.down").imageScale(.small)
        }
        .foregroundStyle(.tint)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    var body: some View {
        #if os(macOS)
        // The borderless menu style drops custom label content on the Mac, so the value is the
        // plain-text label of the menu and the title sits beside it.
        HStack {
            Text(title)
            Spacer()
            Menu {
                items
            } label: {
                Text(value)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel(Text(title))
            .accessibilityValue(Text(value))
            .accessibilityIdentifier(identifier)
        }
        #else
        Menu {
            items
        } label: {
            Group {
                if stacksWhenNarrow {
                    SexRowLayout {
                        Text(title).foregroundStyle(.primary)
                        valueLabel
                    }
                } else {
                    HStack {
                        Text(title).foregroundStyle(.primary)
                        valueLabel
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(value))
        .accessibilityIdentifier(identifier)
        #endif
    }
}

struct ProfileSexRow: View {
    var sex: Sex
    var onChange: (Sex) -> Void

    static func label(_ sex: Sex) -> LocalizedStringKey {
        switch sex {
        case .notSpecified: "Not specified"
        case .female: "Female"
        case .male: "Male"
        }
    }

    var body: some View {
        MenuRow(title: "Sex (for the calorie estimate)", value: Self.label(sex), stacksWhenNarrow: true,
                identifier: "profile.sex") {
            ForEach(Sex.allCases, id: \.self) { option in
                Button { onChange(option) } label: {
                    if option == sex {
                        Label(Self.label(option), systemImage: "checkmark")
                    } else {
                        Text(Self.label(option))
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// One numeric profile row: label, number-pad field (prompt = allowed range) and unit, or an
/// accessory such as the weight unit picker in place of the unit.
struct ProfileNumberField<Accessory: View>: View {
    let title: LocalizedStringKey
    let value: Int?
    let range: ClosedRange<Int>
    var emptyPrompt: LocalizedStringKey?
    var unit: LocalizedStringKey?
    let id: String
    var keyboardCloseButton = true
    let accessory: Accessory
    let onCommit: (Int?) -> Void

    @State private var text: String
    /// The value when the field got focus: an entry left invalid goes back to it, not to a valid
    /// prefix stored while typing (typing 350 stores 35 on the way).
    @State private var valueBeforeEditing: Int?
    @FocusState private var focused: Bool

    init(title: LocalizedStringKey, value: Int?, range: ClosedRange<Int>, emptyPrompt: LocalizedStringKey? = nil,
         unit: LocalizedStringKey? = nil, id: String, keyboardCloseButton: Bool = true,
         accessory: Accessory, onCommit: @escaping (Int?) -> Void) {
        self.title = title
        self.value = value
        self.range = range
        self.emptyPrompt = emptyPrompt
        self.unit = unit
        self.id = id
        self.keyboardCloseButton = keyboardCloseButton
        self.accessory = accessory
        self.onCommit = onCommit
        _text = State(initialValue: value.map(String.init) ?? "")
    }

    private var isInvalid: Bool { ProfileInput.parse(text, in: range) == .invalid }

    var body: some View {
        // Not `LabeledContent`: it keeps the label on one line and truncates it at 320 pt
        // ("Maximum hear…"); here the label wraps beside a field of fixed width.
        HStack(spacing: 12) {
            Text(title)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true) // the field carries the title for VoiceOver
            HStack(spacing: 8) {
                TextField(title, text: $text,
                          prompt: emptyPrompt.map { Text($0) } ?? Text(verbatim: ProfileInput.rangePrompt(range)))
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    // As wide as the value or prompt: the label keeps the rest of the row.
                    .fixedSize()
                    .frame(minWidth: 44, alignment: .trailing)
                    .foregroundStyle(ProfileInput.showsError(text, in: range) ? Color.red : Color.primary)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .focused($focused)
                    // VoiceOver reads the unit with the field ("Weight, kg"), not as a separate element.
                    .accessibilityLabel(unit.map { Text(title) + Text(verbatim: ", ") + Text($0) } ?? Text(title))
                    .accessibilityIdentifier(id)
                // No unit after "Automatic": the prompt is not a number.
                if let unit, !(text.isEmpty && emptyPrompt != nil) {
                    Text(unit).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                accessory
            }
            .fixedSize()
        }
        // The whole row focuses the field: the field itself is only as wide as its value (NFR-22).
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onChange(of: text) {
            switch ProfileInput.parse(text, in: range) {
            case .empty: onCommit(nil)
            case .valid(let number): onCommit(number)
            case .invalid: break
            }
        }
        .onChange(of: focused) {
            if focused {
                valueBeforeEditing = value
            } else if isInvalid {
                text = valueBeforeEditing.map(String.init) ?? ""
                onCommit(valueBeforeEditing)
            }
        }
        #if os(iOS)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if focused, keyboardCloseButton {
                    Spacer()
                    Button("Close keyboard") { focused = false }
                }
            }
        }
        #endif
    }
}

extension ProfileNumberField where Accessory == EmptyView {
    init(title: LocalizedStringKey, value: Int?, range: ClosedRange<Int>, emptyPrompt: LocalizedStringKey? = nil,
         unit: LocalizedStringKey? = nil, id: String, keyboardCloseButton: Bool = true,
         onCommit: @escaping (Int?) -> Void) {
        self.init(title: title, value: value, range: range, emptyPrompt: emptyPrompt, unit: unit, id: id,
                  keyboardCloseButton: keyboardCloseButton, accessory: EmptyView(), onCommit: onCommit)
    }
}

/// Text rules of the Profile page (S11b Decision 6).
enum ProfileSettingsRules {
    /// "89–106 bpm", the right side of a zone row.
    static func zoneRange(_ range: ClosedRange<Int>) -> String {
        String(localized: "\(range.lowerBound)–\(range.upperBound) bpm")
    }
}

/// Heart rate zones with their bpm ranges (UC-21 AC2, NFR-15); asks for year of birth or HRmax without.
struct HeartRateZonesSettingsSection: View {
    var zones: HeartRateZones?
    @Environment(\.openURL) private var openURL
    /// External pages open only after the user confirms.
    @State private var confirmingLearnMore = false

    /// The hint replaces the zone list when there are no zones.
    static func showsHint(zones: HeartRateZones?) -> Bool { zones == nil }

    var body: some View {
        Section {
            if Self.showsHint(zones: zones) {
                Text("Enter your year of birth or maximum heart rate.")
            } else if let zones {
                ForEach(1...5, id: \.self) { zone in
                    let range = zones.range(of: zone)
                    LabeledContent {
                        Text(verbatim: ProfileSettingsRules.zoneRange(range)).monospacedDigit()
                    } label: {
                        HStack {
                            Circle().fill(HeartRateZoneStyle.color(zone)).frame(width: 12, height: 12)
                            Text(verbatim: HeartRateZoneStyle.name(zone))
                        }
                    }
                    .lineLimit(1)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: HeartRateZoneStyle.title(zone, range: range)))
                }
            }
        } header: {
            Text("Heart rate zones")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Automatic maximum heart rate: 208 − 0.7 × age.")
                Text("Heart rate zones are estimates, not medical advice.")
                Button("Learn more") { confirmingLearnMore = true }
                    .accessibilityIdentifier("zones.learnMore")
                    .confirmationDialog("Open website?", isPresented: $confirmingLearnMore, titleVisibility: .visible) {
                        Button("Open") { openURL(HeartRateZoneStyle.learnMoreURL) }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("The page is on polar.com and opens in your browser.")
                    }
            }
        }
    }
}

#if DEBUG
#Preview("Profile: empty") {
    Form { ProfileForm(profile: Profile(), weightUnit: .kg) }
}

#Preview("Profile: filled, lb") {
    Form { ProfileForm(profile: Fixtures.profile, weightUnit: .lb, year: Fixtures.profileYear) }
}

#Preview("Profile: sex row, wide") {
    Form { ProfileForm(profile: Fixtures.profile, weightUnit: .kg, year: Fixtures.profileYear) }
        .frame(width: 600, height: 600)
}

#Preview("Zones") {
    Form { HeartRateZonesSettingsSection(zones: HeartRateZones(maxHR: 190)) }
}

#Preview("Zones: no profile") {
    Form { HeartRateZonesSettingsSection(zones: nil) }
}
#endif
