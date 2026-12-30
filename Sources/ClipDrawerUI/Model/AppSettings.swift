import AppKit
import ClipDrawerCore
import SwiftUI

public enum Theme: String, CaseIterable, Identifiable {
    case dark, light, system
    public var id: String { rawValue }

    var title: String {
        switch self {
        case .dark: return L("深色", "Dark")
        case .light: return L("浅色", "Light")
        case .system: return L("跟随系统", "Same as System")
        }
    }

    var appearance: NSAppearance? {
        switch self {
        case .dark: return NSAppearance(named: .darkAqua)
        case .light: return NSAppearance(named: .aqua)
        case .system: return nil
        }
    }
}

public enum Column: String, CaseIterable, Identifiable {
    case history, favorites, notes
    public var id: String { rawValue }

    var title: String {
        switch self {
        case .history: return L("剪贴板历史", "Clipboard")
        case .favorites: return L("收藏", "Favorites")
        case .notes: return "Notes"
        }
    }

    var defaultWeight: Double { self == .history || self == .favorites ? 1.2 : 1 }
}

@MainActor
public final class AppSettings: ObservableObject {
    let defaults: UserDefaults

    @Published public var opensByScrolling: Bool { didSet { defaults.set(opensByScrolling, forKey: "opensByScrolling") } }
    /// Only does something on a Mac with a notch or Dynamic Island.
    @Published public var opensAtNotch: Bool { didSet { defaults.set(opensAtNotch, forKey: "opensAtNotch") } }
    @Published public var showsMenuBarIcon: Bool { didSet { defaults.set(showsMenuBarIcon, forKey: "showsMenuBarIcon") } }
    @Published public var historyLimit: Int { didSet { defaults.set(historyLimit, forKey: "historyLimit") } }
    @Published public var theme: Theme { didSet { defaults.set(theme.rawValue, forKey: "theme") } }
    /// nil follows macOS.
    @Published public var language: Language? {
        didSet {
            defaults.set(language?.rawValue, forKey: "language")
            // macOS reads this at launch for its own parts, such as file dialogs, and for Sparkle's windows.
            if let language { defaults.set([language.rawValue], forKey: Self.systemKey) } else { defaults.removeObject(forKey: Self.systemKey) }
            applyLanguage()
        }
    }
    @Published public var hiddenColumns: Set<String> { didSet { defaults.set(Array(hiddenColumns), forKey: "hiddenColumns") } }
    @Published public var columnWeights: [String: Double] { didSet { defaults.set(columnWeights, forKey: "columnWeights") } }
    @Published public var panelHeight: Double { didSet { defaults.set(panelHeight, forKey: "panelHeight") } }
    /// nil until the first-launch question is answered.
    @Published public var dataFolderPath: String? { didSet { defaults.set(dataFolderPath, forKey: "dataFolderPath") } }
    /// nil when the person has removed it.
    @Published public var captureShortcut: Shortcut? {
        didSet { defaults.set(captureShortcut.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: "captureShortcut") }
    }
    /// Takes a screenshot of the same area as last time. There is none at first.
    @Published public var repeatShortcut: Shortcut? {
        didSet { defaults.set(repeatShortcut.flatMap { try? JSONEncoder().encode($0) }, forKey: "repeatShortcut") }
    }
    /// Where pictures are saved without asking. nil asks every time.
    @Published public var saveFolder: String? { didSet { defaults.set(saveFolder, forKey: "saveFolder") } }
    /// Why the shortcuts do not work, if they do not.
    @Published var captureShortcutProblem: ShortcutProblem?
    @Published var repeatShortcutProblem: ShortcutProblem?
    /// The person knows where to find a canvas that was closed.
    var hidesCanvasNote: Bool {
        get { defaults.bool(forKey: "hidesCanvasNote") }
        set { defaults.set(newValue, forKey: "hidesCanvasNote") }
    }
    /// Whether a loupe follows the crosshair of a screenshot.
    var showsLoupe: Bool {
        get { defaults.bool(forKey: "showsLoupe") }
        set { defaults.set(newValue, forKey: "showsLoupe") }
    }
    /// The area of the last screenshot, and the display it was on.
    var lastArea: (display: Int, area: CGRect)? {
        get {
            guard let numbers = defaults.array(forKey: "lastArea") as? [Double], numbers.count == 5 else { return nil }
            return (Int(numbers[0]), CGRect(x: numbers[1], y: numbers[2], width: numbers[3], height: numbers[4]))
        }
        set {
            guard let new = newValue else { return defaults.removeObject(forKey: "lastArea") }
            let numbers: [CGFloat] = [CGFloat(new.display), new.area.minX, new.area.minY, new.area.width, new.area.height]
            defaults.set(numbers.map { Double($0) }, forKey: "lastArea")
        }
    }
    /// The shortcuts are off meanwhile, so that pressing the current one can be recorded too.
    @Published var isRecordingShortcut = false

    /// Holds the languages set for this app in System Settings, or else those of the whole Mac.
    private static let systemKey = "AppleLanguages"
    /// The language macOS uses for its own parts until the app is opened again.
    private let languageAtLaunch: Language

    public static let historyLimits = [50, 100, 200, 500]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        opensByScrolling = defaults.object(forKey: "opensByScrolling") as? Bool ?? true
        opensAtNotch = defaults.object(forKey: "opensAtNotch") as? Bool ?? true
        showsMenuBarIcon = defaults.object(forKey: "showsMenuBarIcon") as? Bool ?? true
        historyLimit = defaults.object(forKey: "historyLimit") as? Int ?? 50
        theme = Theme(rawValue: defaults.string(forKey: "theme") ?? "") ?? .dark
        language = defaults.string(forKey: "language").flatMap(Language.init)
        languageAtLaunch = Self.preferredLanguage(defaults)
        hiddenColumns = Set(defaults.stringArray(forKey: "hiddenColumns") ?? [])
        columnWeights = defaults.dictionary(forKey: "columnWeights") as? [String: Double] ?? [:]
        panelHeight = defaults.object(forKey: "panelHeight") as? Double ?? 540
        dataFolderPath = defaults.string(forKey: "dataFolderPath")
        captureShortcut = defaults.data(forKey: "captureShortcut").map { try? JSONDecoder().decode(Shortcut.self, from: $0) }
            ?? .capture
        saveFolder = defaults.string(forKey: "saveFolder")
        repeatShortcut = defaults.data(forKey: "repeatShortcut").flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
        // Before to-dos had a page of their own, they could be the only column shown.
        if visibleColumns.isEmpty { hiddenColumns = [] }
        applyLanguage()
    }

    private static func preferredLanguage(_ defaults: UserDefaults) -> Language {
        .preferred(from: defaults.stringArray(forKey: systemKey) ?? Locale.preferredLanguages)
    }

    private func applyLanguage() { Language.current = language ?? Self.preferredLanguage(defaults) }

    var needsReopeningForLanguage: Bool { Language.current != languageAtLaunch }

    public var visibleColumns: [Column] { Column.allCases.filter { !hiddenColumns.contains($0.rawValue) } }

    func weight(_ column: Column) -> Double { columnWeights[column.rawValue] ?? column.defaultWeight }

    /// The last visible column cannot be hidden, or the drawer would open empty.
    func setVisible(_ column: Column, _ visible: Bool) {
        if visible {
            hiddenColumns.remove(column.rawValue)
        } else if visibleColumns.count > 1 {
            hiddenColumns.insert(column.rawValue)
        }
    }
}
