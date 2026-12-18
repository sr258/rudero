#if DEBUG
import Foundation
import SwiftUI
import Testing
@testable import Rower
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Renders every gallery state to a PNG and writes an `index.html` contact sheet, so agents and
/// the owner see screens without launching the simulator per state (and macOS screens at all).
///
/// Opt-in: runs only when `SNAPSHOT_DIR` is set; xcodebuild passes it to the test host as
/// `TEST_RUNNER_SNAPSHOT_DIR`. `SNAPSHOT_FILTER` (comma-separated id prefixes, e.g. `home.,live.`)
/// limits the states; `SNAPSHOT_SCHEME=dark` renders dark mode. Command lines: `docs/development.md`.
///
/// Not exact: no device safe areas, status bar or tab bar, no sheets or keyboard. Those stay a
/// simulator screenshot (`-galleryState`, `simctl io booted screenshot`).
@MainActor
struct GallerySnapshotTests {
    private nonisolated static let environment = ProcessInfo.processInfo.environment
    private nonisolated static let outputDirectory = environment["SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) }

    @Test(.enabled(if: outputDirectory != nil, "set TEST_RUNNER_SNAPSHOT_DIR to render the gallery"))
    func renderGallery() throws {
        let directory = try #require(Self.outputDirectory)
        let prefixes = SnapshotSelection.prefixes(Self.environment["SNAPSHOT_FILTER"])
        let scheme: ColorScheme = Self.environment["SNAPSHOT_SCHEME"] == "dark" ? .dark : .light
        let states = GalleryCatalog.all.filter { SnapshotSelection.includes($0.id, prefixes: prefixes) }
        #expect(!states.isEmpty, "no gallery state matches SNAPSHOT_FILTER")

        let fileManager = FileManager.default
        if prefixes.isEmpty { try? fileManager.removeItem(at: directory) }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        var rendered: [SnapshotEntry] = []
        for state in states {
            for size in SnapshotSize.all where size.points.width >= state.minSnapshotWidth {
                let file = "\(state.id)@\(size.name).png"
                // Without the pool, windows and bitmaps pile up and the test host is killed.
                let png = try #require(autoreleasepool { Self.render(state, size: size, scheme: scheme) },
                                       "\(state.id) \(size.name)")
                try png.write(to: directory.appendingPathComponent(file))
                rendered.append(SnapshotEntry(state: state.id, screen: state.screen, name: state.name,
                                              size: size.name, file: file))
            }
        }
        try SnapshotSelection.contactSheet(rendered).write(to: directory.appendingPathComponent("index.html"),
                                                           atomically: true, encoding: .utf8)
    }

    private static func content(_ state: GalleryState, scheme: ColorScheme) -> some View {
        Group {
            if state.needsNavigation {
                NavigationStack { state.make().frame(maxWidth: .infinity, maxHeight: .infinity) }
            } else {
                state.make().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(.background)
        .environment(\.colorScheme, scheme)
    }

    #if os(iOS)
    private static func render(_ state: GalleryState, size: SnapshotSize, scheme: ColorScheme) -> Data? {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return nil }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size.points)
        window.overrideUserInterfaceStyle = scheme == .dark ? .dark : .light
        let controller = UIHostingController(rootView: content(state, scheme: scheme))
        controller.safeAreaRegions = []
        window.rootViewController = controller
        window.isHidden = false
        settle { window.layoutIfNeeded() }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        window.isHidden = true
        window.rootViewController = nil
        return image.pngData()
    }
    #else
    private static func render(_ state: GalleryState, size: SnapshotSize, scheme: ColorScheme) -> Data? {
        let view = NSHostingView(rootView: content(state, scheme: scheme))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size.points), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.contentView = view
        view.frame = CGRect(origin: .zero, size: size.points)
        settle { view.layoutSubtreeIfNeeded() }
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap.representation(using: .png, properties: [:])
    }
    #endif

    /// Lets SwiftUI run `onAppear`/`task` updates and a second layout pass before capturing.
    private static func settle(_ layout: () -> Void) {
        layout()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        layout()
    }
}

struct SnapshotSize {
    let name: String
    let points: CGSize

