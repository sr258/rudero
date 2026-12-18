import RowerKit
import SwiftUI

/// The dialog "Weekly goal" with its storage (UC-20 AC1, AC5): a sheet from Home, a pushed page
/// from the Settings row (`inNavigation`; a sheet nested over the Settings sheet did not take taps
/// on iPad, S09 review). Every change is saved at once.
struct WeeklyGoalSheet: View {
    var inNavigation = false
    @AppStorage(WeeklyGoalStorage.historyKey) private var goalData = Data()
    @AppStorage(WeeklyGoalStorage.showOnHomeKey) private var showOnHome = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        WeeklyGoalForm(
            goal: WeeklyGoalStorage.decode(goalData).current(now: Date(), calendar: .current),
            showOnHome: showOnHome,
            onSetGoal: { goalData = WeeklyGoalStorage.setting($0, in: goalData) },
            onSetShowOnHome: { showOnHome = $0 },
            onDone: { dismiss() },
            inNavigation: inNavigation)
    }
}

/// Stateless content of the dialog. Sizes follow NFR-22: − / + 77 pt, quick values and the type
/// switch 44 pt, 20 pt between adjacent targets; Done is the toolbar confirmation action.
struct WeeklyGoalForm: View {
    var goal: WeeklyGoal?
    var showOnHome = true
    var onSetGoal: (WeeklyGoal?) -> Void = { _ in }
    var onSetShowOnHome: (Bool) -> Void = { _ in }
    var onDone: () -> Void = {}
    /// Pushed inside an existing navigation stack (Settings): no own stack and no detents.
    var inNavigation = false

    private var kind: WeeklyGoalKind { WeeklyGoalKind(goal) }

    var body: some View {
        if inNavigation {
            content
        } else {
            NavigationStack { content }
                .presentationDetents(detents)
        }
    }

    private var content: some View {
            ScrollView {
                VStack(spacing: 20) {
                    Picker("Goal", selection: Binding(get: { kind }, set: { onSetGoal($0.defaultGoal) })) {
                        Text("Off").tag(WeeklyGoalKind.off)
                        Text("Distance").tag(WeeklyGoalKind.distance)
                        Text("Time").tag(WeeklyGoalKind.time)
                        Text("Workouts").tag(WeeklyGoalKind.workouts)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.extraLarge)
                    .accessibilityIdentifier("goal.kind")

                    if let goal {
                        stepper(goal)
                        quickValues(goal)
                    }

                    Toggle("Show on Home", isOn: Binding(get: { showOnHome }, set: { onSetShowOnHome($0) }))
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("goal.showOnHome")

                    Text("A streak counts the weeks in a row in which you reached your goal.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding()
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(Text("Weekly goal"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: onDone).accessibilityIdentifier("goal.done")
                }
            }
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
    }

    /// Always full height: a half sheet while the goal is Off looked unfinished (S09a owner test).
    private var detents: Set<PresentationDetent> { [.large] }

    private func stepper(_ goal: WeeklyGoal) -> some View {
        HStack(spacing: 20) {
            stepButton("minus", label: "Decrease goal", direction: -1, goal: goal)
            VStack(spacing: 0) {
                Text(verbatim: "\(goal.intValue)")
                    .font(.system(size: 56, weight: .bold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .accessibilityIdentifier("goal.value")
                Text(verbatim: unit(goal)).font(.title3).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity)
            stepButton("plus", label: "Increase goal", direction: 1, goal: goal)
        }
    }

    private func stepButton(_ symbol: String, label: LocalizedStringKey, direction: Int,
                            goal: WeeklyGoal) -> some View {
        Button {
            onSetGoal(kind.goal(value: kind.stepped(goal.intValue, direction: direction)))
        } label: {
            Image(systemName: symbol).font(.title.weight(.bold))
                .frame(width: 77, height: 77)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .accessibilityLabel(Text(label))
        .accessibilityIdentifier("goal.\(symbol)")
    }

    private func quickValues(_ goal: WeeklyGoal) -> some View {
        HStack(spacing: 20) {
            ForEach(kind.quickValues, id: \.self) { value in
                Button { onSetGoal(kind.goal(value: value)) } label: {
                    Text(verbatim: "\(value)").lineLimit(1).minimumScaleFactor(0.5)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(goal.intValue == value ? .accentColor : .secondary)
                .accessibilityIdentifier("goal.quick.\(value)")
            }
        }
    }

    /// The unit under the value: "km", "min", "workouts" / "workout".
    private func unit(_ goal: WeeklyGoal) -> String {
        switch goal {
        case .distance: String(localized: "km")
        case .time: String(localized: "min")
        case .workouts(let count): count == 1 ? String(localized: "workout") : String(localized: "workouts")
        }
    }
}

#if DEBUG
#Preview("Goal sheet: off") { WeeklyGoalForm() }
#Preview("Goal sheet: distance") { WeeklyGoalForm(goal: .distance(km: 20)) }
#Preview("Goal sheet: time") { WeeklyGoalForm(goal: .time(minutes: 120), showOnHome: false) }
#Preview("Goal sheet: workouts") { WeeklyGoalForm(goal: .workouts(3)) }
#endif
