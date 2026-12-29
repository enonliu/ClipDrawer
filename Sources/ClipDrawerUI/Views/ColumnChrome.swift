import ClipDrawerCore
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
    /// The largest size it is shown at, in points. The picture is cropped to fill it, unless it `showsAll`.
    let size: CGSize
    var showsAll = false
    var radius: CGFloat = 0
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: showsAll ? .fit : .fill)
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            } else {
                Image(systemName: "photo").foregroundStyle(.tertiary)
            }
        }
        .task(id: url) {
            image = await Thumbnails.shared.load(url, filling: CGSize(width: size.width * 2, height: size.height * 2), showsAll: showsAll)
        }
        // A lazy list keeps the rows it has scrolled past.
        .onDisappear { image = nil }
    }
}

/// The icon of the app that something was copied from.
struct AppIcon: View {
    let bundleID: String?

    var body: some View {
        Group {
            if let bundleID, let icon = AppIcons.icon(bundleID) {
                Image(decorative: icon, scale: 2).resizable().scaledToFit()
            } else {
                Image(systemName: "app.dashed").resizable().scaledToFit().foregroundStyle(.tertiary)
            }
        }
        .frame(width: DS.Size.appIcon, height: DS.Size.appIcon)
        .accessibilityHidden(true)
    }
}

/// Dates in the interface language, whatever language macOS runs in.
enum DateLabel {
    private static let relative = Dictionary(uniqueKeysWithValues: Language.allCases.map { language in
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = language.locale
        formatter.unitsStyle = .full
        return (language, formatter)
    })

    static func ago(_ date: Date, now: Date) -> String {
        if now.timeIntervalSince(date) < 60 { return L("刚刚", "just now") }
        return relative[.current]!.localizedString(for: date, relativeTo: now)
    }

    /// In the language of the interface, but with 12 or 24 hours as set for the whole Mac.
    static func time(_ date: Date, hours: Locale.HourCycle = Locale.autoupdatingCurrent.hourCycle) -> String {
        var parts = Locale.Components(locale: Language.current.locale)
        parts.hourCycle = hours
        return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(components: parts)))
    }

    static func edited(_ date: Date, now: Date) -> String {
        if now.timeIntervalSince(date) < 60 { return L("刚刚编辑", "Edited just now") }
        let time = time(date)
        let year = Calendar.current.component(.year, from: date)
        if Calendar.current.isDate(date, equalTo: now, toGranularity: .year) {
            let isRecent = Calendar.current.isDateInToday(date) || Calendar.current.isDateInYesterday(date)
            return L("编辑于 \(day(date)) \(time)", "Edited \(isRecent ? day(date).lowercased() : day(date)), \(time)")
        }
        return L("编辑于 \(year)年\(day(date)) \(time)", "Edited \(day(date)), \(year), \(time)")
    }

    static func day(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return L("今天", "Today") }
        if Calendar.current.isDateInYesterday(date) { return L("昨天", "Yesterday") }
        return monthAndDay(date)
    }

    static func monthAndDay(_ date: Date) -> String {
        date.formatted(.dateTime.month().day().locale(Language.current.locale))
    }
}
