import Foundation

enum WorkbenchSection: String, CaseIterable, Identifiable {
    case overview = "总览"
    case infrastructure = "基础设施"
    case research = "科研项目"
    case papers = "论文收件箱"
    case deadlines = "CCF DDL"
    case meetings = "组会纪要"
    case calendar = "日程"
    case vault = "密钥库"
    case settings = "设置"

    var id: String { rawValue }
    var localizedTitle: String { L(rawValue) }

    var symbol: String {
        switch self {
        case .overview: "rectangle.3.group"
        case .infrastructure: "server.rack"
        case .research: "point.3.connected.trianglepath.dotted"
        case .papers: "doc.text.magnifyingglass"
        case .deadlines: "hourglass.bottomhalf.filled"
        case .meetings: "waveform.and.mic"
        case .calendar: "calendar"
        case .vault: "key.fill"
        case .settings: "gearshape"
        }
    }
}

enum HealthState: String, Codable {
    case unknown, checking, online, degraded, offline
}

enum ServerKind: String, Codable, CaseIterable, Identifiable {
    case https = "HTTPS"
    case http = "HTTP"
    case ssh = "SSH"
    case tcp = "TCP"
    var id: String { rawValue }
}

struct ServerEndpoint: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var host: String
    var port: Int
    var kind: ServerKind
    var sshTarget: String?
    var path: String = "/"
    var note: String = ""

    var effectiveSSHTarget: String {
        let configured = sshTarget?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return configured.isEmpty ? name.trimmingCharacters(in: .whitespacesAndNewlines) : configured
    }
}

struct GPUUserUsageSnapshot: Equatable, Identifiable {
    var username: String
    var processCount: Int
    var memoryUsedMB: Int?

    var id: String { username }
}

struct GPUResourceSnapshot: Equatable, Identifiable {
    var index: Int
    var name: String
    var utilizationPercent: Double?
    var memoryUsedMB: Int?
    var memoryTotalMB: Int?
    var temperatureCelsius: Double?
    var powerWatts: Double?
    var users: [GPUUserUsageSnapshot] = []

    var id: Int { index }

    var memoryUsagePercent: Double? {
        guard let used = memoryUsedMB, let total = memoryTotalMB, total > 0 else { return nil }
        return Double(used) / Double(total) * 100
    }
}

struct ServerResourceMetrics: Equatable {
    var cpuUsagePercent: Double?
    var cpuLogicalCores: Int?
    var memoryUsedBytes: Int64?
    var memoryTotalBytes: Int64?
    var diskUsedBytes: Int64?
    var diskTotalBytes: Int64?
    var loadAverage: [Double] = []
    var gpus: [GPUResourceSnapshot] = []
    var gpuProcessCount: Int?
    var gpuTool: String?

    var cpuUsedCores: Double? {
        guard let usage = cpuUsagePercent, let cores = cpuLogicalCores, cores > 0 else { return nil }
        return usage / 100 * Double(cores)
    }

    var memoryUsagePercent: Double? {
        Self.percent(used: memoryUsedBytes, total: memoryTotalBytes)
    }

    var diskUsagePercent: Double? {
        Self.percent(used: diskUsedBytes, total: diskTotalBytes)
    }

    private static func percent(used: Int64?, total: Int64?) -> Double? {
        guard let used, let total, total > 0 else { return nil }
        return Double(used) / Double(total) * 100
    }
}

struct ServerHealth: Equatable {
    var state: HealthState = .unknown
    var latencyMS: Int?
    var checkedAt: Date?
    var detail: String = "等待检测"
    var metrics: ServerResourceMetrics?
}

struct RepositoryBookmark: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var localPath: String
    var githubSlug: String
    var workflowURL: String = ""
    var note: String = ""
}

struct RepositoryStatus: Equatable {
    var branch: String = "—"
    var changes: Int = 0
    var ahead: Int = 0
    var behind: Int = 0
    var lastCommit: String = "等待刷新"
    var remoteUpdatedAt: Date?
    var openIssues: Int?
    var error: String?
}

enum ProjectStage: String, Codable, CaseIterable, Identifiable {
    case idea = "构思"
    case active = "进行中"
    case writing = "写作"
    case submitted = "已投稿"
    case completed = "已完成"
    case paused = "暂停"
    var id: String { rawValue }
    var localizedTitle: String { L(rawValue) }
}

enum TaskPriority: String, Codable, CaseIterable, Identifiable {
    case high = "高"
    case medium = "中"
    case low = "低"
    var id: String { rawValue }
    var localizedTitle: String { L(rawValue) }
}

