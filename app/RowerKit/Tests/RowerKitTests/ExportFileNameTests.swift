import Foundation
import Testing
@testable import RowerKit

struct ExportFileNameTests {
    private let start = ExportFixture.start   // 15:30 UTC = 16:30 Berlin

    @Test func localTimeZone() {
        let berlin = ExportFileName.make(appName: "Rudero", startDate: start, format: .csv,
                                         timeZone: ExportFixture.timeZone)
        #expect(berlin == "Rudero 2026-11-22 16-30.csv")
        let utc = ExportFileName.make(appName: "Rudero", startDate: start, format: .csv,
                                      timeZone: TimeZone(identifier: "UTC")!)
        #expect(utc == "Rudero 2026-11-22 15-30.csv")
    }

    @Test func invalidCharactersReplaced() {
        let name = ExportFileName.make(appName: "A/B:C*D?E\"F<G>H|I\\J\nK", startDate: start, format: .csv,
                                       timeZone: ExportFixture.timeZone)
        #expect(name == "A-B-C-D-E-F-G-H-I-J-K 2026-11-22 16-30.csv")
    }

    @Test func emptyNameFallsBack() {
        #expect(ExportFileName.make(appName: "", startDate: start, format: .csv,
                                    timeZone: ExportFixture.timeZone) == "Rudero 2026-11-22 16-30.csv")
    }
}
