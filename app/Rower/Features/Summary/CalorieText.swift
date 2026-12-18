import Combine
import RowerKit
import SwiftUI

/// Unit and note texts of the calorie display (S09b Decisions 10-13), pure so they can be unit tested.
enum CalorieText {
    /// "kcal", or "kcal (est.)" when the shown value is the heart rate estimate.
    static func unitKey(_ isEstimate: Bool) -> LocalizedStringKey {
        isEstimate ? "kcal (est.)" : "kcal"
    }

    /// "300 kcal" / "300 kcal (est.)".
    static func amountText(_ kcal: Int, isEstimate: Bool, locale: Locale = .current) -> String {
        let number = LiveMetric.formatCount(kcal, locale: locale)
        return isEstimate
            ? String(localized: "\(number) kcal (est.)", locale: locale)
            : String(localized: "\(number) kcal", locale: locale)
    }

    /// The one line below the values of a summary or detail (Decision 11, the workout part up to "Target
    /// reached"); `nil` without one.
    static func footnote(_ summary: WorkoutSummary, source: CalorieSource, locale: Locale = .current) -> String? {
        guard source == .estimate else { return nil }
        if CalorieDisplay.workout(summary, source: source).isEstimate {
            let console = summary.calories
            return String(localized: "Calories estimated from your heart rate; the console counted \(console) kcal.",
                          locale: locale)
        }
        return String(localized: "No heart rate estimate for this workout; showing the console value.", locale: locale)
    }
}

extension CalorieSettings {
    /// What every display screen reads (Decision 8a).
    static var displaySource: CalorieSource {
        effectiveSource(defaults: .standard, year: CurrentYear.value)
    }
}

private struct CalorieSourceKey: EnvironmentKey {
    static let defaultValue = CalorieSource.console
}

extension EnvironmentValues {
    /// The calorie source every display screen follows (S09b Decision 8a); `.console` in previews and
    /// gallery states unless they set it. The live screen uses the session's own source instead.
    var calorieSource: CalorieSource {
        get { self[CalorieSourceKey.self] }
        set { self[CalorieSourceKey.self] = newValue }
    }
}

/// Injects `CalorieSettings.effectiveSource` at the app root and follows setting and profile changes.
struct CalorieSourceProvider: ViewModifier {
    @State private var source = CalorieSettings.displaySource

    func body(content: Content) -> some View {
        content
            .environment(\.calorieSource, source)
            // Writes from other threads (the Bluetooth queue remembers the rower) post the notification
            // there; the state is only touched on the main thread.
            .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
                .receive(on: DispatchQueue.main)) { _ in
                let current = CalorieSettings.displaySource
                if current != source { source = current }
            }
    }
}

/// The footnote below the values of a summary or detail (Decision 11).
struct CalorieNote: View {
    let summary: WorkoutSummary
    @Environment(\.calorieSource) private var calorieSource

    var body: some View {
        if let text = CalorieText.footnote(summary, source: calorieSource) {
            Text(verbatim: text)
                .font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("summary.calorieNote")
        }
    }
}