struct ResearchTask: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var isDone = false
    var dueDate: Date?
    var priority: TaskPriority = .medium
    var owner: String = ""
}

struct ResearchProject: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var summary: String = ""
    var stage: ProjectStage = .idea
    var progress: Double = 0
    var dueDate: Date?
    var members: [String] = []
    var tasks: [ResearchTask] = []
    var repositoryURL: String = ""
}

struct MeetingNote: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var date = Date()
    var attendees: String = ""
    var transcript: String = ""
    var summary: String = ""
    var actionItems: [String] = []
    var audioPath: String?
}

struct ConferenceDeadline: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var description: String
    var category: String
    var rank: String
    var year: Int
    var deadline: Date
    var deadlineLabel: String
    var timezone: String
    var website: String
    var place: String
    var isFavorite = false

    var daysRemaining: Int {
        max(0, Calendar.current.dateComponents([.day], from: Date(), to: deadline).day ?? 0)
    }
}

struct PaperCandidate: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var sender: String
    var receivedAt: Date
    var preview: String
    var sourceURL: String
    var doi: String?
    var arxivID: String?
    var isRead = false
}

struct VaultEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    var label: String
    var account: String
    var category: String
    var note: String = ""
    var updatedAt = Date()
}

struct CalendarAgendaItem: Identifiable, Hashable {
    var id: String
    var title: String
    var startDate: Date
    var endDate: Date
    var calendarName: String
    var colorHex: String
    var location: String?
}

struct CodexUsageSnapshot: Equatable {
    var usedPercent: Double?
    var resetsAt: Date?
    var windowMinutes: Int?
    var planType: String?
    var totalTokens: Int?
    var sourceDate: Date?

    static let empty = CodexUsageSnapshot()
}

struct OutlookSettings: Codable, Equatable {
    var clientID = ""
    var tenant = "common"
    var searchQuery = "paper OR arxiv OR doi"
    var folder = "inbox"
}

enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case simplifiedChinese = "zh-Hans"
    case english = "en"

    var id: String { rawValue }
    var displayName: String { self == .simplifiedChinese ? "简体中文" : "English" }

    static var systemDefault: AppLanguage {
        Locale.preferredLanguages.first?.lowercased().hasPrefix("zh") == true ? .simplifiedChinese : .english
    }
}

struct WorkbenchSettings: Codable, Equatable {
    var cardOpacity = 0.72
    var refreshInterval = 60.0
    var launchAtLogin = false
    var desktopLevel = false
    var language: AppLanguage = .systemDefault
    var organizationName = "Research Lab"
    var organizationTagline = "RESEARCH WORKBENCH"
    var ccfCategories = ["AI", "SC", "SE", "DB", "NW"]
    var ccfRanks = ["A", "B"]
    var outlook = OutlookSettings()
    var zoteroUserID = ""

    private enum CodingKeys: String, CodingKey {
        case cardOpacity, refreshInterval, launchAtLogin, desktopLevel, language
        case organizationName, organizationTagline, ccfCategories, ccfRanks, outlook, zoteroUserID
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        cardOpacity = try container.decodeIfPresent(Double.self, forKey: .cardOpacity) ?? 0.72
        refreshInterval = try container.decodeIfPresent(Double.self, forKey: .refreshInterval) ?? 60
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        desktopLevel = try container.decodeIfPresent(Bool.self, forKey: .desktopLevel) ?? false
        language = try container.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .systemDefault
        organizationName = try container.decodeIfPresent(String.self, forKey: .organizationName) ?? "Research Lab"
        organizationTagline = try container.decodeIfPresent(String.self, forKey: .organizationTagline) ?? "RESEARCH WORKBENCH"
        ccfCategories = try container.decodeIfPresent([String].self, forKey: .ccfCategories) ?? ["AI", "SC", "SE", "DB", "NW"]
        ccfRanks = try container.decodeIfPresent([String].self, forKey: .ccfRanks) ?? ["A", "B"]
        outlook = try container.decodeIfPresent(OutlookSettings.self, forKey: .outlook) ?? OutlookSettings()
        zoteroUserID = try container.decodeIfPresent(String.self, forKey: .zoteroUserID) ?? ""
    }
}

struct WorkbenchData: Codable {
    var servers: [ServerEndpoint] = []
    var repositories: [RepositoryBookmark] = []
    var projects: [ResearchProject] = []
    var meetings: [MeetingNote] = []
    var vaultEntries: [VaultEntry] = []
    var paperInbox: [PaperCandidate] = []
    var favoriteDeadlineIDs: Set<String> = []
    var settings = WorkbenchSettings()
}
