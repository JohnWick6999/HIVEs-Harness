import Foundation
@testable import HiveHarnessCore
import Testing

private func writeExecutable(_ url: URL, _ body: String) throws {
    try body.write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
}

@Suite("N5 DNS pinning / 固定 IP HTTP", .serialized)
struct PinnedHTTPTests {
    @Test("curl 参数固定 --resolve、禁代理、不使用 -L/--insecure")
    func curlArguments() {
        let args = PinnedHTTPClient.curlArguments(
            url: URL(string: "https://example.com/a?b=1")!,
            method: "POST",
            headers: ["Accept": "text/plain", "Content-Type": "application/json"],
            hasBody: true,
            resolveHost: "example.com:443:93.184.216.34",
            timeout: 20,
            headerFile: "/tmp/h",
            outputFile: "/tmp/o",
            bodyFile: "/tmp/b"
        )
        let joined = args.joined(separator: " ")
        #expect(joined.contains("--resolve example.com:443:93.184.216.34"))
        #expect(joined.contains("--noproxy *"))
        #expect(joined.contains("--proto =http,https"))
        #expect(joined.contains("--data-binary @/tmp/b"))
        #expect(!joined.contains("--location"))
        #expect(!joined.contains("--insecure"))
        #expect(!joined.contains("--max-redirs"))
        #expect(args.last == "https://example.com/a?b=1")
    }

    @Test("validateAndResolve 返回公网地址, 拒绝私网/userinfo")
    func validateAndResolve() async throws {
        let publicResolver: URLSafety.Resolver = { _ in ["93.184.216.34", "2606:2800:220:1:248:1893:25c8:1946"] }
        let addresses = try await URLSafety.validateAndResolve(URL(string: "https://example.com/")!, dnsResolver: publicResolver)
        #expect(addresses.first == "93.184.216.34")
        let privateResolver: URLSafety.Resolver = { _ in ["10.0.0.1"] }
        await #expect(throws: ToolError.self) {
            _ = try await URLSafety.validateAndResolve(URL(string: "https://example.com/")!, dnsResolver: privateResolver)
        }
        await #expect(throws: ToolError.self) {
            _ = try await URLSafety.validateAndResolve(URL(string: "https://user:pass@example.com/")!, dnsResolver: publicResolver)
        }
    }

    @Test("默认 HTTPGetTool 走固定 IP 传输(non-live: mock curl)")
    func pinnedFetchWithMockCurl() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hive-pinned-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = dir.appendingPathComponent("resolve.log")
        let script = dir.appendingPathComponent("mock-curl.sh")
        try writeExecutable(script, """
        #!/bin/bash
        header=""; out=""
        while [ $# -gt 0 ]; do
          case "$1" in
            --dump-header) header="$2"; shift 2 ;;
            --output) out="$2"; shift 2 ;;
            --resolve) printf '%s\\n' "$2" >> '\(log.path)'; shift 2 ;;
            --write-out|--max-time|--connect-timeout|--proto|--noproxy|--request|--header|--data-binary) shift 2 ;;
            *) shift ;;
          esac
        done
        printf 'HTTP/1.1 200 OK\\r\\nContent-Type: text/plain\\r\\n\\r\\n' > "$header"
        printf 'pinned-body' > "$out"
        printf '200'
        """)
        let client = PinnedHTTPClient(
            dnsResolver: { _ in ["93.184.216.34"] },
            curlPath: script.path
        )
        let response = try await client.fetch(method: "GET", url: URL(string: "https://example.com/")!, headers: ["Accept": "text/plain"], body: nil)
        #expect(response.statusCode == 200)
        #expect(String(data: response.body, encoding: .utf8) == "pinned-body")
        let resolved = try String(contentsOf: log, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(resolved == "example.com:443:93.184.216.34")
    }

    @Test("重定向到私网在跟随前被拒绝(不发起第二跳)")
    func redirectToPrivateRejected() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hive-pinned-redirect-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let counter = dir.appendingPathComponent("count")
        let script = dir.appendingPathComponent("mock-curl.sh")
        try writeExecutable(script, """
        #!/bin/bash
        header=""; out=""
        while [ $# -gt 0 ]; do
          case "$1" in
            --dump-header) header="$2"; shift 2 ;;
            --output) out="$2"; shift 2 ;;
            --write-out|--max-time|--connect-timeout|--proto|--noproxy|--request|--header|--data-binary|--resolve) shift 2 ;;
            *) shift ;;
          esac
        done
        printf 'x' >> '\(counter.path)'
        printf 'HTTP/1.1 302 Found\\r\\nLocation: http://127.0.0.1/private\\r\\n\\r\\n' > "$header"
        : > "$out"
        printf '302'
        """)
        let client = PinnedHTTPClient(
            dnsResolver: { _ in ["93.184.216.34"] },
            curlPath: script.path
        )
        await #expect(throws: ToolError.self) {
            _ = try await client.fetch(method: "GET", url: URL(string: "https://example.com/start")!, headers: [:], body: nil)
        }
        let count = try String(contentsOf: counter, encoding: .utf8)
        #expect(count == "x", "private redirect must be blocked before a second request")
    }

    @Test(
        "真实公网请求: 默认 HTTPGetTool 固定 IP 拉取 example.com",
        .enabled(if: ProcessInfo.processInfo.environment["HIVE_PINNED_HTTP_LIVE"] == "1")
    )
    func livePinnedFetch() async throws {
        let tool = HTTPGetTool()
        let result = try await tool.run(arguments: ["url": AnyCodable("https://example.com/")])
        print("PINNED_HTTP_LIVE_RESULT: \(result.text.prefix(300))")
        #expect(result.text.contains("HTTP 200"))
        #expect(result.text.contains("Example Domain"))
    }
}
