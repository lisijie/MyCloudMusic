import Foundation

/// Supported App Store localizations. English is the source language and the
/// fallback when none of the user's preferred languages is supported.
public enum AppLanguage: String, CaseIterable, Sendable {
    case english = "en"
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"
    case japanese = "ja"
    case korean = "ko"
    case spanish = "es"

    public init?(preferredLocalization identifier: String) {
        let normalized = identifier
            .lowercased()
            .replacingOccurrences(of: "_", with: "-")

        if normalized == "en" || normalized.hasPrefix("en-") {
            self = .english
        } else if normalized == "ja" || normalized.hasPrefix("ja-") {
            self = .japanese
        } else if normalized == "ko" || normalized.hasPrefix("ko-") {
            self = .korean
        } else if normalized == "es" || normalized.hasPrefix("es-") {
            self = .spanish
        } else if normalized == "zh" || normalized.hasPrefix("zh-") {
            if normalized.contains("hant") {
                self = .traditionalChinese
            } else if normalized.contains("hans") {
                self = .simplifiedChinese
            } else if normalized.contains("-tw") || normalized.contains("-hk") || normalized.contains("-mo") {
                self = .traditionalChinese
            } else {
                self = .simplifiedChinese
            }
        } else {
            return nil
        }
    }

    public static func resolve(preferredLocalizations: [String]) -> AppLanguage {
        for identifier in preferredLocalizations {
            if let language = AppLanguage(preferredLocalization: identifier) {
                return language
            }
        }
        return .english
    }

    /// The locale used for date and number formatting. The user's region is
    /// retained so regional formatting conventions are not lost when the app
    /// language differs from the system language.
    public func locale(preserving regionLocale: Locale = .current) -> Locale {
        var components = Locale.Components(locale: regionLocale)
        var language = components.languageComponents
        switch self {
        case .english:
            language.languageCode = Locale.LanguageCode("en")
            language.script = nil
        case .simplifiedChinese:
            language.languageCode = Locale.LanguageCode("zh")
            language.script = Locale.Script("Hans")
        case .traditionalChinese:
            language.languageCode = Locale.LanguageCode("zh")
            language.script = Locale.Script("Hant")
        case .japanese:
            language.languageCode = Locale.LanguageCode("ja")
            language.script = nil
        case .korean:
            language.languageCode = Locale.LanguageCode("ko")
            language.script = nil
        case .spanish:
            language.languageCode = Locale.LanguageCode("es")
            language.script = nil
        }
        components.languageComponents = language
        return Locale(components: components)
    }
}

public enum AppLocalization {
    /// Resolves the language iOS selected for the localizations contained in
    /// `bundle`, falling back to English.
    public static func language(for bundle: Bundle) -> AppLanguage {
        AppLanguage.resolve(preferredLocalizations: bundle.preferredLocalizations)
    }

    public static func locale(for bundle: Bundle) -> Locale {
        language(for: bundle).locale()
    }
}
