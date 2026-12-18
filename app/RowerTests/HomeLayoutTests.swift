import CoreGraphics
import SwiftUI
import Testing
@testable import Rower

/// Home arrangement per width (S09 C4, NFR-21): wide puts the goal card right of the buttons and
/// the three tiles in a row; narrow stacks; accessibility sizes give one tile per row.
struct HomeLayoutTests {
    @Test func narrowWidthsStackTargetThenPair() {
        for width: Double in [288, 370, 500, 639] {
            var expected = HomeLayout(isWide: false, tiles: .targetThenPair)
            expected.stacksStatusButtons = width < HomeLayout.statusButtonsMinWidth
            #expect(HomeLayout.make(width: width, accessibilityText: false) == expected)
        }
    }

    /// iPhone landscape (750 pt safe width − 32 padding = 718), iPad portrait and landscape.
    @Test func wideWidthsPutTilesInOneRow() {
        for width: Double in [704, 718, 788, 1148] {
            #expect(HomeLayout.make(width: width, accessibilityText: false)
                == HomeLayout(isWide: true, tiles: .row))
        }
    }

    /// Wide, but the column next to the card is too narrow for three titles: target, then the pair.
    @Test func wideButNarrowColumnKeepsTargetThenPair() {
        for width: Double in [640, 703] {
            #expect(HomeLayout.make(width: width, accessibilityText: false)
                == HomeLayout(isWide: true, tiles: .targetThenPair))
        }
    }

    /// I-27: the status buttons stack on a 320 pt screen (content 288 pt) and at accessibility sizes only.
    @Test func statusButtonsStackRule() {
        #expect(HomeLayout.make(width: 288, accessibilityText: false).stacksStatusButtons)
        #expect(!HomeLayout.make(width: 343, accessibilityText: false).stacksStatusButtons)
        #expect(HomeLayout.make(width: 800, accessibilityText: true).stacksStatusButtons)
    }

    /// The three tiles share one height per variant, whatever the demo or connection state (I-14).
    @Test func tileHeightPerVariant() {
        let regular = HomeLayout.make(width: 361, accessibilityText: false)
        #expect(regular.tileHeight == 88)
        #expect(HomeLayout.make(width: 1148, accessibilityText: false).tileHeight == 88)
        #expect(HomeLayout.make(width: 800, accessibilityText: true).tileHeight == 88)
        #expect(HomeLayout.make(width: 718, height: 300, accessibilityText: false).tileHeight == 63)
        #expect(regular.shortened.tileHeight == 63)
        #expect(regular.enlarged(width: 1148).tileHeight == 170)
        #expect(regular.enlarged(width: 788).tileHeight == 170)
    }

    /// iPhone landscape leaves about 300 pt between navigation and tab bar: short; portrait is not.
    @Test func shortHeightsUseTheCompactButtons() {
        #expect(HomeLayout.make(width: 718, height: 300, accessibilityText: false).isShort)
        #expect(HomeLayout.make(width: 718, height: 499, accessibilityText: false).isShort)
        #expect(!HomeLayout.make(width: 718, height: 500, accessibilityText: false).isShort)
        #expect(!HomeLayout.make(width: 361, height: 700, accessibilityText: false).isShort)
        #expect(!HomeLayout.make(width: 1148, height: 900, accessibilityText: false).isShort)
    }

    /// iPad (portrait and landscape) and large Mac windows try the large buttons and card first;
    /// iPhones, short screens and accessibility text sizes never do (S09 review, NFR-21).
    @Test func largeOnlyOnBigScreens() {
        #expect(HomeLayout.allowsLarge(width: 1148, height: 770, accessibilityText: false))
        #expect(HomeLayout.allowsLarge(width: 788, height: 1100, accessibilityText: false))
        #expect(!HomeLayout.allowsLarge(width: 370, height: 800, accessibilityText: false))
        #expect(!HomeLayout.allowsLarge(width: 840, height: 360, accessibilityText: false))
        #expect(!HomeLayout.allowsLarge(width: 1148, height: 770, accessibilityText: true))
        // Landscape: card beside the buttons; portrait: below them, tiles still in one row.
        let landscape = HomeLayout.make(width: 1148, accessibilityText: false).enlarged(width: 1148)
        #expect(landscape.isLarge && landscape.tiles == .row && landscape.isWide)
        let portrait = HomeLayout.make(width: 788, accessibilityText: false).enlarged(width: 788)
        #expect(portrait.isLarge && portrait.tiles == .row && !portrait.isWide)
    }

    @Test func accessibilityTextStacksTiles() {
        #expect(HomeLayout.make(width: 370, accessibilityText: true) == HomeLayout(isWide: false, tiles: .column, stacksStatusButtons: true))
        #expect(HomeLayout.make(width: 1148, accessibilityText: true)
            == HomeLayout(isWide: true, tiles: .column, stacksStatusButtons: true))
    }

    /// iPhone SE portrait without a rower and with the goal card: the short buttons on a tall screen
    /// (S09 C11b); tiles and width class stay.
    @Test func shortenedKeepsTilesAndMarksTallScreen() {
        let layout = HomeLayout.make(width: 343, height: 510, accessibilityText: false)
        #expect(!layout.isShort)
        let shortened = layout.shortened
        #expect(shortened.isShort && shortened.isShortened)
        #expect(shortened.tiles == layout.tiles && shortened.isWide == layout.isWide)
        #expect(!HomeLayout.make(width: 750, height: 300, accessibilityText: false).isShortened)
    }
}

