import Foundation

/// 应用语言：默认 English（en）；可在首次引导或 设置 → 外观 中切换 中文。
enum AppLanguage: String, CaseIterable, Identifiable {
    case en
    case zh
    var id: String { rawValue }
    var title: String { self == .en ? "English" : "中文" }
    var htmlCode: String { self == .zh ? "zh" : "en" }
}

/// 轻量运行时双语：`L10n.t("中文", "English")`。默认 en。
/// 全部 App 内界面文案均通过 `L10n.t`（或 `tr`）在显示层取当前语言；Core 数据保持原样。
enum L10n {
    static let storageKey = "appLanguage"
    static let defaultLanguage = "en"

    static var current: String {
        let raw = (UserDefaults.standard.string(forKey: storageKey) ?? defaultLanguage).lowercased()
        return raw.hasPrefix("zh") ? "zh" : "en"
    }

    static var isEnglish: Bool { current == "en" }

    static func t(_ zh: String, _ en: String, language: String? = nil) -> String {
        normalized(language ?? current) == "en" ? en : zh
    }

    static func normalized(_ code: String) -> String {
        code.lowercased().hasPrefix("zh") ? "zh" : "en"
    }
}
