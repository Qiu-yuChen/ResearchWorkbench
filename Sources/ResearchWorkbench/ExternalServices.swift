import Foundation

enum DeadlineService {
    private static let source = URL(string: "https://raw.githubusercontent.com/ccfddl/ccfddl.github.io/page/conference/allconf.yml")!

    static func fetchUpcoming(categories: Set<String>, ranks: Set<String>) async throws -> [ConferenceDeadline] {
        let cache = cacheURL("ccf-allconf.yml")
        let yaml: String
        do {
            var request = URLRequest(url: source, timeoutInterval: 15)
            request.cachePolicy = .reloadRevalidatingCacheData
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            yaml = String(decoding: data, as: UTF8.self)
            try? data.write(to: cache, options: .atomic)
        } catch {
            guard let data = try? Data(contentsOf: cache) else { throw error }
            yaml = String(decoding: data, as: UTF8.self)
        }

        let parsed = DeadlineYAMLParser.parse(yaml)
        let now = Date().addingTimeInterval(-86_400)
        return parsed
            .filter { $0.deadline > now }
            .filter { categories.isEmpty || categories.contains($0.category) }
            .filter { ranks.isEmpty || ranks.contains($0.rank) }
            .sorted { $0.deadline < $1.deadline }
    }

    private static func cacheURL(_ name: String) -> URL {
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ResearchWorkbench", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(name)
    }
}

enum DeadlineYAMLParser {
    private struct Conference {
        var title = ""
        var description = ""
        var category = ""
        var rank = "N"
    }

    private struct Edition {
        var year = 0
        var link = ""
        var timezone = "UTC"
        var place = ""
        var dates: [(raw: String, label: String, index: Int)] = []
    }

    static func parse(_ yaml: String) -> [ConferenceDeadline] {
        var output: [ConferenceDeadline] = []
        var conference = Conference()
        var edition: Edition?
        var timelineIndex = 0

        func clean(_ value: Substring) -> String {
            value.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
        }

        func flushEdition() {
            guard let current = edition, current.year > 0 else { return }
            for date in current.dates {
                guard let parsed = parseDate(date.raw, timezone: current.timezone) else { continue }
                let id = "\(conference.title.lowercased())-\(current.year)-\(date.label)-\(date.index)"
                output.append(ConferenceDeadline(
                    id: id,
                    title: conference.title,
                    description: conference.description,
                    category: conference.category,
                    rank: conference.rank,
                    year: current.year,
                    deadline: parsed,
                    deadlineLabel: date.label,
                    timezone: current.timezone,
                    website: current.link,
                    place: current.place
                ))
            }
        }

        for line in yaml.split(separator: "\n", omittingEmptySubsequences: false) {
            let indent = line.prefix { $0 == " " }.count
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if indent == 0, trimmed.hasPrefix("- title:") {
                flushEdition()
                edition = nil
                timelineIndex = 0
                conference = Conference(title: clean(trimmed.dropFirst("- title:".count)))
                continue
            }
            if indent == 2, trimmed.hasPrefix("description:") {
                conference.description = clean(trimmed.dropFirst("description:".count))
            } else if indent == 2, trimmed.hasPrefix("sub:") {
                conference.category = clean(trimmed.dropFirst("sub:".count))
            } else if indent == 4, trimmed.hasPrefix("ccf:") {
                conference.rank = clean(trimmed.dropFirst("ccf:".count))
            } else if trimmed.hasPrefix("- year:") {
                flushEdition()
                timelineIndex = 0
                edition = Edition(year: Int(clean(trimmed.dropFirst("- year:".count))) ?? 0)
            } else if indent == 4, trimmed.hasPrefix("link:") {
                edition?.link = clean(trimmed.dropFirst("link:".count))
            } else if indent == 4, trimmed.hasPrefix("timezone:") {
                edition?.timezone = clean(trimmed.dropFirst("timezone:".count))
            } else if indent == 4, trimmed.hasPrefix("place:") {
                edition?.place = clean(trimmed.dropFirst("place:".count))
            } else if trimmed.hasPrefix("- abstract_deadline:") || trimmed.hasPrefix("abstract_deadline:") {
                let key = trimmed.hasPrefix("-") ? "- abstract_deadline:" : "abstract_deadline:"
                let raw = clean(trimmed.dropFirst(key.count))
                if raw.uppercased() != "TBD" {
                    timelineIndex += 1
                    edition?.dates.append((raw, "摘要", timelineIndex))
                }
            } else if trimmed.hasPrefix("- deadline:") || trimmed.hasPrefix("deadline:") {
                let key = trimmed.hasPrefix("-") ? "- deadline:" : "deadline:"
                let raw = clean(trimmed.dropFirst(key.count))
                if raw.uppercased() != "TBD" {
                    timelineIndex += 1
                    edition?.dates.append((raw, "投稿", timelineIndex))
                }
            }
        }
        flushEdition()
        return output
    }

