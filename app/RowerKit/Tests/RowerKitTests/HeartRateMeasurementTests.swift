import Testing
@testable import RowerKit

struct HeartRateMeasurementTests {
    @Test func uint8() { #expect(HeartRateMeasurement.parse([0x00, 72]) == 72) }
    @Test func uint16() { #expect(HeartRateMeasurement.parse([0x01, 0x2C, 0x01]) == 300) }
    @Test func contactNotDetected() { #expect(HeartRateMeasurement.parse([0x04, 72]) == nil) }
    @Test func contactDetected() { #expect(HeartRateMeasurement.parse([0x06, 72]) == 72) }
    @Test func contactNotSupported() { #expect(HeartRateMeasurement.parse([0x00, 72, 0, 0]) == 72) }
    @Test func zero() { #expect(HeartRateMeasurement.parse([0x00, 0]) == nil) }
    @Test func shortData() {
        #expect(HeartRateMeasurement.parse([]) == nil)
        #expect(HeartRateMeasurement.parse([0x00]) == nil)
        #expect(HeartRateMeasurement.parse([0x01, 0x48]) == nil)
    }
}
