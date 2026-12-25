import SwiftUI
import HiveHarnessCore

@main
struct HiveHarnessApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup("", id: "main") {
            ChatView()
                .environment(appState)
                .frame(minWidth: 720, minHeight: 600)
                .sheet(isPresented: Binding(
                    get: { appState.showOnboarding },
                    set: { appState.showOnboarding = $0 }
                )) {
                    OnboardingView()
                        .environment(appState)
                        .environment(\.locale, Locale(identifier: appState.appLanguage == "zh" ? "zh_CN" : "en_US"))
                }
        }
        .defaultSize(width: 1040, height: 720)
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)

        // 菜单栏常驻:随时唤起、快速提问
        MenuBarExtra("HIVE's Harness", systemImage: "hexagon") {
            MenuBarView()
                .environment(appState)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView()
                .environment(appState)
                .environment(\.locale, Locale(identifier: appState.appLanguage == "zh" ? "zh_CN" : "en_US"))
                .id(appState.appLanguage)
        }
    }
}

/// 菜单栏菜单内容
struct MenuBarView: View {
    @Environment(AppState.self) private var state
    @Environment(\.openWindow) private var openWindow
    @AppStorage(L10n.storageKey) private var appLanguage = L10n.defaultLanguage
    @State private var quickText = ""

    var body: some View {
        // 快速提问输入框(回车即发送)
        TextField(L10n.t("快速提问…", "Quick prompt…"), text: $quickText)
            .textFieldStyle(.roundedBorder)
            .onSubmit {
                sendQuick()
            }
        Button(L10n.t("发送", "Send")) {
            sendQuick()
        }
        .disabled(quickText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

        Divider()

        Button(L10n.t("打开主窗口", "Open main window")) {
            openWindow(id: "main")
        }
        Button(L10n.t("刷新当前人格历史", "Reload history for this persona")) {
            state.loadHistory()
        }
        Button(L10n.t("清空当前对话", "Clear current conversation")) {
            state.clearMessages()
        }

        Divider()

        Button(L10n.t("退出 HIVE's Harness", "Quit HIVE's Harness")) {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    private func sendQuick() {
        let text = quickText
        quickText = ""
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        // 打开窗口让用户看到回复,再发送
        openWindow(id: "main")
        Task {
            await state.sendStreaming(text)
        }
    }
}