/// The goal card's tap area leaves a vertically centred trailing notch to the 44 pt "…" menu (inset 8) with
/// ≥ 20 pt clearance (UC-20 AC5, NFR-22).
struct CornerCutShapeTests {
    let card = CGRect(x: 0, y: 0, width: 300, height: 120)

    @Test func cornerIsOutsideTheTapArea() {
        let path = CornerCutShape(corner: 72).path(in: card)
        // Menu frame: x 248…292, y 38…82 (centred in 120); 20 pt clearance: x 228, y 18…102.
        for point in [CGPoint(x: 229, y: 19), CGPoint(x: 299, y: 101), CGPoint(x: 270, y: 60)] {
            #expect(!path.contains(point))
        }
        for point in [CGPoint(x: 227, y: 60), CGPoint(x: 299, y: 17), CGPoint(x: 299, y: 103), CGPoint(x: 1, y: 119), CGPoint(x: 150, y: 60)] {
            #expect(path.contains(point))
        }
    }

    @Test func topNotchFollowsTheTopMenu() {
        let tall = CGRect(x: 0, y: 0, width: 300, height: 400)
        let path = CornerCutShape(corner: 72, atTop: true).path(in: tall)
        // Menu frame: x 248…292, y 8…52; 20 pt clearance: x 228, y 72.
        for point in [CGPoint(x: 270, y: 30), CGPoint(x: 299, y: 1), CGPoint(x: 229, y: 71)] {
            #expect(!path.contains(point))
        }
        for point in [CGPoint(x: 227, y: 30), CGPoint(x: 270, y: 73), CGPoint(x: 270, y: 200), CGPoint(x: 150, y: 30)] {
            #expect(path.contains(point))
        }
    }

    @Test func rightToLeftCutsTheLeftCorner() {
        let path = CornerCutShape(corner: 72, rightToLeft: true).path(in: card)
        #expect(!path.contains(CGPoint(x: 30, y: 60)))
        #expect(path.contains(CGPoint(x: 270, y: 60)))
    }
}

/// The custom tile symbols load from the asset catalog and draw at every Dynamic Type size.
@MainActor struct TileSymbolTests {
    @Test(arguments: ["intervals", "programs"])
    func symbolDrawsAtAllTextSizes(name: String) throws {
        for size in [DynamicTypeSize.xSmall, .large, .accessibility3, .accessibility5] {
            let renderer = ImageRenderer(content: Image(name).font(.title).foregroundStyle(.black)
                .environment(\.dynamicTypeSize, size))
            let image = try #require(renderer.cgImage, "\(name) at \(size)")
            #expect(image.width > 10 && image.height > 10, "\(name) at \(size)")
            #expect(Self.hasInk(image), "\(name) at \(size) draws nothing")
        }
    }

    private static func hasInk(_ image: CGImage) -> Bool {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn && stride(from: 3, to: pixels.count, by: 4).contains { pixels[$0] > 128 }
    }
}

/// UC-04 AC6: "Show demo mode on Home".
@MainActor struct HomeDemoSwitchTests {
    @Test(arguments: [
        (false, false, false), (false, true, true), (true, false, true), (true, true, true),
    ])
    func demoButtonRule(isDemo: Bool, show: Bool, expected: Bool) {
        #expect(HomeModel.showsDemoButton(isDemo: isDemo, showDemoOnHome: show) == expected)
    }

    @Test func demoHintFollowsTheSwitch() {
        #expect(HomeModel.showsDemoHint(showDemoOnHome: true))
        #expect(!HomeModel.showsDemoHint(showDemoOnHome: false))
    }

    @Test func switchDefaultsToOn() {
        #expect(HomeModel(connection: .searching).showDemoOnHome)
    }
}

/// Where the "…" menu of the weekly-goal card sits (S09a owner test, UC-20 AC5).
struct WeeklyGoalMenuAlignmentTests {
    @Test func topRightOnLargeOrFillingCards() {
        #expect(WeeklyGoalHomeView.menuAlignment(isLarge: true, fillsHeight: true) == .topTrailing)
        #expect(WeeklyGoalHomeView.menuAlignment(isLarge: true, fillsHeight: false) == .topTrailing)
        #expect(WeeklyGoalHomeView.menuAlignment(isLarge: false, fillsHeight: true) == .topTrailing)
    }

    @Test func centredOnTheOneRowCard() {
        #expect(WeeklyGoalHomeView.menuAlignment(isLarge: false, fillsHeight: false) == .trailing)
    }
}

/// Home block centred on the screen without the demo button (S09a F3).
struct HomeCentringTests {
    @Test func onlyTheVariantWithoutDemoButtonExtendsUnderTheBar() {
        #expect(HomeLayout.extendsUnderNavigationBar(hasDemoButton: false, isChoosing: false))
        #expect(!HomeLayout.extendsUnderNavigationBar(hasDemoButton: true, isChoosing: false))
        #expect(!HomeLayout.extendsUnderNavigationBar(hasDemoButton: false, isChoosing: true))
    }
}
