import AppKit
import EventKit
import Foundation
import Network
import Security

enum KeychainError: LocalizedError {
    case status(OSStatus)
    case invalidData

    var errorDescription: String? {
        switch self {
        case .status(let status): SecCopyErrorMessageString(status, nil) as String? ?? "Keychain 错误 \(status)"
        case .invalidData: "Keychain 数据格式无效"
        }
    }
}

enum KeychainService {
    private static let service = "org.researchworkbench.app"

    static func set(_ value: String, for key: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            attributes.forEach { add[$0.key] = $0.value }
            let addStatus = SecItemAdd(add as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError.status(addStatus) }
        } else if status != errSecSuccess {
            throw KeychainError.status(status)
        }
    }

    static func get(_ key: String) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError.status(status) }
        guard let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
            throw KeychainError.invalidData
        }
        return value
    }

    static func delete(_ key: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.status(status)
        }
    }

    static func secretKey(for entry: VaultEntry) -> String { "vault.\(entry.id.uuidString)" }
}

enum ServerMonitor {
    static func check(_ endpoint: ServerEndpoint) async -> ServerHealth {
        let started = ContinuousClock.now
        let reachable: Bool
        let detail: String

        switch endpoint.kind {
        case .http, .https:
            var components = URLComponents()
            components.scheme = endpoint.kind == .https ? "https" : "http"
            components.host = endpoint.host
            components.port = endpoint.port
            components.path = endpoint.path.hasPrefix("/") ? endpoint.path : "/\(endpoint.path)"
            guard let url = components.url else {
                return ServerHealth(state: .offline, checkedAt: Date(), detail: "地址无效")
            }
            do {
                var request = URLRequest(url: url, timeoutInterval: 5)
                request.httpMethod = "HEAD"
                let (_, response) = try await URLSession.shared.data(for: request)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                reachable = (100..<500).contains(code)
                detail = "HTTP \(code)"
            } catch {
                reachable = false
                detail = error.localizedDescription
            }
        case .ssh, .tcp:
            reachable = await tcpCheck(host: endpoint.host, port: endpoint.port)
            detail = reachable ? "TCP 端口可达" : "连接超时或被拒绝"
        }

        let elapsed = ContinuousClock.now - started
        let latency = Int(elapsed.components.seconds * 1_000) + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
        return ServerHealth(
            state: reachable ? (latency > 1_500 ? .degraded : .online) : .offline,
            latencyMS: latency,
            checkedAt: Date(),
            detail: detail
        )
    }

    private static func tcpCheck(host: String, port: Int) async -> Bool {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { return false }
        return await withCheckedContinuation { continuation in
            let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
            let completion = OneShotBoolContinuation(continuation)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    completion.finish(true)
                    connection.cancel()
                case .failed, .cancelled:
                    completion.finish(false)
                default: break
                }
            }
            connection.start(queue: DispatchQueue.global(qos: .utility))
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5) {
                completion.finish(false)
                connection.cancel()
            }
        }
    }
}

private final class OneShotBoolContinuation: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Bool, Never>?

    init(_ continuation: CheckedContinuation<Bool, Never>) {
        self.continuation = continuation
    }

    func finish(_ value: Bool) {
        lock.lock()
        let current = continuation
        continuation = nil
        lock.unlock()
        current?.resume(returning: value)
    }
}

enum RepositoryMonitor {
    static func status(for repo: RepositoryBookmark) async -> RepositoryStatus {
        await Task.detached(priority: .utility) {
            var result = RepositoryStatus()
            if !repo.localPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let status = ProcessRunner.run("/usr/bin/git", ["-C", repo.localPath, "status", "--porcelain=v1", "-b"])
                if status.exitCode == 0 {
                    let lines = status.output.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                    if let header = lines.first {
                        let clean = header.replacingOccurrences(of: "## ", with: "")
                        result.branch = clean.split(separator: ".").first.map(String.init) ?? clean
                        if let ahead = captureInt("ahead ([0-9]+)", in: header) { result.ahead = ahead }
                        if let behind = captureInt("behind ([0-9]+)", in: header) { result.behind = behind }
                    }
                    result.changes = max(0, lines.filter { !$0.isEmpty }.count - 1)
                    let log = ProcessRunner.run("/usr/bin/git", ["-C", repo.localPath, "log", "-1", "--pretty=%s · %cr"])
                    if log.exitCode == 0 { result.lastCommit = log.output.trimmingCharacters(in: .whitespacesAndNewlines) }
                } else {
                    result.error = status.output.isEmpty ? "无法读取本地仓库" : status.output
                }
            }

            let slug = repo.githubSlug.trimmingCharacters(in: .whitespacesAndNewlines)
            if !slug.isEmpty, let url = URL(string: "https://api.github.com/repos/\(slug)") {
                var request = URLRequest(url: url, timeoutInterval: 8)
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                request.setValue("ResearchWorkbench/1.0", forHTTPHeaderField: "User-Agent")
                do {
                    let (data, response) = try await URLSession.shared.data(for: request)
                    if (response as? HTTPURLResponse)?.statusCode == 200,
                       let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                        result.openIssues = json["open_issues_count"] as? Int
                        if let raw = json["pushed_at"] as? String { result.remoteUpdatedAt = ISO8601DateFormatter().date(from: raw) }
                    }
                } catch { /* Local status remains useful while offline. */ }
            }
            return result
        }.value
    }

    private static func captureInt(_ pattern: String, in text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return Int(text[range])
    }
}

