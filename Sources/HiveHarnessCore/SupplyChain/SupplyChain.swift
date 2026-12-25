import CryptoKit
import Foundation

public enum SupplyChainKind: String, Codable, Sendable, CaseIterable {
    case skill
    case plugin
}

public enum SupplyChainError: Error, LocalizedError, Equatable {
    case missingDirectory(String)
    case unsupportedKind(String)
    case tooManyFiles(Int)
    case keychain(String)
    case invalidSignature(String)
    case quarantineNotFound(String)
    case destinationExists(String)
    case invalidManifest(String)

    public var errorDescription: String? {
        switch self {
        case .missingDirectory(let path): return "供应链目录不存在: \(path)"
        case .unsupportedKind(let kind): return "不支持的供应链类型: \(kind)(仅 skill/plugin)"
        case .tooManyFiles(let count): return "目录文件过多(\(count)),超过供应链清单上限"
        case .keychain(let reason): return "供应链签名密钥不可用: \(reason)"
        case .invalidSignature(let reason): return "签名无效: \(reason)"
        case .quarantineNotFound(let id): return "隔离记录不存在: \(id)"
        case .destinationExists(let path): return "原路径已存在,拒绝覆盖: \(path)"
        case .invalidManifest(let reason): return "供应链清单无效: \(reason)"
        }
    }
}

public struct SupplyChainFile: Codable, Sendable, Equatable {
    public var path: String
    public var sha256: String
    public var size: Int
}

/// 权限清单:声明式展示,不代表 HIVE 会执行这些动作。
public struct SupplyChainPermissions: Codable, Sendable, Equatable {
    /// 是否声明网络/远程 MCP 能力
    public var network: Bool
    /// none / read_only / workspace / external
    public var filesystem: String
    public var mcpServers: [String]
    /// 插件声明但 HIVE 不执行的 hooks/commands
    public var hooks: [String]
    public var commands: [String]
    public var skills: Int
    public var allowedDomains: [String]
    public var allowedCommands: [String]
    /// 始终为 false:当前 HIVE 不执行插件代码/handler
    public var executesCode: Bool
    /// 始终为 false:不自动执行任何声明动作
    public var autoExecute: Bool
    public var notes: [String]

    public var risk: String {
        if !mcpServers.isEmpty || !allowedCommands.isEmpty { return "high" }
        if !hooks.isEmpty || !commands.isEmpty || network || !allowedDomains.isEmpty { return "medium" }
        return "low"
    }
}

public struct SupplyChainSignature: Codable, Sendable, Equatable {
    public var algorithm: String
    public var keyID: String
    public var publicKey: String
    public var signature: String
    public var signedAt: Date
}

public struct SupplyChainManifest: Codable, Sendable, Equatable {
    public static let schema = "hive.supplychain/v1"
    public static let sidecarName = ".hive-supplychain.json"

    public var schema: String
    public var id: String
    public var name: String
    public var version: String
    public var kind: SupplyChainKind
    public var source: String
    public var generatedAt: Date
    public var contentHash: String
    public var files: [SupplyChainFile]
    public var permissions: SupplyChainPermissions
    public var signature: SupplyChainSignature?

    /// 签名覆盖的规范化 payload(不包含 signature 自身)。
    public var signingPayload: Data {
        Data("\(schema)\n\(kind.rawValue)\n\(id)\n\(name)\n\(version)\n\(contentHash)".utf8)
    }
}

public enum SupplyChainStatus: String, Codable, Sendable {
    /// 有清单 + hash 匹配 + 签名有效且 key 受信任
    case valid
    /// 有清单 + hash 匹配,但未签名
    case unsigned
    /// 没有盖章清单(无法判断是否被改过)
    case unstamped
    /// 内容与清单 hash 不一致
    case tampered
    /// 有签名但 key 未受信任或签名无效
    case untrusted
}

public struct SupplyChainItem: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var kind: SupplyChainKind
    public var directory: String
    public var name: String
    public var version: String
    public var source: String
    public var status: SupplyChainStatus
    public var risk: String
    public var contentHash: String
    public var fileCount: Int
    public var permissions: SupplyChainPermissions
    public var issues: [String]
    public var signatureKeyID: String?

    public var isHighRisk: Bool { risk == "high" }
}

public struct SupplyChainAuditReport: Codable, Sendable, Equatable {
    public var generatedAt: Date
    public var items: [SupplyChainItem]

