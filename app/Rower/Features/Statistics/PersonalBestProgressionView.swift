import RowerKit
import SwiftUI

/// Every workout that set a new best of one target and level, newest first (UC-19 AC3); each entry
/// opens that workout's detail.
struct PersonalBestProgressionView: View {
    let best: PersonalBest

    var body: some View {
        List(best.progression, id: \.id) { summary in
            NavigationLink(value: summary.id) {
                LabeledContent {
                    Text(verbatim: StatisticsRules.resultText(summary, key: best.key))
                        .monospacedDigit()
                } label: {
                    Text(summary.startDate, format: .dateTime.day().month().year())
                }
            }
            .accessibilityIdentifier("statistics.progressionRow")
        }
        .navigationTitle(Text(verbatim: StatisticsRules.title(best.key)))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

#if DEBUG
#Preview("Progression") {
    NavigationStack { PersonalBestProgressionView(best: Fixtures.progressionBest()) }
}
#endif
