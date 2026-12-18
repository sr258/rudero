#if DEBUG
import SwiftUI

enum GalleryLanguage: String, CaseIterable, Identifiable {
    case en, de, fr, it, es, nl, pl
    var id: String { rawValue }
}

enum GalleryScheme: String, CaseIterable, Identifiable {
    case light, dark
    var id: String { rawValue }
    var colorScheme: ColorScheme { self == .light ? .light : .dark }
}

enum GalleryWidth: String, CaseIterable, Identifiable {
    case full = "Full", half = "1/2", w320 = "320 pt", macSmall = "Mac small (320x480)"
    var id: String { rawValue }
}

enum GalleryTextSize: String, CaseIterable, Identifiable {
    case xSmall, large, xxxLarge, accessibility3
    var id: String { rawValue }
    var size: DynamicTypeSize {
        switch self {
        case .xSmall: .xSmall
        case .large: .large
        case .xxxLarge: .xxxLarge
        case .accessibility3: .accessibility3
        }
    }
}

/// The switches; kept in GalleryView so they persist while navigating between states.
struct GallerySwitches {
    var language: GalleryLanguage = .en
    var scheme: GalleryScheme = .light
    var width: GalleryWidth = .full
    var textSize: GalleryTextSize = .large
}

struct GalleryView: View {
    @State private var switches = GallerySwitches()

    var body: some View {
        let states = GalleryCatalog.all
        let screens = states.reduce(into: [String]()) { if !$0.contains($1.screen) { $0.append($1.screen) } }
        List {
            ForEach(screens, id: \.self) { screen in
                Section {
                    ForEach(states.filter { $0.screen == screen }) { state in
                        NavigationLink(value: GalleryRoute(id: state.id)) {
                            Text(verbatim: state.name)
                        }
                    }
                } header: {
                    Text(verbatim: screen)
                }
            }
        }
        .navigationTitle(Text(verbatim: "State gallery"))
        // Value-based, so states that push their own values (history row → detail) stack on top
        // of the state instead of below it.
        .navigationDestination(for: GalleryRoute.self) { route in
            if let state = states.first(where: { $0.id == route.id }) {
                GalleryStateHost(state: state, switches: $switches)
            }
        }
    }
}

struct GalleryRoute: Hashable {
    let id: String
}

#Preview("Gallery") {
    NavigationStack { GalleryView() }
}
#endif