    public init(generatedAt: Date = Date(), items: [SupplyChainItem] = []) {
        self.generatedAt = generatedAt
        self.items = items
    }

    public var validCount: Int { items.filter { $0.status == .valid }.count }
    public var unsignedCount: Int { items.filter { $0.status == .unsigned }.count }
    public var unstampedCount: Int { items.filter { $0.status == .unstamped }.count }
    public var tamperedCount: Int { items.filter { $0.status == .tampered }.count }
    public var untrustedCount: Int { items.filter { $0.status == .untrusted }.count }
    public var highRiskCount: Int { items.filter(\.isHighRisk).count }

    public var summary: String {
        "\(items.count) items · valid \(validCount) · unsigned \(unsignedCount) · unstamped \(unstampedCount) · tampered \(tamperedCount) · untrusted \(untrustedCount) · high-risk \(highRiskCount)"
    }
}

/// 本地 Ed25519 签名密钥(Keychain 中保存 base64 32-byte raw key)。
public struct SupplyChainSigner: Sendable {
    public let privateKey: Curve25519.Signing.PrivateKey

    public init(rawRepresentation: Data) throws {
        do {
            privateKey = try Curve25519.Signing.PrivateKey(rawRepresentation: rawRepresentation)
        } catch {
            throw SupplyChainError.keychain("Ed25519 私钥格式无效")
        }
    }

    public static func generate() -> SupplyChainSigner {
        // 强制尝试;随机生成总是有效。
        try! SupplyChainSigner(rawRepresentation: Curve25519.Signing.PrivateKey().rawRepresentation)
    }

    public static func loadOrCreate(
        keychain: any KeychainStoring,
        account: String = "supplychain.signing_key"
    ) throws -> SupplyChainSigner {
        if let stored = try? keychain.string(forKey: account), !stored.isEmpty,
           let data = Data(base64Encoded: stored),
           let signer = try? SupplyChainSigner(rawRepresentation: data) {
            return signer
        }
        let signer = SupplyChainSigner.generate()
        do {
            try keychain.setString(signer.privateKey.rawRepresentation.base64EncodedString(), forKey: account)
        } catch {
            throw SupplyChainError.keychain(error.localizedDescription)
        }
        return signer
    }

    public var publicKeyBase64: String {
        privateKey.publicKey.rawRepresentation.base64EncodedString()
    }

    public var keyID: String {
        let digest = ArtifactLedger.sha256(privateKey.publicKey.rawRepresentation)
        return String(digest.prefix(16))
    }

    public func sign(manifest: SupplyChainManifest, now: Date = Date()) throws -> SupplyChainSignature {
        let signature = try privateKey.signature(for: manifest.signingPayload)
        return SupplyChainSignature(
            algorithm: "ed25519", keyID: keyID, publicKey: publicKeyBase64,
            signature: signature.base64EncodedString(), signedAt: now
        )
    }

    /// 验证签名本身是否由对应公钥签发(不判断信任)。
    public static func verifySignature(manifest: SupplyChainManifest, signature: SupplyChainSignature) -> Bool {
        guard signature.algorithm == "ed25519",
              let publicData = Data(base64Encoded: signature.publicKey),
              let signatureData = Data(base64Encoded: signature.signature),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: publicData)
        else { return false }
        let keyID = String(ArtifactLedger.sha256(publicData).prefix(16))
        guard keyID == signature.keyID else { return false }
        return publicKey.isValidSignature(signatureData, for: manifest.signingPayload)
    }
}

/// 本地信任库:keyID → base64 Ed25519 公钥。
public struct SupplyChainTrustStore: Sendable {
    public let directory: URL
    public let fileURL: URL

    public init(directory: URL) {
        self.directory = directory
        self.fileURL = directory.appendingPathComponent("trusted_keys.json")
    }

    public func keys() -> [String: String] {
        guard let data = try? Data(contentsOf: fileURL),
              let map = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return map
    }

    public func trust(publicKeyBase64: String, keyID: String? = nil) throws -> String {
        guard let data = Data(base64Encoded: publicKeyBase64),
              (try? Curve25519.Signing.PublicKey(rawRepresentation: data)) != nil
        else { throw SupplyChainError.invalidSignature("公钥无效") }
        let computed = String(ArtifactLedger.sha256(data).prefix(16))
        let id = keyID ?? computed
        guard id == computed else { throw SupplyChainError.invalidSignature("keyID 与公钥不匹配") }
        var map = keys()
        map[id] = publicKeyBase64
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(map).write(to: fileURL, options: .atomic)
        return id
    }

