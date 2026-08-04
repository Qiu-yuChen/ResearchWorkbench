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

enum ServerMetricsParser {
    static func parse(_ output: String) -> ServerResourceMetrics? {
        var metrics = ServerResourceMetrics()
        var foundMetric = false

        for rawLine in output.split(whereSeparator: \Character.isNewline) {
            let line = String(rawLine)

            if line.hasPrefix("KAI_GPUSTAT|") {
                let payload = String(line.dropFirst("KAI_GPUSTAT|".count))
                if applyGPUStat(payload, to: &metrics) { foundMetric = true }
                continue
            }

            let fields = line.split(separator: "|", omittingEmptySubsequences: false).map {
                String($0).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard let marker = fields.first else { continue }

            switch marker {
            case "KAI_CPU" where fields.count >= 2:
                metrics.cpuUsagePercent = Double(fields[1])
                if fields.count >= 3 { metrics.cpuLogicalCores = Int(fields[2]) }
                foundMetric = true
            case "KAI_MEMORY" where fields.count >= 3:
                metrics.memoryUsedBytes = Int64(fields[1])
                metrics.memoryTotalBytes = Int64(fields[2])
                foundMetric = true
            case "KAI_DISK" where fields.count >= 3:
                metrics.diskUsedBytes = Int64(fields[1])
                metrics.diskTotalBytes = Int64(fields[2])
                foundMetric = true
            case "KAI_LOAD" where fields.count >= 4:
                metrics.loadAverage = fields[1...3].compactMap(Double.init)
                foundMetric = true
            case "KAI_GPU" where fields.count >= 2:
                if let gpu = parseGPU(fields[1]) {
                    metrics.gpus.append(gpu)
                    foundMetric = true
                }
            case "KAI_GPU_USER" where fields.count >= 4:
                addGPUUser(
                    gpuIndex: Int(fields[1]),
                    username: fields[2],
                    memoryUsedMB: integer(fields[3]),
                    to: &metrics
                )
                foundMetric = true
            case "KAI_GPU_PROCESSES" where fields.count >= 2:
                metrics.gpuProcessCount = Int(fields[1])
                foundMetric = true
            case "KAI_GPU_TOOL" where fields.count >= 2:
                metrics.gpuTool = fields[1]
                foundMetric = true
            case "KAI_GPU_UNAVAILABLE":
                foundMetric = true
            default:
                continue
            }
        }

        guard foundMetric else { return nil }
        metrics.gpus.sort { $0.index < $1.index }
        let reportedProcesses = metrics.gpus.reduce(0) { count, gpu in
            count + gpu.users.reduce(0) { $0 + $1.processCount }
        }
        if reportedProcesses > 0 { metrics.gpuProcessCount = reportedProcesses }
        if !metrics.gpus.isEmpty, metrics.gpuTool == nil { metrics.gpuTool = "nvidia-smi" }
        return metrics
    }

    private static func parseGPU(_ csv: String) -> GPUResourceSnapshot? {
        let fields = csv.split(separator: ",", omittingEmptySubsequences: false).map {
            String($0).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard fields.count >= 7, let index = Int(fields[0]) else { return nil }
        return GPUResourceSnapshot(
            index: index,
            name: fields[1],
            utilizationPercent: number(fields[2]),
            memoryUsedMB: integer(fields[3]),
            memoryTotalMB: integer(fields[4]),
            temperatureCelsius: number(fields[5]),
            powerWatts: number(fields[6])
        )
    }

    private static func applyGPUStat(_ payload: String, to metrics: inout ServerResourceMetrics) -> Bool {
        guard let data = payload.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let gpuObjects = root["gpus"] as? [[String: Any]] else { return false }

        let statGPUs = gpuObjects.compactMap(gpuSnapshot)
        if metrics.gpus.isEmpty {
            metrics.gpus = statGPUs
        } else {
            for statGPU in statGPUs {
                guard let index = metrics.gpus.firstIndex(where: { $0.index == statGPU.index }) else {
                    metrics.gpus.append(statGPU)
                    continue
                }
                metrics.gpus[index].users = statGPU.users
            }
        }

        metrics.gpuProcessCount = gpuObjects.reduce(0) { count, gpu in
            count + ((gpu["processes"] as? [Any])?.count ?? 0)
        }
        metrics.gpuTool = "gpustat + nvidia-smi"
        return true
    }

    private static func gpuSnapshot(_ gpu: [String: Any]) -> GPUResourceSnapshot? {
        guard let index = intValue(gpu["index"]) else { return nil }
        return GPUResourceSnapshot(
            index: index,
            name: gpu["name"] as? String ?? "GPU \(index)",
            utilizationPercent: doubleValue(gpu["utilization.gpu"]),
            memoryUsedMB: intValue(gpu["memory.used"]),
            memoryTotalMB: intValue(gpu["memory.total"]),
            temperatureCelsius: doubleValue(gpu["temperature.gpu"]),
            powerWatts: doubleValue(gpu["power.draw"]),
            users: userSnapshots(gpu["processes"] as? [[String: Any]] ?? [])
        )
    }

    private static func userSnapshots(_ processes: [[String: Any]]) -> [GPUUserUsageSnapshot] {
        var totals: [String: (count: Int, memory: Int, hasMemory: Bool)] = [:]
        for process in processes {
            let username = (process["username"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = username.flatMap { $0.isEmpty ? nil : $0 } ?? "unknown"
            var total = totals[key] ?? (count: 0, memory: 0, hasMemory: false)
            total.count += 1
            if let memory = intValue(process["gpu_memory_usage"]) {
                total.memory += memory
                total.hasMemory = true
            }
            totals[key] = total
        }
        return totals.map { username, total in
            GPUUserUsageSnapshot(
                username: username,
                processCount: total.count,
                memoryUsedMB: total.hasMemory ? total.memory : nil
            )
        }
        .sorted {
            if ($0.memoryUsedMB ?? 0) != ($1.memoryUsedMB ?? 0) {
                return ($0.memoryUsedMB ?? 0) > ($1.memoryUsedMB ?? 0)
            }
            return $0.username.localizedCaseInsensitiveCompare($1.username) == .orderedAscending
        }
    }

    private static func addGPUUser(
        gpuIndex: Int?,
        username: String,
        memoryUsedMB: Int?,
        to metrics: inout ServerResourceMetrics
    ) {
        guard let gpuIndex,
              let index = metrics.gpus.firstIndex(where: { $0.index == gpuIndex }) else { return }
        let normalized = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = normalized.isEmpty ? "unknown" : normalized
        if let userIndex = metrics.gpus[index].users.firstIndex(where: { $0.username == key }) {
            metrics.gpus[index].users[userIndex].processCount += 1
            if let memoryUsedMB {
                metrics.gpus[index].users[userIndex].memoryUsedMB =
                    (metrics.gpus[index].users[userIndex].memoryUsedMB ?? 0) + memoryUsedMB
            }
        } else {
            metrics.gpus[index].users.append(GPUUserUsageSnapshot(
                username: key,
                processCount: 1,
                memoryUsedMB: memoryUsedMB
            ))
        }
    }

    private static func number(_ value: String) -> Double? {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, normalized.uppercased() != "N/A" else { return nil }
        return Double(normalized)
    }

    private static func integer(_ value: String) -> Int? {
        number(value).map { Int($0.rounded()) }
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) }
        return nil
    }

    private static func intValue(_ value: Any?) -> Int? {
        doubleValue(value).map { Int($0.rounded()) }
    }
}

private struct SSHMetricsCollection {
    var metrics: ServerResourceMetrics?
    var error: String?
}

private struct SSHCommandOutput {
    var stdout: String = ""
    var stderr: String = ""
    var exitCode: Int32 = -1
    var timedOut = false
}

private enum SSHMetricsCollector {
    private static let remoteScript = #"""
set +e
if command -v nvidia-smi >/dev/null 2>&1; then
  printf 'KAI_GPU_TOOL|nvidia-smi\n'
  nvidia-smi --query-gpu=index,name,utilization.gpu,memory.used,memory.total,temperature.gpu,power.draw --format=csv,noheader,nounits 2>/dev/null | while IFS= read -r gpu_line; do
    printf 'KAI_GPU|%s\n' "$gpu_line"
  done
  nvidia-smi --query-compute-apps=gpu_uuid,pid,used_memory --format=csv,noheader,nounits 2>/dev/null | while IFS=',' read -r gpu_uuid gpu_pid gpu_memory; do
    gpu_uuid=$(printf '%s' "$gpu_uuid" | awk '{$1=$1; print}')
    gpu_pid=$(printf '%s' "$gpu_pid" | awk '{$1=$1; print}')
    gpu_memory=$(printf '%s' "$gpu_memory" | awk '{$1=$1; print}')
    gpu_index=$(nvidia-smi --query-gpu=index,uuid --format=csv,noheader,nounits 2>/dev/null | awk -F',' -v target="$gpu_uuid" '{ uuid=$2; gsub(/^ +| +$/, "", uuid); if (uuid==target) { index=$1; gsub(/^ +| +$/, "", index); print index; exit } }')
    gpu_user=$(ps -o user= -p "$gpu_pid" 2>/dev/null | awk 'NR==1 { print $1 }')
    if [ -n "$gpu_index" ] && [ -n "$gpu_user" ]; then
      printf 'KAI_GPU_USER|%s|%s|%s\n' "$gpu_index" "$gpu_user" "$gpu_memory"
    fi
  done
  if command -v gpustat >/dev/null 2>&1; then
    gpu_stat=$(gpustat --json 2>/dev/null | tr '\n' ' ' | head -c 60000)
    if [ -n "$gpu_stat" ]; then
      printf 'KAI_GPUSTAT|%s\n' "$gpu_stat"
    fi
  fi
else
  printf 'KAI_GPU_UNAVAILABLE\n'
fi

cpu_first=$(awk '/^cpu / { idle=$5+$6; total=0; for (i=2; i<=9; i++) total+=$i; printf "%.0f %.0f", idle, total; exit }' /proc/stat 2>/dev/null)
sleep 0.2
cpu_second=$(awk '/^cpu / { idle=$5+$6; total=0; for (i=2; i<=9; i++) total+=$i; printf "%.0f %.0f", idle, total; exit }' /proc/stat 2>/dev/null)
cpu_cores=$(getconf _NPROCESSORS_ONLN 2>/dev/null)
if [ -n "$cpu_first" ] && [ -n "$cpu_second" ]; then
  set -- $cpu_first
  idle_first=$1
  total_first=$2
  set -- $cpu_second
  idle_second=$1
  total_second=$2
  awk -v i1="$idle_first" -v t1="$total_first" -v i2="$idle_second" -v t2="$total_second" -v cores="$cpu_cores" 'BEGIN { delta=t2-t1; if (delta>0) printf "KAI_CPU|%.1f|%s\n", 100*(delta-(i2-i1))/delta, cores }'
fi

awk '/MemTotal:/ { total=$2*1024 } /MemAvailable:/ { available=$2*1024 } END { if (total>0) printf "KAI_MEMORY|%.0f|%.0f\n", total-available, total }' /proc/meminfo 2>/dev/null
df -B1 -P / 2>/dev/null | awk 'NR==2 { printf "KAI_DISK|%s|%s\n", $3, $2 }'
awk '{ printf "KAI_LOAD|%s|%s|%s\n", $1, $2, $3 }' /proc/loadavg 2>/dev/null
"""#

    static func collect(_ endpoint: ServerEndpoint) async -> SSHMetricsCollection {
        let target = endpoint.effectiveSSHTarget
        guard !target.isEmpty else { return SSHMetricsCollection(error: L("SSH 目标为空")) }

        let output = await runSSH(target: target, port: endpoint.port)
        if output.timedOut { return SSHMetricsCollection(error: L("SSH 指标采集超时")) }
        guard output.exitCode == 0 else {
            let message = firstLine(of: output.stderr).isEmpty
                ? String(format: L("SSH 退出码 %d"), output.exitCode)
                : firstLine(of: output.stderr)
            return SSHMetricsCollection(error: message)
        }
        guard let metrics = ServerMetricsParser.parse(output.stdout) else {
            return SSHMetricsCollection(error: L("远端未返回可识别的系统指标"))
        }
        return SSHMetricsCollection(metrics: metrics)
    }

    private static func runSSH(target: String, port: Int) async -> SSHCommandOutput {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                let stdout = Pipe()
                let stderr = Pipe()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
                process.arguments = [
                    "-o", "BatchMode=yes",
                    "-o", "ConnectTimeout=5",
                    "-o", "ConnectionAttempts=1",
                    "-o", "ServerAliveInterval=3",
                    "-o", "ServerAliveCountMax=1",
                    "-o", "StrictHostKeyChecking=yes",
                    "-o", "LogLevel=ERROR",
                    "-p", String(port),
                    target,
                    remoteScript
                ]
                process.standardOutput = stdout
                process.standardError = stderr
                let completed = DispatchSemaphore(value: 0)
                process.terminationHandler = { _ in completed.signal() }

                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: SSHCommandOutput(stderr: error.localizedDescription))
                    return
                }

                guard completed.wait(timeout: .now() + 12) == .success else {
                    process.terminate()
                    continuation.resume(returning: SSHCommandOutput(timedOut: true))
                    return
                }

                let outputData = stdout.fileHandleForReading.readDataToEndOfFile()
                let errorData = stderr.fileHandleForReading.readDataToEndOfFile()
                continuation.resume(returning: SSHCommandOutput(
                    stdout: String(data: outputData, encoding: .utf8) ?? "",
                    stderr: String(data: errorData, encoding: .utf8) ?? "",
                    exitCode: process.terminationStatus
                ))
            }
        }
    }

    private static func firstLine(of text: String) -> String {
        text.split(whereSeparator: \Character.isNewline).first.map(String.init) ?? ""
    }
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
        case .ssh:
            reachable = await tcpCheck(host: endpoint.host, port: endpoint.port)
            guard reachable else {
                let latency = elapsedMilliseconds(since: started)
                return ServerHealth(state: .offline, latencyMS: latency, checkedAt: Date(), detail: "连接超时或被拒绝")
            }

            let connectionLatency = elapsedMilliseconds(since: started)
            let collection = await SSHMetricsCollector.collect(endpoint)
            if let metrics = collection.metrics {
                let summary = metrics.gpus.isEmpty
                    ? L("系统指标已更新 · 未检测到 NVIDIA GPU")
                    : String(format: L("系统指标已更新 · %d 块 GPU"), metrics.gpus.count)
                return ServerHealth(
                    state: .online,
                    latencyMS: connectionLatency,
                    checkedAt: Date(),
                    detail: summary,
                    metrics: metrics
                )
            }
            return ServerHealth(
                state: .degraded,
                latencyMS: connectionLatency,
                checkedAt: Date(),
                detail: String(format: L("SSH 可达，指标采集失败：%@"), collection.error ?? L("未知错误"))
            )
        case .tcp:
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

    private static func elapsedMilliseconds(since started: ContinuousClock.Instant) -> Int {
        let elapsed = ContinuousClock.now - started
        return Int(elapsed.components.seconds * 1_000) + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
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
