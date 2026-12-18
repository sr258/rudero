import CoreGraphics
import Testing
@testable import Rower

/// The summary switches to two columns only where the values beside the right column still fit two
/// grid columns (UC-16 AC5, I-11). Runs on iOS, so the scroller allowance is 0.
struct SummaryLayoutTests {
    @Test func switchWidthIsDerivedFromTheGridAndTheRightColumn() {
        // 2 × 200 + 8 gap + 2 × 16 padding + 320 right column.
        #expect(SummaryLayout.switchWidth(large: true) == 760)
        // 2 × 140 + 8 + 32 + 230.
        #expect(SummaryLayout.switchWidth(large: false) == 550)
    }

    @Test func twoColumnsFromTheSwitchWidthOn() {
        #expect(SummaryLayout.twoColumns(width: 760))
        #expect(!SummaryLayout.twoColumns(width: 759))
        #expect(SummaryLayout.twoColumns(width: 550, large: false))
        #expect(!SummaryLayout.twoColumns(width: 549, large: false))
    }

    /// The I-11 case: a 700 pt Mac window used to show one narrow values column beside the buttons.
    @Test func macWindowWidths() {
        #expect(!SummaryView.usesTwoColumns(for: CGSize(width: 700, height: 640)))
        #expect(SummaryView.usesTwoColumns(for: CGSize(width: 900, height: 640)))
        #expect(SummaryView.usesTwoColumns(for: CGSize(width: 1_100, height: 640)))
        #expect(SummaryView.usesTwoColumns(for: CGSize(width: 1_400, height: 640)))
    }

    @Test func valuesColumnAtTheSwitchFitsTwoGridColumns() {
        for large in [true, false] {
            let values = SummaryLayout.switchWidth(large: large) - SummaryLayout.railWidth(large: large)
                - 2 * SummaryLayout.valuesPadding - SummaryLayout.scrollerAllowance
            let minimum = WorkoutValuesGrid.minimumColumnWidth(large: large)
            // LazyVGrid adaptive: floor((width + gap) / (minimum + gap)) columns.
            let columns = ((values + WorkoutValuesGrid.columnSpacing) / (minimum + WorkoutValuesGrid.columnSpacing)).rounded(.down)
            #expect(columns == 2)
        }
    }
}
