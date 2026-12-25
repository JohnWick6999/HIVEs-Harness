import Foundation

/// QA/隔离运行环境。默认不设置,生产行为不变。
/// - HIVE_DATA_DIR:覆盖 Application Support/HiveHarness(DB、config、cost/checkpoint/artifacts/teams)
/// - HIVE_WORKSPACE:覆盖默认工作区 ~/Documents/HiveHarness
/// - HIVE_KEYCHAIN_SERVICE:覆盖 Keychain service(测试用隔离 service,不接触真实 Key)
public enum HiveRuntimeEnvironment {
    public static let defaultKeychainService = "com.hiveharness.app"
    public static let defaultWorkspaceSubpath = "HiveHarness"

    private static func env(_ key: String) -> String? {
        guard let raw = ProcessInfo.processInfo.environment[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        return raw
    }

    public static var dataDirectoryOverride: URL? {
        env("HIVE_DATA_DIR").map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true) }
    }

    public static var workspaceOverride: URL? {
        env("HIVE_WORKSPACE").map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true) }
    }

    public static var keychainService: String {
        env("HIVE_KEYCHAIN_SERVICE") ?? defaultKeychainService
    }

    public static var isIsolated: Bool {
        dataDirectoryOverride != nil || workspaceOverride != nil || env("HIVE_KEYCHAIN_SERVICE") != nil
    }

    /// 解析 data 目录:优先 HIVE_DATA_DIR;否则 Application Support/HiveHarness。
    public static func resolveDataDirectory() -> URL {
        if let override = dataDirectoryOverride { return override }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("HiveHarness", isDirectory: true)
    }
}
