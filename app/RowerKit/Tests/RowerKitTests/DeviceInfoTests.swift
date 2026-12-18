import Testing
@testable import RowerKit

struct DeviceInfoTests {
    @Test func motorisedMetric() throws {
        let info = try #require(DeviceInfo(bytes: [0x40, 0x04, 0x52, 0x18, 0x01, 0x01, 0x01, 0x00, 0xB1]))
        #expect(info.isMetric)
        #expect(info.kind == .motorised)
        #expect(info.levelRange == 1...24)
    }

    @Test func manualRower() throws {
        let info = try #require(DeviceInfo(bytes: [0x40, 0x04, 0x56, 0x18, 0x01, 0x01, 0x01, 0x00, 0xB5]))
        #expect(info.kind == .manual)
        #expect(info.typeCode == 0x56)
    }

    @Test func unknownTypeCodeIsMotorised() throws {
        let info = try #require(DeviceInfo(bytes: [0x40, 0x00, 0x99, 0x10, 0x02, 0, 0, 0, 0]))
        #expect(info.kind == .motorised)
        #expect(info.typeCode == 0x99)
        #expect(!info.isMetric)
        #expect(info.levelRange == 2...16)
    }

    @Test func invalidRangeFallsBack() throws {
        let zeroMin = try #require(DeviceInfo(bytes: [0x40, 0x04, 0x52, 0x18, 0x00, 0, 0, 0, 0]))
        #expect(zeroMin.levelRange == 1...24)
        let inverted = try #require(DeviceInfo(bytes: [0x40, 0x04, 0x52, 0x05, 0x08, 0, 0, 0, 0]))
        #expect(inverted.levelRange == 1...24)
    }

    @Test func fallbackValues() {
        #expect(DeviceInfo.fallback.isMetric)
        #expect(DeviceInfo.fallback.kind == .motorised)
        #expect(DeviceInfo.fallback.levelRange == 1...24)
    }
}
