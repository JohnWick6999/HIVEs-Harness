import Foundation
import Darwin

/// 公网 URL 安全检查:字面量地址、DNS 结果与重定向目标统一校验。
public enum URLSafety {
    public typealias Resolver = @Sendable (String) async throws -> [String]

    public static let systemResolver: Resolver = { host in
        try await Task.detached(priority: .utility) {
            try resolveBlocking(host)
        }.value
    }

    /// 校验 URL 协议/主机,并解析所有地址;任何私网/环回/保留地址都拒绝。
    /// 返回已校验的地址列表,供调用方把连接固定到其中某个 IP(防 DNS rebinding)。
    public static func validateAndResolve(
        _ url: URL,
        dnsResolver: Resolver = systemResolver
    ) async throws -> [String] {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host?.trimmingCharacters(in: .whitespacesAndNewlines),
              !host.isEmpty
        else {
            throw ToolError.invalidArguments("需要完整的 http/https URL")
        }
        guard url.user == nil, url.password == nil else {
            throw ToolError.invalidArguments("URL 不允许包含用户名/密码凭据")
        }
        let normalizedHost = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !isPrivateHost(normalizedHost) else {
            throw ToolError.permissionDenied("http_get 不允许访问本机或私网地址: \(host)")
        }
        let addresses = try await dnsResolver(normalizedHost)
        guard !addresses.isEmpty else {
            throw ToolError.execution("无法解析主机: \(host)")
        }
        for address in addresses where isPrivateAddress(address) {
            throw ToolError.permissionDenied("http_get 主机解析到本机或私网地址: \(host) → \(address)")
        }
        return addresses
    }

    public static func validate(_ url: URL, dnsResolver: Resolver = systemResolver) async throws {
        _ = try await validateAndResolve(url, dnsResolver: dnsResolver)
    }

    /// 同步校验(供 URLSession 重定向委托使用):字面量 + 系统 DNS 结果都必须是公网。
    public static func validateSync(_ url: URL) throws {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host?.trimmingCharacters(in: .whitespacesAndNewlines),
              !host.isEmpty
        else {
            throw ToolError.invalidArguments("需要完整的 http/https URL")
        }
        guard url.user == nil, url.password == nil else {
            throw ToolError.invalidArguments("URL 不允许包含用户名/密码凭据")
        }
        let normalizedHost = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !isPrivateHost(normalizedHost) else {
            throw ToolError.permissionDenied("http_get 不允许访问本机或私网地址: \(host)")
        }
        let addresses = try resolveBlocking(normalizedHost)
        guard !addresses.isEmpty else {
            throw ToolError.execution("无法解析主机: \(host)")
        }
        for address in addresses where isPrivateAddress(address) {
            throw ToolError.permissionDenied("http_get 主机解析到本机或私网地址: \(host) → \(address)")
        }
    }

    /// 字面量主机是否为 localhost/私网/保留地址(支持十进制、十六进制、八进制 IPv4 与 IPv6)。
    public static func isPrivateHost(_ rawHost: String) -> Bool {
        let host = rawHost.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !host.isEmpty else { return true }
        if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local")
            || host.hasSuffix(".internal") || host.hasSuffix(".home.arpa") {
            return true
        }
        if host.contains(":") {
            return isPrivateIPv6(host)
        }
        if let bytes = parseIPv4Numeric(host) {
            return isPrivateIPv4(bytes)
        }
        return false
    }

    /// 解析后的 IP 字符串是否属于私网/环回/链路本地/组播/保留段。
    public static func isPrivateAddress(_ rawAddress: String) -> Bool {
        let address = rawAddress.split(separator: "%", maxSplits: 1).first.map(String.init) ?? rawAddress
        if address.contains(":") {
            return isPrivateIPv6(address)
        }
        if let bytes = parseIPv4Numeric(address) {
            return isPrivateIPv4(bytes)
        }
        return false
    }

    // MARK: - IPv4

