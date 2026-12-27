import AppKit
import SwiftUI

public enum Theme: String, CaseIterable, Identifiable {
    case dark, light, system
    public var id: String { rawValue }

    var title: String {
        switch self {
        case .dark: return "深色"
        case .light: return "浅色"
        case .system: return "跟随系统"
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
    case history, favorites, todos, notes
    public var id: String { rawValue }

    var title: String {
        switch self {
        case .history: return "剪贴板历史"
        case .favorites: return "收藏"
        case .todos: return "待办"
        case .notes: return "Notes"
        }
    }

    var defaultWeight: Double { self == .history || self == .favorites ? 1.2 : 1 }
}

@MainActor
public final class AppSettings: ObservableObject {
    private let defaults: UserDefaults

    @Published public var opensByScrolling: Bool { didSet { defaults.set(opensByScrolling, forKey: "opensByScrolling") } }
    /// Only does something on a Mac with a notch or Dynamic Island.
    @Published public var opensAtNotch: Bool { didSet { defaults.set(opensAtNotch, forKey: "opensAtNotch") } }
    @Published public var showsMenuBarIcon: Bool { didSet { defaults.set(showsMenuBarIcon, forKey: "showsMenuBarIcon") } }
    @Published public var historyLimit: Int { didSet { defaults.set(historyLimit, forKey: "historyLimit") } }
    @Published public var theme: Theme { didSet { defaults.set(theme.rawValue, forKey: "theme") } }
    @Published public var hiddenColumns: Set<String> { didSet { defaults.set(Array(hiddenColumns), forKey: "hiddenColumns") } }
    @Published public var columnWeights: [String: Double] { didSet { defaults.set(columnWeights, forKey: "columnWeights") } }
    @Published public var panelHeight: Double { didSet { defaults.set(panelHeight, forKey: "panelHeight") } }
    /// nil until the first-launch question is answered.
    @Published public var dataFolderPath: String? { didSet { defaults.set(dataFolderPath, forKey: "dataFolderPath") } }
    /// nil when the person has removed it.
    @Published public var captureShortcut: Shortcut? {
        didSet { defaults.set(captureShortcut.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: "captureShortcut") }
    }
    /// Why the shortcut does not work, if it does not.
    @Published var captureShortcutProblem: String?
    /// The shortcut is off meanwhile, so that pressing the current one can be recorded too.
    @Published var isRecordingShortcut = false

    public static let historyLimits = [50, 100, 200, 500]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        opensByScrolling = defaults.object(forKey: "opensByScrolling") as? Bool ?? true
        opensAtNotch = defaults.object(forKey: "opensAtNotch") as? Bool ?? true
        showsMenuBarIcon = defaults.object(forKey: "showsMenuBarIcon") as? Bool ?? true
        historyLimit = defaults.object(forKey: "historyLimit") as? Int ?? 50
        theme = Theme(rawValue: defaults.string(forKey: "theme") ?? "") ?? .dark
        hiddenColumns = Set(defaults.stringArray(forKey: "hiddenColumns") ?? [])
        columnWeights = defaults.dictionary(forKey: "columnWeights") as? [String: Double] ?? [:]
        panelHeight = defaults.object(forKey: "panelHeight") as? Double ?? 480
        dataFolderPath = defaults.string(forKey: "dataFolderPath")
        captureShortcut = defaults.data(forKey: "captureShortcut").map { try? JSONDecoder().decode(Shortcut.self, from: $0) }
            ?? .capture
    }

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
