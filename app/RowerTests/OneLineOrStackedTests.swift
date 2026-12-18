import Testing
@testable import Rower

/// The row-or-stacked rule that replaced the nested `ViewThatFits` of Home (S09e F2).
struct OneLineOrStackedTests {
    @Test func fitsWhenWidthsAndGapsFit() {
        #expect(OneLineOrStacked.fitsInOneLine(widths: [100, 100], spacing: 20, available: 220))
        #expect(!OneLineOrStacked.fitsInOneLine(widths: [100, 100], spacing: 20, available: 219))
    }

    @Test func singleItemNeedsNoGap() {
        #expect(OneLineOrStacked.fitsInOneLine(widths: [150], spacing: 20, available: 150))
        #expect(OneLineOrStacked.fitsInOneLine(widths: [], spacing: 20, available: 0))
    }
}
