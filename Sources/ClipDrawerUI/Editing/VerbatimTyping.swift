import AppKit

/// Commands are kept in notes, so text must stay exactly as typed. macOS would otherwise turn
/// "--" into a dash, straight quotes into curly ones, and correct words it does not know.
@MainActor
enum VerbatimTyping {
    /// Overrides the system-wide keyboard settings for this app, including text fields.
    static func registerForApp(_ defaults: UserDefaults = .standard) {
        for key in ["NSAutomaticDashSubstitutionEnabled", "NSAutomaticQuoteSubstitutionEnabled",
                    "NSAutomaticTextReplacementEnabled", "NSAutomaticSpellingCorrectionEnabled",
                    "NSAutomaticPeriodSubstitutionEnabled", "NSAutomaticCapitalizationEnabled",
                    "NSAutomaticTextCompletionEnabled", "NSAutomaticInlinePredictionEnabled"] {
            defaults.set(false, forKey: key)
        }
    }
}

extension NSTextView {
    func keepTypingVerbatim() {
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticTextCompletionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        smartInsertDeleteEnabled = false
        inlinePredictionType = .no
    }
}
