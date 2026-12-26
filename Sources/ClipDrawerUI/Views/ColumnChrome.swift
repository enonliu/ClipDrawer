import SwiftUI

struct EmptyHint: View {
    let text: String
    var body: some View {
        Text(text)
            .font(DS.Typeface.body).foregroundStyle(DS.Palette.secondaryText).multilineTextAlignment(.center)
            .padding(20).frame(maxWidth: .infinity)
    }
}

/// Loads a small version of an image file in the background.
struct Thumbnail: View {
    let url: URL
    var maxPixels = 600
    /// Crops to fill the frame instead of leaving gaps around the image.
    var fills = false
    @State private var image: CGImage?
    private static let cache = NSCache<NSString, CGImage>()

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: fills ? .fill : .fit)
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

/// Dates in the interface language, whatever language macOS runs in.
enum DateLabel {
    private static let locale = Locale(identifier: "zh_CN")

    private static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.unitsStyle = .full
        return formatter
    }()

    static func ago(_ date: Date, now: Date) -> String {
        now.timeIntervalSince(date) < 60 ? "刚刚" : relative.localizedString(for: date, relativeTo: now)
    }

    static func day(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "今天" }
        if Calendar.current.isDateInYesterday(date) { return "昨天" }
        return date.formatted(.dateTime.month().day().locale(locale))
    }
}