    public func isTrusted(keyID: String, publicKeyBase64: String) -> Bool {
        keys()[keyID] == publicKeyBase64
    }
}

public struct SupplyChainQuarantineRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var kind: SupplyChainKind?
    public var name: String
    public var originalPath: String
    public var quarantinedPath: String
    public var reason: String
    public var quarantinedAt: Date
}

/// N11b: 供应链安全服务(清单/签名/审计/隔离/恢复)。
public struct SupplyChainService: Sendable {
    public let directory: URL
    public let trustStore: SupplyChainTrustStore
    public let quarantineDirectory: URL
    public let quarantineRecordsDirectory: URL

    public init(dataDirectory: URL? = nil) {
        let base = dataDirectory ?? HandoffCapsuleService.defaultDataDirectory
        let root = base.appendingPathComponent("supplychain", isDirectory: true)
        self.directory = root
        self.trustStore = SupplyChainTrustStore(directory: root)
        self.quarantineDirectory = root.appendingPathComponent("quarantine/items", isDirectory: true)
        self.quarantineRecordsDirectory = root.appendingPathComponent("quarantine/records", isDirectory: true)
    }

    // MARK: - Manifest

    public func buildManifest(
        directory: URL,
        kind: SupplyChainKind,
        source: String? = nil,
        now: Date = Date()
    ) throws -> SupplyChainManifest {
        let root = directory.standardizedFileURL.resolvingSymlinksInPath()
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else {
            throw SupplyChainError.missingDirectory(directory.path)
        }
        var files: [SupplyChainFile] = []
        if let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey], options: []
        ) {
            for case let url as URL in enumerator {
                let name = url.lastPathComponent
                if name == SupplyChainManifest.sidecarName || name == ".DS_Store" { continue }
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                if values?.isSymbolicLink == true { continue }
                // 技能历史版本/提案目录不属于安装内容。
                if enumerator.level > 1 {
                    let parent = url.deletingLastPathComponent().lastPathComponent
                    if parent == "_versions" || parent == "_proposals" || parent == "_usage" { continue }
                }
                guard values?.isRegularFile == true else { continue }
                guard let data = try? Data(contentsOf: url) else { continue }
                if files.count >= 500 { throw SupplyChainError.tooManyFiles(files.count + 1) }
                let relative = String(url.standardizedFileURL.path.dropFirst(root.path.count + 1))
                files.append(SupplyChainFile(path: relative, sha256: ArtifactLedger.sha256(data), size: data.count))
            }
        }
        files.sort { $0.path < $1.path }
        let contentHash = ArtifactLedger.sha256(Data(files.map { "\($0.path):\($0.sha256)" }.joined(separator: "\n").utf8))
        let permissions = Self.permissions(root: root, kind: kind, source: source)
        let id = Self.identifier(root: root, kind: kind)
        let name = Self.displayName(root: root, kind: kind)
        let version = Self.version(root: root, kind: kind)
        return SupplyChainManifest(
            schema: SupplyChainManifest.schema,
            id: id, name: name, version: version, kind: kind,
            source: source ?? Self.source(root: root, kind: kind),
            generatedAt: now, contentHash: contentHash, files: files,
            permissions: permissions, signature: nil
        )
    }

    /// 写入 `.hive-supplychain.json`;可选签名(并默认信任本地签名 key)。
    @discardableResult
    public func stamp(
        directory: URL,
        kind: SupplyChainKind,
        source: String? = nil,
        signer: SupplyChainSigner? = nil,
        trustSelf: Bool = true,
        now: Date = Date()
    ) throws -> SupplyChainManifest {
        var manifest = try buildManifest(directory: directory, kind: kind, source: source, now: now)
        if let signer {
            manifest.signature = try signer.sign(manifest: manifest, now: now)
            if trustSelf {
                _ = try trustStore.trust(publicKeyBase64: signer.publicKeyBase64)
            }
        }
        try writeManifest(manifest, to: directory)
        return manifest
    }

    public func writeManifest(_ manifest: SupplyChainManifest, to directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(manifest)
        try data.write(to: directory.appendingPathComponent(SupplyChainManifest.sidecarName), options: .atomic)
    }

    public func readStampedManifest(directory: URL) -> SupplyChainManifest? {
        let file = directory.appendingPathComponent(SupplyChainManifest.sidecarName)
        guard let data = try? Data(contentsOf: file) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(SupplyChainManifest.self, from: data)
    }

    /// 校验:重新计算 hash 对比盖章清单,再检查签名/信任。
    public func verify(directory: URL, kind: SupplyChainKind) -> SupplyChainItem {
        let root = directory.standardizedFileURL.resolvingSymlinksInPath()
        let actual: SupplyChainManifest
        do {
            actual = try buildManifest(directory: root, kind: kind, source: nil, now: Date())
        } catch {
            // 无法读取目录时也返回一个可展示的 item。
            let permissions = SupplyChainPermissions(
                network: false, filesystem: "none", mcpServers: [], hooks: [], commands: [],
                skills: 0, allowedDomains: [], allowedCommands: [], executesCode: false,
                autoExecute: false, notes: ["无法读取: \(error.localizedDescription)"]
            )
            return SupplyChainItem(
                id: root.lastPathComponent, kind: kind, directory: root.path,
                name: root.lastPathComponent, version: "", source: "unknown",
                status: .tampered, risk: "high", contentHash: "", fileCount: 0,
                permissions: permissions, issues: [error.localizedDescription], signatureKeyID: nil
            )
        }
        guard let stamped = readStampedManifest(directory: root) else {
            return SupplyChainItem(
                id: actual.id, kind: kind, directory: root.path, name: actual.name,
                version: actual.version, source: actual.source, status: .unstamped,
                risk: actual.permissions.risk, contentHash: actual.contentHash,
                fileCount: actual.files.count, permissions: actual.permissions,
                issues: ["没有 \(SupplyChainManifest.sidecarName) 盖章清单;无法检测是否被修改"],
                signatureKeyID: nil
            )
        }
        var issues: [String] = []
        var status: SupplyChainStatus = .valid
        if stamped.contentHash != actual.contentHash {
            status = .tampered
            let stampedByPath = Dictionary(uniqueKeysWithValues: stamped.files.map { ($0.path, $0.sha256) })
            let actualByPath = Dictionary(uniqueKeysWithValues: actual.files.map { ($0.path, $0.sha256) })
            for (path, hash) in actualByPath where stampedByPath[path] != hash {
                issues.append("文件被修改或新增: \(path)")
            }
            for path in stampedByPath.keys where actualByPath[path] == nil {
                issues.append("文件缺失: \(path)")
            }
            if issues.isEmpty { issues.append("内容 hash 与盖章清单不一致") }
        }
        if status != .tampered {
            if let signature = stamped.signature {
                if !SupplyChainSigner.verifySignature(manifest: stamped, signature: signature) {
                    status = .untrusted
                    issues.append("签名校验失败(内容与签名不匹配或签名格式无效)")
                } else if !trustStore.isTrusted(keyID: signature.keyID, publicKeyBase64: signature.publicKey) {
                    status = .untrusted
                    issues.append("签名 key 未受信任: \(signature.keyID)")
                } else {
                    status = .valid
                }
            } else {
                status = .unsigned
                issues.append("已盖章但未签名")
            }
        }
        return SupplyChainItem(
            id: stamped.id, kind: kind, directory: root.path, name: stamped.name,
            version: stamped.version, source: stamped.source, status: status,
            risk: stamped.permissions.risk, contentHash: stamped.contentHash,
            fileCount: stamped.files.count, permissions: stamped.permissions,
            issues: issues, signatureKeyID: stamped.signature?.keyID
        )
    }

    // MARK: - Audit

    public func audit(skillsDirectory: URL?, pluginsDirectory: URL?) -> SupplyChainAuditReport {
        var items: [SupplyChainItem] = []
        if let skillsDirectory,
           let entries = try? FileManager.default.contentsOfDirectory(at: skillsDirectory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let name = entry.lastPathComponent
                if name.hasPrefix("_") || name.hasPrefix(".") { continue }
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: entry.path, isDirectory: &isDir), isDir.boolValue else { continue }
                guard FileManager.default.fileExists(atPath: entry.appendingPathComponent("SKILL.md").path) else { continue }
                items.append(verify(directory: entry, kind: .skill))
            }
        }
        if let pluginsDirectory,
           let entries = try? FileManager.default.contentsOfDirectory(at: pluginsDirectory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let name = entry.lastPathComponent
                if name.hasPrefix("_") || name.hasPrefix(".") { continue }
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: entry.path, isDirectory: &isDir), isDir.boolValue else { continue }
                let pluginJSON = entry.appendingPathComponent("plugin.json")
                guard FileManager.default.fileExists(atPath: pluginJSON.path) else { continue }
                items.append(verify(directory: entry, kind: .plugin))
            }
        }
        return SupplyChainAuditReport(generatedAt: Date(), items: items)
    }

    // MARK: - Quarantine / rollback

    @discardableResult
    public func quarantine(directory: URL, reason: String, kind: SupplyChainKind? = nil) throws -> SupplyChainQuarantineRecord {
        let root = directory.standardizedFileURL.resolvingSymlinksInPath()
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else {
            throw SupplyChainError.missingDirectory(directory.path)
        }
        let id = "q-\(UUID().uuidString.prefix(8).lowercased())"
        try FileManager.default.createDirectory(at: quarantineDirectory, withIntermediateDirectories: true)
        let target = quarantineDirectory.appendingPathComponent("\(id)-\(root.lastPathComponent)", isDirectory: true)
        do {
            try FileManager.default.moveItem(at: root, to: target)
        } catch {
            // 跨卷回退:复制后删除原目录。
            try FileManager.default.copyItem(at: root, to: target)
            try FileManager.default.removeItem(at: root)
        }
        let record = SupplyChainQuarantineRecord(
            id: id, kind: kind, name: root.lastPathComponent,
            originalPath: root.path, quarantinedPath: target.path,
            reason: reason, quarantinedAt: Date()
        )
        try FileManager.default.createDirectory(at: quarantineRecordsDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(record).write(to: quarantineRecordsDirectory.appendingPathComponent("\(id).json"), options: .atomic)
        return record
    }

    public func quarantineRecords() -> [SupplyChainQuarantineRecord] {
        guard let files = try? FileManager.default.contentsOfDirectory(at: quarantineRecordsDirectory, includingPropertiesForKeys: nil) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return files.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? decoder.decode(SupplyChainQuarantineRecord.self, from: data)
        }.sorted { $0.quarantinedAt > $1.quarantinedAt }
    }

    /// 从隔离区恢复到原路径;若原路径已存在则拒绝(除非 force 将现有内容另移隔离)。
    @discardableResult
    public func restoreQuarantine(recordID: String, force: Bool = false) throws -> URL {
        guard let record = quarantineRecords().first(where: { $0.id == recordID }) else {
            throw SupplyChainError.quarantineNotFound(recordID)
        }
        let source = URL(fileURLWithPath: record.quarantinedPath)
        let target = URL(fileURLWithPath: record.originalPath)
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw SupplyChainError.quarantineNotFound("隔离内容已不存在: \(record.quarantinedPath)")
        }
        if FileManager.default.fileExists(atPath: target.path) {
            guard force else { throw SupplyChainError.destinationExists(target.path) }
            let backup = quarantineDirectory.appendingPathComponent("replaced-\(UUID().uuidString.prefix(8).lowercased())-\(target.lastPathComponent)", isDirectory: true)
            try FileManager.default.moveItem(at: target, to: backup)
        }
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            try FileManager.default.moveItem(at: source, to: target)
        } catch {
            try FileManager.default.copyItem(at: source, to: target)
            try FileManager.default.removeItem(at: source)
        }
        try? FileManager.default.removeItem(at: quarantineRecordsDirectory.appendingPathComponent("\(recordID).json"))
        return target
    }

    // MARK: - Permission inference

    private static func identifier(root: URL, kind: SupplyChainKind) -> String {
        if kind == .skill, let text = try? String(contentsOf: root.appendingPathComponent("SKILL.md"), encoding: .utf8) {
            for line in text.components(separatedBy: "\n").prefix(30) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("id:") {
                    let value = trimmed.dropFirst(3).trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
                    if !value.isEmpty { return value }
                }
            }
        }
        if kind == .plugin, let manifest = pluginManifest(root), !manifest.id.isEmpty { return manifest.id }
        return root.lastPathComponent
    }

    private static func displayName(root: URL, kind: SupplyChainKind) -> String {
        if kind == .skill, let text = try? String(contentsOf: root.appendingPathComponent("SKILL.md"), encoding: .utf8) {
            for line in text.components(separatedBy: "\n").prefix(30) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("name:") {
                    let value = trimmed.dropFirst(5).trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
                    if !value.isEmpty { return value }
                }
            }
        }
        if kind == .plugin, let manifest = pluginManifest(root), !manifest.name.isEmpty { return manifest.name }
        return root.lastPathComponent
    }

    private static func version(root: URL, kind: SupplyChainKind) -> String {
        if kind == .skill, let text = try? String(contentsOf: root.appendingPathComponent("SKILL.md"), encoding: .utf8) {
            for line in text.components(separatedBy: "\n").prefix(30) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("version:") {
                    let value = trimmed.dropFirst(8).trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
                    if !value.isEmpty { return value }
                }
            }
        }
        if kind == .plugin, let manifest = pluginManifest(root) { return manifest.version }
        return "0.0.0"
    }

    private static func source(root: URL, kind: SupplyChainKind) -> String {
        if let data = try? Data(contentsOf: root.appendingPathComponent(".marketplace.json")),
           let provenance = try? JSONDecoder().decode(MarketplaceProvenance.self, from: data) {
            return provenance.source
        }
        return kind == .skill ? "local" : "plugin-studio"
    }

    private static func pluginManifest(_ root: URL) -> PluginManifest? {
        guard let data = try? Data(contentsOf: root.appendingPathComponent("plugin.json")) else { return nil }
        return try? JSONDecoder().decode(PluginManifest.self, from: data)
    }

    private static func permissions(root: URL, kind: SupplyChainKind, source: String?) -> SupplyChainPermissions {
        var notes: [String] = []
        switch kind {
        case .skill:
            var files: [String] = []
            if let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                for case let url as URL in enumerator {
                    let name = url.lastPathComponent
                    if name.hasPrefix("handler.") || name == "run.sh" { files.append(name) }
                }
            }
            if !files.isEmpty {
                notes.append("检测到 handler/run 文件:\(files.joined(separator: ", "));HIVE 当前只注入声明式指令,不执行 handler")
            }
            notes.append("技能为声明式指令;不执行代码、不自动调用工具")
            let marketplace = (try? Data(contentsOf: root.appendingPathComponent(".marketplace.json")))
                .flatMap { try? JSONDecoder().decode(MarketplaceProvenance.self, from: $0) }
            let sourceName = source ?? marketplace?.source ?? "local"
            let hasHandler = !files.isEmpty
            let perms = SupplyChainPermissions(
                network: false, filesystem: "read_only", mcpServers: [], hooks: [], commands: [],
                skills: 1, allowedDomains: [], allowedCommands: [],
                executesCode: false, autoExecute: false, notes: notes
            )
            if hasHandler || sourceName == "github" || sourceName == "modelscope" {
                // risk computed 属性仅根据权限;handler 在 notes 标注; marketplace 来源仍为 low/medium 由 network 决定
            }
            return perms
        case .plugin:
            let manifest = pluginManifest(root)
            let mcpNames = manifest?.mcpServers.map { $0.id.isEmpty ? $0.name : $0.id } ?? []
            var allowedDomains: [String] = []
            var allowedCommands: [String] = []
            if let data = try? Data(contentsOf: root.appendingPathComponent("plugin.json")),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let policy = object["policy"] as? [String: Any] {
                allowedDomains = policy["allowed_domains"] as? [String] ?? []
                allowedCommands = policy["allowed_commands"] as? [String] ?? []
            }
            let hooks = manifest?.hooks ?? []
            let commands = manifest?.commands ?? []
            if !hooks.isEmpty { notes.append("插件声明了 hooks(\(hooks.count));HIVE 不执行 hooks") }
            if !commands.isEmpty { notes.append("插件声明了 commands(\(commands.count));HIVE 不执行 commands") }
            if !mcpNames.isEmpty { notes.append("声明 MCP 服务器:\(mcpNames.joined(separator: ", "));由 MCPRegistry 单独管理/审批,不自动启动") }
            let network = !mcpNames.isEmpty
            let filesystem: String
            if !mcpNames.isEmpty || !allowedCommands.isEmpty { filesystem = "external" }
            else if (manifest?.skills.isEmpty == false) { filesystem = "read_only" }
            else { filesystem = "workspace" }
            if !mcpNames.isEmpty || !allowedCommands.isEmpty {
                notes.append("高风险:声明了 MCP/执行命令;不会自动执行,需用户显式配置/审批")
            }
            notes.append("HIVE 只安装/展示声明式 SKILL/MCP;不执行插件 TypeScript/handler/hooks")
            return SupplyChainPermissions(
                network: network, filesystem: filesystem, mcpServers: mcpNames, hooks: hooks,
                commands: commands, skills: manifest?.skills.count ?? 0,
                allowedDomains: allowedDomains, allowedCommands: allowedCommands,
                executesCode: false, autoExecute: false, notes: notes
            )
        }
    }
}
