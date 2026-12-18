import Foundation
import Testing
@testable import RowerKit

/// Device types of the Cardiofit console family and the unsupported-machine rules (S11 T2, UC-01 AC4).
struct CardiofitMachineTests {
    static let codes: [(UInt8, CardiofitMachine, Bool)] = [
        (0x52, .rower, true),
        (0x56, .manualRower, true),
        (0x64, .treadmill, false),
        (0x78, .bike, false),
        (0x8C, .elliptical, false),
        (0xA0, .stepper, false),
        (0x96, .manualBike, false),
        (0x86, .manualElliptical, false),
        (0x99, .unknown(0x99), false),
        (0x00, .unknown(0x00), false),
    ]

    @Test func typeCodesMapToMachines() {
        for (code, machine, supported) in Self.codes {
            #expect(CardiofitMachine(typeCode: code) == machine)
            #expect(machine.typeCode == code)
            #expect(machine.isSupported == supported)
        }
    }

    @Test func bikeDeviceInfoParses() throws {
        let info = try #require(DeviceInfo(bytes: RowerLinkTests.deviceInfo(type: 0x78)))
        #expect(info.machine == .bike)
        #expect(info.typeCode == 0x78)
        #expect(!info.machine.isSupported)
    }

    @Test func linkFlagsUnsupportedMachine() {
        var link = RowerLink()
        link.receive(RowerLinkTests.deviceInfo(type: 0x78), at: .seconds(1))
        #expect(link.unsupportedMachine == .bike)
        link.forgetDevice(at: .seconds(2))
        #expect(link.unsupportedMachine == nil)
        #expect(link.deviceInfo == nil)
    }

    @Test func linkFlagsUnknownCodeWithStatusInSameChunk() {
        var link = RowerLink()
        link.receive(RowerLinkTests.deviceInfo(type: 0x99) + RowerLinkTests.rate(0x24), at: .seconds(1))
        #expect(link.unsupportedMachine == .unknown(0x99))
    }

    @Test func rowersAndMissingDeviceInfoAreSupported() {
        var link = RowerLink()
        link.receive(RowerLinkTests.rate(0x24), at: .seconds(1))
        #expect(link.unsupportedMachine == nil)
        link.receive(RowerLinkTests.deviceInfo(type: 0x52), at: .seconds(2))
        #expect(link.unsupportedMachine == nil)
        var manual = RowerLink()
        manual.receive(RowerLinkTests.deviceInfo(type: 0x56), at: .seconds(1))
        #expect(manual.unsupportedMachine == nil)
    }

    @Test func resetConnectionKeepsUnsupportedMachine() {
        var link = RowerLink()
        link.receive(RowerLinkTests.deviceInfo(type: 0x64), at: .seconds(1))
        link.resetConnection(at: .seconds(2))
        #expect(link.unsupportedMachine == .treadmill)
    }

    @Test func publishedShowsUnsupportedOnlyWhileSearching() {
        let rower = DiscoveredRower(id: UUID(), name: "Cardiofit", signal: .strong)
        let others: [ConnectionState] = [
            .bluetoothOff, .unauthorized, .unavailable, .choosing([rower]),
            .connecting(name: "Cardiofit"), .connected(name: "Cardiofit"), .reconnecting(name: "Cardiofit"),
            .unsupported(.treadmill),
        ]
        #expect(ConnectionState.published(base: .searching, lastUnsupported: .bike) == .unsupported(.bike))
        #expect(ConnectionState.published(base: .searching, lastUnsupported: nil) == .searching)
        for base in others {
            #expect(ConnectionState.published(base: base, lastUnsupported: .bike) == base)
            #expect(ConnectionState.published(base: base, lastUnsupported: nil) == base)
        }
    }
}