private enum ProcessRunner {
    struct Result { var output: String; var exitCode: Int32 }

    static func run(_ executable: String, _ arguments: [String]) -> Result {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return Result(output: String(data: data, encoding: .utf8) ?? "", exitCode: process.terminationStatus)
        } catch {
            return Result(output: error.localizedDescription, exitCode: -1)
        }
    }
}

final class CalendarService {
    static let shared = CalendarService()
    private let store = EKEventStore()

    func fetchUpcoming(days: Int) async throws -> [CalendarAgendaItem] {
        let status = EKEventStore.authorizationStatus(for: .event)
        if status == .notDetermined { return [] }
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            throw NSError(domain: "Calendar", code: 1, userInfo: [NSLocalizedDescriptionKey: "未获得日历访问权限"])
        }
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: days, to: start) ?? Date()
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate).map {
            CalendarAgendaItem(
                id: $0.eventIdentifier ?? UUID().uuidString,
                title: $0.title ?? "未命名日程",
                startDate: $0.startDate,
                endDate: $0.endDate,
                calendarName: $0.calendar.title,
                colorHex: "#5E7CFF",
                location: $0.location
            )
        }.sorted { $0.startDate < $1.startDate }
    }

    func requestAccess() async throws {
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
            _ = try await store.requestFullAccessToEvents()
        }
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            throw NSError(domain: "Calendar", code: 1, userInfo: [NSLocalizedDescriptionKey: "未获得日历访问权限"])
        }
    }

    func addEvent(title: String, start: Date, end: Date, notes: String?) async throws {
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
            _ = try await store.requestFullAccessToEvents()
        }
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            throw NSError(domain: "Calendar", code: 1, userInfo: [NSLocalizedDescriptionKey: "未获得日历写入权限"])
        }
        let event = EKEvent(eventStore: store)
        event.title = title
        event.startDate = start
        event.endDate = end
        event.notes = notes
        event.calendar = store.defaultCalendarForNewEvents
        try store.save(event, span: .thisEvent)
    }
}

enum CodexUsageService {
    static func readLatest() async -> CodexUsageSnapshot {
        await Task.detached(priority: .utility) {
            let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
            guard let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else { return .empty }

            let files = (enumerator.allObjects as? [URL] ?? [])
                .filter { $0.pathExtension == "jsonl" }
                .sorted {
                    let left = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    let right = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    return left > right
                }

            for file in files.prefix(8) {
                guard let data = try? Data(contentsOf: file),
                      let text = String(data: data.suffix(3_000_000), encoding: .utf8) else { continue }
                for line in text.split(separator: "\n").reversed() {
                    guard let raw = line.data(using: .utf8),
                          let root = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
                          let payload = root["payload"] as? [String: Any],
                          payload["type"] as? String == "token_count",
                          let limits = payload["rate_limits"] as? [String: Any] else { continue }
                    let info = payload["info"] as? [String: Any]
                    let totalUsage = info?["total_token_usage"] as? [String: Any]
                    let primary = limits["primary"] as? [String: Any]
                    let timestamp = (root["timestamp"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
                    return CodexUsageSnapshot(
                        usedPercent: primary?["used_percent"] as? Double,
                        resetsAt: (primary?["resets_at"] as? Double).map(Date.init(timeIntervalSince1970:)),
                        windowMinutes: primary?["window_minutes"] as? Int,
                        planType: limits["plan_type"] as? String,
                        totalTokens: totalUsage?["total_tokens"] as? Int,
                        sourceDate: timestamp
                    )
                }
            }
            return .empty
        }.value
    }
}