    #if os(iOS)
    static let all = [
        SnapshotSize(name: "phone", points: CGSize(width: 402, height: 874)),
        SnapshotSize(name: "phoneLandscape", points: CGSize(width: 874, height: 402)),
        SnapshotSize(name: "w320", points: CGSize(width: 320, height: 568)),
        SnapshotSize(name: "pad", points: CGSize(width: 1180, height: 820)),
    ]
    #else
    static let all = [
        SnapshotSize(name: "mac", points: CGSize(width: 480, height: 640)),
        SnapshotSize(name: "macWide", points: CGSize(width: 1000, height: 700)),
        SnapshotSize(name: "macSmall", points: CGSize(width: 320, height: 480)),
    ]
    #endif
}

struct SnapshotEntry: Equatable {
    let state: String
    let screen: String
    let name: String
    let size: String
    let file: String
}

/// Pure helpers of the snapshot run (filter parse, contact sheet), unit tested below.
enum SnapshotSelection {
    static func prefixes(_ filter: String?) -> [String] {
        (filter ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func includes(_ id: String, prefixes: [String]) -> Bool {
        prefixes.isEmpty || prefixes.contains { id.hasPrefix($0) }
    }

    /// One section per screen, one row per state, one image per size.
    static func contactSheet(_ entries: [SnapshotEntry]) -> String {
        var html = """
        <!doctype html><meta charset="utf-8"><title>Gallery snapshots</title>
        <style>body{font:14px -apple-system,sans-serif;margin:16px;background:#f4f4f4}
        h2{margin-top:32px}.row{display:flex;gap:12px;align-items:flex-start;overflow-x:auto;margin:8px 0 24px}
        figure{margin:0}figcaption{color:#666;font-size:12px}img{border:1px solid #bbb;max-height:420px;background:#fff}
        </style>
        """
        var screen = ""
        var state = ""
        for entry in entries {
            if entry.screen != screen {
                if !state.isEmpty { html += "</div>" }
                html += "<h2>\(escape(entry.screen))</h2>"
                screen = entry.screen
                state = ""
            }
            if entry.state != state {
                if !state.isEmpty { html += "</div>" }
                html += "<h3>\(escape(entry.name)) <code>\(escape(entry.state))</code></h3><div class=\"row\">"
                state = entry.state
            }
            html += "<figure><img loading=\"lazy\" src=\"\(escape(entry.file))\">"
                + "<figcaption>\(escape(entry.size))</figcaption></figure>"
        }
        if !state.isEmpty { html += "</div>" }
        return html + "\n"
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}

struct SnapshotSelectionTests {
    @Test func emptyFilterSelectsEverything() {
        #expect(SnapshotSelection.prefixes(nil).isEmpty)
        #expect(SnapshotSelection.prefixes(" , ").isEmpty)
        #expect(SnapshotSelection.includes("home.loading", prefixes: []))
    }

    @Test func filterMatchesIdPrefixes() {
        let prefixes = SnapshotSelection.prefixes("home., live.ghost")
        #expect(prefixes == ["home.", "live.ghost"])
        #expect(SnapshotSelection.includes("live.ghostAhead", prefixes: prefixes))
        #expect(!SnapshotSelection.includes("live.compact320x480", prefixes: prefixes))
    }

    @Test func contactSheetGroupsByScreenAndState() {
        let entries = [
            SnapshotEntry(state: "home.a", screen: "Home", name: "A <x>", size: "phone", file: "home.a@phone.png"),
            SnapshotEntry(state: "home.a", screen: "Home", name: "A <x>", size: "pad", file: "home.a@pad.png"),
            SnapshotEntry(state: "live.b", screen: "Live", name: "B", size: "phone", file: "live.b@phone.png"),
        ]
        let html = SnapshotSelection.contactSheet(entries)
        #expect(html.components(separatedBy: "<h2>").count == 3)
        #expect(html.components(separatedBy: "<h3>").count == 3)
        #expect(html.components(separatedBy: "<img").count == 4)
        #expect(html.contains("A &lt;x&gt;"))
        #expect(html.components(separatedBy: "<div class=\"row\">").count
                == html.components(separatedBy: "</div>").count)
    }
}
#endif