    private static func parseDate(_ value: String, timezone: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.timeZone = fixedTimeZone(timezone)
        return formatter.date(from: value)
    }

    private static func fixedTimeZone(_ value: String) -> TimeZone {
        let normalized = value.uppercased().replacingOccurrences(of: "AOE", with: "UTC-12")
        guard normalized.hasPrefix("UTC") else { return TimeZone(secondsFromGMT: 0)! }
        let suffix = normalized.dropFirst(3)
        guard !suffix.isEmpty else { return TimeZone(secondsFromGMT: 0)! }
        let sign = suffix.first == "-" ? -1 : 1
        let number = suffix.dropFirst().split(separator: ":")
        let hours = Int(number.first ?? "0") ?? 0
        let minutes = number.count > 1 ? (Int(number[1]) ?? 0) : 0
        return TimeZone(secondsFromGMT: sign * (hours * 3_600 + minutes * 60)) ?? TimeZone(secondsFromGMT: 0)!
    }
}

struct OutlookDeviceCode: Decodable {
    let deviceCode: String
    let userCode: String
    let verificationUri: String
    let expiresIn: Int
    let interval: Int?
    let message: String

    enum CodingKeys: String, CodingKey {
        case deviceCode = "device_code"
        case userCode = "user_code"
        case verificationUri = "verification_uri"
        case expiresIn = "expires_in"
        case interval, message
    }
}

