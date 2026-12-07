import Foundation
import NaturalLanguage

enum Language: String, CaseIterable, Codable, Identifiable, Hashable {
    case auto = "auto"
    case zhHans = "zh-CN"
    case zhHant = "zh-TW"
    case en = "en"
    case ja = "ja"
    case ko = "ko"
    case fr = "fr"
    case de = "de"
    case es = "es"
    case ru = "ru"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "自动检测"
        case .zhHans: return "中文（简体）"
        case .zhHant: return "中文（繁體）"
        case .en: return "English"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .fr: return "Français"
        case .de: return "Deutsch"
        case .es: return "Español"
        case .ru: return "Русский"
        }
    }

    var shortName: String {
        switch self {
        case .auto: return "自动"
        case .zhHans: return "简中"
        case .zhHant: return "繁中"
        case .en: return "英语"
        case .ja: return "日语"
        case .ko: return "韩语"
        case .fr: return "法语"
        case .de: return "德语"
        case .es: return "西语"
        case .ru: return "俄语"
        }
    }

    /// All selectable target languages (excluding `.auto`)
    static var targetCases: [Language] {
        allCases.filter { $0 != .auto }
    }

    var googleCode: String {
        switch self {
        case .auto: return "auto"
        case .zhHans: return "zh-CN"
        case .zhHant: return "zh-TW"
        default: return rawValue
        }
    }

    var bingCode: String {
        switch self {
        case .auto: return ""
        case .zhHans: return "zh-Hans"
        case .zhHant: return "zh-Hant"
        default: return rawValue
        }
    }

    var deeplCode: String {
        switch self {
        case .auto: return ""
        case .zhHans: return "ZH-HANS"
        case .zhHant: return "ZH-HANT"
        case .en: return "EN"
        case .ja: return "JA"
        case .ko: return "KO"
        case .fr: return "FR"
        case .de: return "DE"
        case .es: return "ES"
        case .ru: return "RU"
        }
    }

    var baiduCode: String {
        switch self {
        case .auto: return "auto"
        case .zhHans: return "zh"
        case .zhHant: return "cht"
        case .en: return "en"
        case .ja: return "jp"
        case .ko: return "kor"
        case .fr: return "fra"
        case .de: return "de"
        case .es: return "spa"
        case .ru: return "ru"
        }
    }

    var bcp47SpeechCode: String {
        switch self {
        case .auto, .en: return "en-US"
        case .zhHans: return "zh-CN"
        case .zhHant: return "zh-TW"
        case .ja: return "ja-JP"
        case .ko: return "ko-KR"
        case .fr: return "fr-FR"
        case .de: return "de-DE"
        case .es: return "es-ES"
        case .ru: return "ru-RU"
        }
    }

    var promptName: String {
        switch self {
        case .auto: return "auto-detected language"
        case .zhHans: return "Simplified Chinese (简体中文)"
        case .zhHant: return "Traditional Chinese (繁體中文)"
        case .en: return "English"
        case .ja: return "Japanese"
        case .ko: return "Korean"
        case .fr: return "French"
        case .de: return "German"
        case .es: return "Spanish"
        case .ru: return "Russian"
        }
    }

    /// Detect the dominant language of text locally using Apple NaturalLanguage.
    static func detect(from text: String) -> Language {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .en }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)
        if let dominant = recognizer.dominantLanguage {
            switch dominant {
            case .simplifiedChinese: return .zhHans
            case .traditionalChinese: return .zhHant
            case .english: return .en
            case .japanese: return .ja
            case .korean: return .ko
            case .french: return .fr
            case .german: return .de
            case .spanish: return .es
            case .russian: return .ru
            default: break
            }
        }

        // Heuristic fallback for short strings
        let hasCJK = trimmed.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
        }
        return hasCJK ? .zhHans : .en
    }

    /// Smart target language resolution: if source matches preferred target, switch to secondary target.
    static func resolveTarget(for source: Language, preferred: Language, secondary: Language) -> Language {
        if source == preferred {
            return secondary == preferred ? (preferred == .zhHans ? .en : .zhHans) : secondary
        }
        return preferred
    }
}
