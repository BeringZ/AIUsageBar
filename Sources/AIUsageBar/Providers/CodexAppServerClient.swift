import Foundation
import SystemConfiguration

// MARK: - Data types

struct CodexRateWindow {
    var usedPercent: Double
    var windowMinutes: Int
    var resetsAt: Date
    var remainingPercent: Double { 100 - usedPercent }
}

struct CodexRateLimits {
    var planType: String?
    var windows: [CodexRateWindow]
}

enum CodexError: LocalizedError {
    case cliMissing
    case processDied
    case timeout
    case badResponse(String)
    case backendError(String)

    var errorDescription: String? {
        switch self {
        case .cliMissing: return "Codex CLI required"
        case .processDied: return "codex app-server exited unexpectedly"
        case .timeout: return "codex app-server timeout"
        case .badResponse(let m): return "Unexpected response: \(m)"
        case .backendError(let m): return m
        }
    }

    /// Worth one more attempt: a flaky proxy or a dropped connection fails a
    /// single request without meaning the account or CLI is broken.
    var isTransient: Bool {
        switch self {
        case .timeout, .processDied, .backendError: return true
        case .cliMissing, .badResponse: return false
        }
    }
}

/// Speaks the official Codex App Server JSON-RPC protocol over stdio:
///   initialize -> initialized -> account/rateLimits/read
///
/// One short-lived `codex app-server` process per read; stateless and robust.
/// The official schema guarantees RateLimitWindow { usedPercent,
/// windowDurationMins, resetsAt }; windows are labeled by duration, never by
/// primary/secondary order (the backend may return only one bucket).
enum CodexAppServerClient {
    static let requestTimeout: TimeInterval = 45

    // MARK: Binary discovery

    static func codexBinaryPath() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "/opt/homebrew/bin/codex",
            "/usr/local/bin/codex",
            home + "/.local/bin/codex",
            home + "/.workbuddy/binaries/node/workspace/node_modules/@openai/codex-darwin-arm64/vendor/aarch64-apple-darwin/bin/codex",
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    // MARK: Proxy handling
    //
    // Empirically codex honors only UPPERCASE HTTPS_PROXY/HTTP_PROXY (lowercase
    // is ignored and it tries a direct connection which fails behind firewalls).
    // GUI-launched apps have no shell env, so read the macOS system proxy.

    static func systemProxyURL() -> String? {
        if let custom = UserDefaults.standard.string(forKey: "codex_proxy"), !custom.isEmpty {
            return custom
        }
        guard let store = SCDynamicStoreCreate(nil, "com.bering.aiusagebar" as CFString, nil, nil),
              let proxies = SCDynamicStoreCopyProxies(store) as? [String: Any] else { return nil }
        let enabled = proxies[kSCPropNetProxiesHTTPSEnable as String] as? Int ?? 0
        guard enabled == 1,
              let host = proxies[kSCPropNetProxiesHTTPSProxy as String] as? String,
              let port = proxies[kSCPropNetProxiesHTTPSPort as String] as? Int else { return nil }
        return "http://\(host):\(port)"
    }

    // MARK: Public API

