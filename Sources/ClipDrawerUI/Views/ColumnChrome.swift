import SwiftUI

/// Title bar shared by the columns: a title, buttons, and a search field that opens on demand.
struct ColumnHeader<Buttons: View>: View {
    let title: String
    @Binding var query: String?
    @ViewBuilder var buttons: Buttons
    @FocusState private var searching: Bool

    var body: some View {
        HStack(spacing: 6) {
            if query != nil {
                TextField("搜索", text: Binding(get: { query ?? "" }, set: { query = $0 }))
                    .textFieldStyle(.roundedBorder)
                    .focused($searching)
                    .onAppear { searching = true }
                IconButton("xmark", help: "关闭搜索") { query = nil }
            } else {
                Text(title).font(.headline).foregroundStyle(.secondary)
                Spacer()
                buttons
                IconButton("magnifyingglass", help: "搜索") { query = "" }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
    }
}

struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    init(_ symbol: String, help: String, action: @escaping () -> Void) {
        self.symbol = symbol
        self.help = help
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 22, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(help)
        .accessibilityLabel(help)
    }
}

struct EmptyHint: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.callout).foregroundStyle(.tertiary).multilineTextAlignment(.center)
            .padding(20).frame(maxWidth: .infinity)
    }
}

/// Row background that reacts to the pointer, and tells its content whether it is hovered.
struct HoverRow<Content: View>: View {
    @ViewBuilder var content: (Bool) -> Content
    @State private var hovering = false

    var body: some View {
        content(hovering)
            .background(hovering ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

/// Loads a small version of an image file in the background.
struct Thumbnail: View {
    let url: URL
    var maxPixels = 600
    @State private var image: CGImage?
    private static let cache = NSCache<NSString, CGImage>()

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 2).resizable().scaledToFit()
            } else {
                Image(systemName: "photo").foregroundStyle(.tertiary)
            }
        }
        .task(id: url) {
            let key = url.path as NSString
            if let cached = Self.cache.object(forKey: key) { image = cached; return }
            let url = url, maxPixels = maxPixels
            let loaded = await Task.detached { Images.thumbnail(url, maxPixels: maxPixels) }.value
            if let loaded { Self.cache.setObject(loaded, forKey: key) }
            image = loaded
        }
    }
}

struct AppIcon: View {
    let bundleID: String?
    var body: some View {
        if let bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().scaledToFit()
        } else {
            Image(systemName: "app.dashed").resizable().scaledToFit().foregroundStyle(.tertiary)
        }
    }
}