    private static func parseIPv4Numeric(_ host: String) -> [UInt8]? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(parts.count) else { return nil }
        var numbers: [UInt32] = []
        for part in parts {
            guard let value = parseNumber(String(part)) else { return nil }
            numbers.append(value)
        }
        var value: UInt32
        if numbers.count == 1 {
            value = numbers[0]
        } else {
            var accumulated: UInt32 = 0
            for index in 0..<(numbers.count - 1) {
                guard numbers[index] <= 255 else { return nil }
                accumulated |= numbers[index] << UInt32(24 - index * 8)
            }
            let remaining = 4 - (numbers.count - 1)
            let maxLast: UInt32 = remaining == 4 ? UInt32.max : (UInt32(1) << UInt32(remaining * 8)) - 1
            guard numbers[numbers.count - 1] <= maxLast else { return nil }
            value = accumulated | numbers[numbers.count - 1]
        }
        return [
            UInt8((value >> 24) & 0xff),
            UInt8((value >> 16) & 0xff),
            UInt8((value >> 8) & 0xff),
            UInt8(value & 0xff),
        ]
    }

    private static func parseNumber(_ text: String) -> UInt32? {
        guard !text.isEmpty else { return nil }
        if text.hasPrefix("0x") || text.hasPrefix("0X") {
            return UInt32(text.dropFirst(2), radix: 16)
        }
        if text.count > 1, text.hasPrefix("0") {
            return UInt32(text.dropFirst(), radix: 8)
        }
        return UInt32(text)
    }

    private static func isPrivateIPv4(_ bytes: [UInt8]) -> Bool {
        guard bytes.count == 4 else { return true }
        let a = bytes[0], b = bytes[1], c = bytes[2]
        if a == 0 || a == 10 || a == 127 { return true }
        if a == 100 && (64...127).contains(b) { return true } // CGNAT
        if a == 169 && b == 254 { return true } // link-local
        if a == 172 && (16...31).contains(b) { return true }
        if a == 192 && b == 168 { return true }
        if a == 192 && b == 0 && (c == 0 || c == 2) { return true }
        if a == 198 && (b == 18 || b == 19) { return true }
        if a == 198 && b == 51 && c == 100 { return true }
        if a == 203 && b == 0 && c == 113 { return true }
        if a >= 224 { return true } // multicast + reserved + broadcast
        return false
    }

    // MARK: - IPv6

    private static func isPrivateIPv6(_ host: String) -> Bool {
        let address = host.split(separator: "%", maxSplits: 1).first.map(String.init) ?? host
        var raw = in6_addr()
        guard inet_pton(AF_INET6, address, &raw) == 1 else { return true }
        let bytes = withUnsafeBytes(of: &raw) { Array($0) }
        guard bytes.count == 16 else { return true }
        // :: 与 ::1
        if bytes.allSatisfy({ $0 == 0 }) { return true }
        if bytes.prefix(15).allSatisfy({ $0 == 0 }) && bytes[15] == 1 { return true }
        // IPv4-mapped ::ffff:0:0/96
        if bytes.prefix(10).allSatisfy({ $0 == 0 }) && bytes[10] == 0xff && bytes[11] == 0xff {
            return isPrivateIPv4(Array(bytes[12..<16]))
        }
        // IPv4-compatible ::a.b.c.d (deprecated but still routable in some stacks)
        if bytes.prefix(12).allSatisfy({ $0 == 0 }) && !(bytes[12] == 0 && bytes[13] == 0 && bytes[14] == 0 && (bytes[15] == 0 || bytes[15] == 1)) {
            return isPrivateIPv4(Array(bytes[12..<16]))
        }
        if bytes[0] == 0xff { return true } // multicast
        if bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80 { return true } // link-local
        if (bytes[0] & 0xfe) == 0xfc { return true } // ULA
        return false
    }

    // MARK: - DNS

    private static func resolveBlocking(_ host: String) throws -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var result: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, nil, &hints, &result)
        guard status == 0, let first = result else {
            throw ToolError.execution("无法解析主机: \(host)")
        }
        defer { freeaddrinfo(first) }
        var addresses: [String] = []
        var pointer: UnsafeMutablePointer<addrinfo>? = first
        while let info = pointer {
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(
                info.pointee.ai_addr,
                info.pointee.ai_addrlen,
                &buffer,
                socklen_t(buffer.count),
                nil,
                0,
                NI_NUMERICHOST
            ) == 0 {
                let address = String(cString: buffer)
                if !addresses.contains(address) { addresses.append(address) }
            }
            pointer = info.pointee.ai_next
        }
        return addresses
    }
}

/// URLSession 重定向守卫:每一跳在跟随前重新做 URL/地址校验。
/// 使用同步校验以保持 URLSession 委托回调的同步完成语义。
public final class HTTPRedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    public override init() {
        super.init()
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let url = request.url, (try? URLSafety.validateSync(url)) != nil else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}
