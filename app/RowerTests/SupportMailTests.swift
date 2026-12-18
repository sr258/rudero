import Foundation
import Testing
import RowerKit
@testable import Rower

/// *Device not supported* on Home: mail link, texts and link visibility (S11 T2, UC-01 AC3/AC4).
struct SupportMailTests {
    @Test func noURLWithoutAddress() {
        #expect(SupportMail.url(address: nil, machine: .bike, appVersion: "0.1.0") == nil)
        #expect(SupportMail.url(address: "", machine: .bike, appVersion: "0.1.0") == nil)
        #expect(SupportMail.url(address: "  \n ", machine: .bike, appVersion: "0.1.0") == nil)
    }

    @Test func bikeMailHasSubjectTypeCodeAndVersion() throws {
        let url = try #require(SupportMail.url(address: " me@example.com ", machine: .bike, appVersion: "0.1.0"))
        #expect(url.absoluteString == "mailto:me@example.com?subject=Rudero:%20help%20test%20bike%20support"
                + "&body=Device%20type%20code:%200x78%0AApp%20version:%200.1.0")
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.first { $0.name == "subject" }?.value == "Rudero: help test bike support")
        #expect(items.first { $0.name == "body" }?.value == "Device type code: 0x78\nApp version: 0.1.0")
    }

    @Test func machineNamesInSubject() throws {
        func subject(_ machine: CardiofitMachine) throws -> String? {
            let url = try #require(SupportMail.url(address: "me@example.com", machine: machine, appVersion: "1"))
            return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "subject" }?.value
        }
        #expect(try subject(.treadmill) == "Rudero: help test treadmill support")
        #expect(try subject(.manualElliptical) == "Rudero: help test manual elliptical support")
        #expect(try subject(.unknown(0x99)) == "Rudero: device support")
    }

    @Test func unknownCodeMail() throws {
        let url = try #require(SupportMail.url(address: "me@example.com", machine: .unknown(0x05), appVersion: "0.2.0"))
        let body = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "body" }?.value
        #expect(body == "Device type code: 0x05\nApp version: 0.2.0")
    }

    @Test func homeTexts() {
        #expect(SupportMail.message(for: .bike)
                == "This console is a bike. Rudero supports Cardiofit rowing machines only.")
        #expect(SupportMail.message(for: .manualBike)
                == "This console is a manual bike. Rudero supports Cardiofit rowing machines only.")
        #expect(SupportMail.message(for: .unknown(0x99))
                == "This console is not a rowing machine. Rudero supports Cardiofit rowing machines only.")
        #expect(SupportMail.linkTitle(for: .bike) == "Help test bike support")
        #expect(SupportMail.linkTitle(for: .stepper) == "Help test stepper support")
        #expect(SupportMail.linkTitle(for: .elliptical) == "Help test elliptical support")
        #expect(SupportMail.linkTitle(for: .unknown(0x99)) == "Get in touch")
        // The compact status line keeps the short title for every machine.
        #expect(SupportMail.linkTitle(for: .manualElliptical, compact: true) == "Get in touch")
        #expect(SupportMail.linkTitle(for: .bike, compact: true) == "Get in touch")
    }

    @Test @MainActor func linkShownOnlyWhenUnsupportedWithAddress() {
        #expect(HomeModel.supportMailURL(connection: .unsupported(.bike), address: "me@example.com",
                                         appVersion: "0.1.0") != nil)
        #expect(HomeModel.supportMailURL(connection: .unsupported(.bike), address: nil, appVersion: "0.1.0") == nil)
        #expect(HomeModel.supportMailURL(connection: .unsupported(.bike), address: " ", appVersion: "0.1.0") == nil)
        #expect(HomeModel.supportMailURL(connection: .searching, address: "me@example.com", appVersion: "0.1.0") == nil)
        #expect(HomeModel.supportMailURL(connection: .unauthorized, address: "me@example.com",
                                         appVersion: "0.1.0") == nil)
    }

    @Test func startNeedsAConnectedRower() {
        #expect(!RootView.canRow(connection: .unsupported(.bike)))
    }
}
