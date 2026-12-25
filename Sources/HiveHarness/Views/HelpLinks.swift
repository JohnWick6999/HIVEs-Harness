import AppKit
import SwiftUI

/// HTML 帮助文档定位：
/// 1) 优先打开 App 内置的 `Contents/Resources/Help/<lang>/index.html#anchor`（离线）；
/// 2) 若未内置（比如未打包直接运行），回退到 GitHub Pages 对应语言页面。
enum HelpDocumentation {
    static let pagesBase = "https://johnwick6999.github.io/HIVEs-Harness/help"

    static func languageCode(_ override: String? = nil) -> String {
        let raw = (override ?? L10n.current).lowercased()
        return raw.hasPrefix("zh") ? "zh" : "en"
    }

    static func url(anchor: String, language: String? = nil) -> URL? {
        let lang = languageCode(language)
        let clean = anchor.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        if let base = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Help/\(lang)") {
            // Safari drops file:// URL fragments on NSWorkspace.open. For bundled help the
            // build generates same-directory `anchor-<id>.html` redirect pages that navigate
            // the browser to `index.html#<id>`; Safari then scrolls to the section.
            if !clean.isEmpty, clean.range(of: "^[a-z0-9-]+$", options: .regularExpression) != nil {
                let redirect = base.deletingLastPathComponent().appendingPathComponent("anchor-\(clean).html")
                if FileManager.default.fileExists(atPath: redirect.path) { return redirect }
            }
            return base
        }
        let suffix = clean.isEmpty ? "" : "#\(clean)"
        return URL(string: "\(pagesBase)/\(lang)/index.html\(suffix)")
    }

    @discardableResult
    static func open(anchor: String, language: String? = nil) -> Bool {
        guard let url = url(anchor: anchor, language: language) else { return false }
        return NSWorkspace.shared.open(url)
    }
}

/// 选项旁的 `?` 帮助按钮：点击打开 HTML 帮助文档对应 anchor（当前语言）。
struct HelpHintButton: View {
    let anchor: String
    var hint: String? = nil
    @AppStorage(L10n.storageKey) private var appLanguage = L10n.defaultLanguage

    var body: some View {
        Button {
            HelpDocumentation.open(anchor: anchor, language: appLanguage)
        } label: {
            Image(systemName: "questionmark.circle")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(hint ?? L10n.t("打开帮助文档对应说明", "Open the matching help article"))
        .accessibilityLabel(L10n.t("帮助：打开文档", "Help: open documentation"))
    }
}
