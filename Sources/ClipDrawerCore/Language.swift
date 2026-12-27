import Foundation

/// The languages of the interface.
public enum Language: String, CaseIterable, Sendable {
    case chinese = "zh-Hans", english = "en"

    /// What `L` returns. Only changed on the main thread.
    public nonisolated(unsafe) static var current = Language.chinese

    /// The first of the person's languages that the app has, or English.
    public static func preferred(from languages: [String]) -> Language {
        for language in languages.map({ $0.lowercased() }) {
            if language.hasPrefix("zh") { return .chinese }
            if language.hasPrefix("en") { return .english }
        }
        return .english
    }

    /// In the language itself, so that it can be found in an interface one cannot read.
    public var name: String { self == .chinese ? "简体中文" : "English" }

    public var locale: Locale { Locale(identifier: self == .chinese ? "zh_CN" : "en_US") }
}

/// Every text of the interface is written with this, in both languages side by side.
/// Do not keep the result in a `static let`: the language can change while the app runs.
public func L(_ chinese: String, _ english: String) -> String {
    Language.current == .chinese ? chinese : english
}