actor OutlookService {
    static let shared = OutlookService()

    private let accessKey = "outlook.access-token"
    private let refreshKey = "outlook.refresh-token"
    private let expiryKey = "outlook.expiry"
    private let scopes = "offline_access User.Read Mail.Read"

    func isConnected() -> Bool {
        (try? KeychainService.get(refreshKey)) != nil || (try? KeychainService.get(accessKey)) != nil
    }

    func disconnect() {
        try? KeychainService.delete(accessKey)
        try? KeychainService.delete(refreshKey)
        try? KeychainService.delete(expiryKey)
    }

    func connect(settings: OutlookSettings, onMessage: @escaping @Sendable (String) -> Void) async throws {
        guard !settings.clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ServiceError.message("请先填写 Microsoft Entra 应用 Client ID")
        }
        let tenant = settings.tenant.isEmpty ? "common" : settings.tenant
        let deviceURL = URL(string: "https://login.microsoftonline.com/\(tenant)/oauth2/v2.0/devicecode")!
        let data = try await postForm(url: deviceURL, values: ["client_id": settings.clientID, "scope": scopes])
        let device = try JSONDecoder().decode(OutlookDeviceCode.self, from: data)
        onMessage(device.message)

        let deadline = Date().addingTimeInterval(TimeInterval(device.expiresIn))
        var interval = max(5, device.interval ?? 5)
        let tokenURL = URL(string: "https://login.microsoftonline.com/\(tenant)/oauth2/v2.0/token")!

        while Date() < deadline {
            try await Task.sleep(for: .seconds(interval))
            let (tokenData, status) = try await postFormWithStatus(url: tokenURL, values: [
                "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
                "client_id": settings.clientID,
                "device_code": device.deviceCode
            ])
            if status == 200 {
                try storeTokenResponse(tokenData)
                onMessage("Outlook 已连接")
                return
            }
            let error = (try? JSONSerialization.jsonObject(with: tokenData) as? [String: Any])?["error"] as? String
            if error == "authorization_pending" { continue }
            if error == "slow_down" { interval += 5; continue }
            throw ServiceError.message(error ?? "Microsoft 登录失败")
        }
        throw ServiceError.message("设备码已过期，请重试")
    }

    func fetchPaperMessages(settings: OutlookSettings) async throws -> [PaperCandidate] {
        let token = try await validAccessToken(settings: settings)
        var components = URLComponents(string: "https://graph.microsoft.com/v1.0/me/mailFolders/\(settings.folder)/messages")!
        components.queryItems = [
            URLQueryItem(name: "$top", value: "50"),
            URLQueryItem(name: "$orderby", value: "receivedDateTime desc"),
            URLQueryItem(name: "$select", value: "id,subject,from,receivedDateTime,bodyPreview,webLink")
        ]
        var request = URLRequest(url: components.url!, timeoutInterval: 15)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw ServiceError.message("Microsoft Graph 返回 \((response as? HTTPURLResponse)?.statusCode ?? 0)")
        }
        let decoded = try JSONDecoder().decode(GraphMessages.self, from: data)
        let terms = settings.searchQuery
            .replacingOccurrences(of: " OR ", with: " ", options: .caseInsensitive)
            .split(separator: " ")
            .map { $0.lowercased() }

        return decoded.value.compactMap { message in
            let haystack = "\(message.subject ?? "") \(message.bodyPreview ?? "")".lowercased()
            guard terms.isEmpty || terms.contains(where: haystack.contains) else { return nil }
            let received = message.receivedDateTime.flatMap { ISO8601DateFormatter().date(from: $0) } ?? Date()
            let doi = firstMatch(#"10\.\d{4,9}/[-._;()/:A-Z0-9]+"#, in: haystack, options: [.caseInsensitive])
            let arxiv = firstMatch(#"(?:arxiv[:/\s]*)(\d{4}\.\d{4,5})"#, in: haystack, group: 1, options: [.caseInsensitive])
            return PaperCandidate(
                id: message.id,
                title: message.subject ?? "未命名论文邮件",
                sender: message.from?.emailAddress?.name ?? message.from?.emailAddress?.address ?? "未知发件人",
                receivedAt: received,
                preview: message.bodyPreview ?? "",
                sourceURL: message.webLink ?? "",
                doi: doi,
                arxivID: arxiv
            )
        }
    }

    private func validAccessToken(settings: OutlookSettings) async throws -> String {
        let access = try KeychainService.get(accessKey)
        let expiry = (try KeychainService.get(expiryKey)).flatMap(TimeInterval.init).map(Date.init(timeIntervalSince1970:))
        if let access, let expiry, expiry > Date().addingTimeInterval(90) { return access }

        guard let refresh = try KeychainService.get(refreshKey) else {
            throw ServiceError.message("Outlook 尚未连接")
        }
        let tenant = settings.tenant.isEmpty ? "common" : settings.tenant
        let url = URL(string: "https://login.microsoftonline.com/\(tenant)/oauth2/v2.0/token")!
        let (data, status) = try await postFormWithStatus(url: url, values: [
            "client_id": settings.clientID,
            "grant_type": "refresh_token",
            "refresh_token": refresh,
            "scope": scopes
        ])
        guard status == 200 else { throw ServiceError.message("Outlook 登录已过期，请重新连接") }
        try storeTokenResponse(data)
        guard let refreshed = try KeychainService.get(accessKey) else { throw ServiceError.message("未收到访问令牌") }
        return refreshed
    }

    private func storeTokenResponse(_ data: Data) throws {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = json["access_token"] as? String else {
            throw ServiceError.message("Microsoft 令牌响应无效")
        }
        try KeychainService.set(access, for: accessKey)
        if let refresh = json["refresh_token"] as? String { try KeychainService.set(refresh, for: refreshKey) }
        let seconds = json["expires_in"] as? Double ?? 3_600
        try KeychainService.set(String(Date().addingTimeInterval(seconds).timeIntervalSince1970), for: expiryKey)
    }

    private func postForm(url: URL, values: [String: String]) async throws -> Data {
        let (data, status) = try await postFormWithStatus(url: url, values: values)
        guard status == 200 else { throw ServiceError.message("HTTP \(status)") }
        return data
    }

    private func postFormWithStatus(url: URL, values: [String: String]) async throws -> (Data, Int) {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = values
            .map { key, value in "\(formEncode(key))=\(formEncode(value))" }
            .sorted()
            .joined(separator: "&")
            .data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private func formEncode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? value
    }
}

private struct GraphMessages: Decodable {
    var value: [GraphMessage]
}

private struct GraphMessage: Decodable {
    var id: String
    var subject: String?
    var from: GraphRecipient?
    var receivedDateTime: String?
    var bodyPreview: String?
    var webLink: String?
}

private struct GraphRecipient: Decodable {
    var emailAddress: GraphEmailAddress?
}

private struct GraphEmailAddress: Decodable {
    var name: String?
    var address: String?
}

enum ServiceError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        if case .message(let message) = self { return message }
        return nil
    }
}

private func firstMatch(
    _ pattern: String,
    in text: String,
    group: Int = 0,
    options: NSRegularExpression.Options = []
) -> String? {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: options),
          let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
          match.numberOfRanges > group,
          let range = Range(match.range(at: group), in: text) else { return nil }
    return String(text[range])
}
