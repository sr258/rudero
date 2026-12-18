#if DEBUG
import SwiftUI

struct GalleryStateHost: View {
    let state: GalleryState
    @Binding var switches: GallerySwitches

    var body: some View {
        GeometryReader { geo in
            let size = frameSize(in: geo.size)
            // The environment modifiers come after .background so the
            // dynamic system background resolves with the selected scheme.
            state.make()
                .frame(width: size.width, height: size.height)
                .background(systemBackground)
                .environment(\.locale, Locale(identifier: switches.language.rawValue))
                .environment(\.colorScheme, switches.scheme.colorScheme)
                .dynamicTypeSize(switches.textSize.size)
                .clipped()
                .border(Color.gray, width: 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(Text(verbatim: state.name))
        .toolbar {
            ToolbarItemGroup {
                menu("Language", $switches.language) { Text(verbatim: $0.rawValue) }
                menu("Scheme", $switches.scheme) { Text(verbatim: $0.rawValue) }
                menu("Width", $switches.width) { Text(verbatim: $0.rawValue) }
                menu("Text size", $switches.textSize) { Text(verbatim: $0.rawValue) }
                    .disabled(state.isLiveScreen)
            }
        }
    }

    private func menu<T: Hashable & Identifiable & CaseIterable>(
        _ title: String, _ selection: Binding<T>, label: @escaping (T) -> Text
    ) -> some View where T.AllCases: RandomAccessCollection {
        Menu {
            Picker(selection: selection) {
                ForEach(T.allCases) { value in label(value).tag(value) }
            } label: { Text(verbatim: title) }
        } label: {
            Text(verbatim: title)
        }
    }

    private var systemBackground: Color {
        #if os(macOS)
        Color(nsColor: .windowBackgroundColor)
        #else
        Color(uiColor: .systemBackground)
        #endif
    }

    private func frameSize(in available: CGSize) -> CGSize {
        switch switches.width {
        case .full: available
        case .half: CGSize(width: available.width / 2, height: available.height)
        case .w320: CGSize(width: min(320, available.width), height: available.height)
        case .macSmall: CGSize(width: min(320, available.width), height: min(480, available.height))
        }
    }
}

#endif