    static func readRateLimits() async throws -> CodexRateLimits {
        guard let codexPath = codexBinaryPath() else { throw CodexError.cliMissing }
        let proxy = systemProxyURL()
        // Blocking exchange runs off the cooperative pool.
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global().async {
                do {
                    continuation.resume(returning: try exchange(codexPath: codexPath, proxyURL: proxy))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: Run state (watchdog-shared)

    private final class RunState: @unchecked Sendable {
        private let lock = NSLock()
        private var expired = false

        func arm(_ task: Process, seconds: TimeInterval) -> DispatchWorkItem {
            let item = DispatchWorkItem { [weak self] in
                guard let self, !self.isExpired() else { return }
                self.markExpired()
                if task.isRunning { task.terminate() }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: item)
            return item
        }

        private func markExpired() {
            lock.lock(); expired = true; lock.unlock()
        }

        func isExpired() -> Bool {
            lock.lock(); defer { lock.unlock() }
            return expired
        }
    }

    // MARK: Blocking exchange

    private static func exchange(codexPath: String, proxyURL: String?) throws -> CodexRateLimits {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: codexPath)
        task.arguments = ["app-server"]
        var env = ProcessInfo.processInfo.environment
        if let proxyURL {
            env["HTTPS_PROXY"] = proxyURL
            env["HTTP_PROXY"] = proxyURL
        }
        task.environment = env
        let input = Pipe()
        let output = Pipe()
        task.standardInput = input
        task.standardOutput = output
        // Never a Pipe: nothing drains it, so a chatty codex build would fill the
        // 64 KB buffer and block the child mid-response (looks like a timeout).
        task.standardError = FileHandle.nullDevice

        let state = RunState()
        let watchdog = state.arm(task, seconds: requestTimeout)
        defer {
            watchdog.cancel()
            if task.isRunning { task.terminate() }
            task.waitUntilExit()
        }

        try task.run()

        func send(_ object: [String: Any]) throws {
            let data = try JSONSerialization.data(withJSONObject: object)
            input.fileHandleForWriting.write(data + Data("\n".utf8))
        }

        var nextID = 1
        // One reader for the whole session: it buffers whatever a single pipe read
        // returned, so a per-request reader would silently drop the tail of a chunk
        // (e.g. a notification that landed in the same read as the response).
        let reader = LineReader(handle: output.fileHandleForReading)
        func request(_ method: String, params: [String: Any]) throws -> [String: Any] {
            let id = nextID
            nextID += 1
            try send(["method": method, "id": id, "params": params])
            while true {
                if state.isExpired() { throw CodexError.timeout }
                guard let line = reader.readLine() else {
                    throw state.isExpired() ? CodexError.timeout : CodexError.processDied
                }
                guard let data = line.data(using: .utf8),
                      let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                // Server notifications (no id) are ignored; we poll for fresh
                // snapshots on the refresh interval instead of pushing.
                guard msg["id"] != nil else { continue }
                if let err = msg["error"] as? [String: Any] {
                    throw CodexError.backendError((err["message"] as? String) ?? "unknown error")
                }
                guard (msg["id"] as? Int) == id else { continue }
                guard let result = msg["result"] as? [String: Any] else {
                    throw CodexError.badResponse(String(line.prefix(200)))
                }
                return result
            }
        }

        // Handshake (official app-server protocol)
        _ = try request("initialize", params: [
            "clientInfo": ["name": "ai_usage_bar", "title": "AIUsageBar", "version": "0.1.0"],
        ])
        try send(["method": "initialized", "params": [String: Any]()])

        let result = try request("account/rateLimits/read", params: [String: Any]())
        return try parseRateLimits(result: result)
    }

    // MARK: Parsing

    private static func parseRateLimits(result: [String: Any]) throws -> CodexRateLimits {
        var windows: [CodexRateWindow] = []
        var planType: String?

        func addSnapshot(_ snapshot: [String: Any]) {
            if let pt = snapshot["planType"] as? String { planType = pt }
            for key in ["primary", "secondary"] {
                guard let w = snapshot[key] as? [String: Any],
                      let used = (w["usedPercent"] as? NSNumber)?.doubleValue,
                      let mins = (w["windowDurationMins"] as? NSNumber)?.intValue else { continue }
                let resets = (w["resetsAt"] as? NSNumber)?.doubleValue ?? 0
                windows.append(CodexRateWindow(
                    usedPercent: used,
                    windowMinutes: mins,
                    resetsAt: Date(timeIntervalSince1970: resets)
                ))
            }
        }

        if let rl = result["rateLimits"] as? [String: Any] {
            addSnapshot(rl)
        }
        if windows.isEmpty, let byId = result["rateLimitsByLimitId"] as? [String: Any] {
            for value in byId.values {
                if let snapshot = value as? [String: Any] { addSnapshot(snapshot) }
            }
        }
        guard !windows.isEmpty else { throw CodexError.badResponse("no quota windows in response") }
        return CodexRateLimits(planType: planType, windows: windows)
    }
}

// MARK: - Line reader (blocking, used off the main thread)

final class LineReader {
    private let handle: FileHandle
    private var buffer = Data()

    init(handle: FileHandle) {
        self.handle = handle
    }

    /// Reads until newline or EOF. Returns nil at EOF.
    func readLine() -> String? {
        while true {
            if let idx = buffer.firstIndex(of: 0x0A) {
                let line = buffer.subdata(in: buffer.startIndex..<idx)
                buffer.removeSubrange(buffer.startIndex...idx)
                return String(data: line, encoding: .utf8)
            }
            let chunk = handle.availableData
            if chunk.isEmpty {
                guard !buffer.isEmpty else { return nil }
                let rest = buffer
                buffer.removeAll()
                return String(data: rest, encoding: .utf8)
            }
            buffer.append(chunk)
        }
    }
}
