import AppKit
import Combine
import Foundation

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var selectedSection: WorkbenchSection = .overview
    @Published var data: WorkbenchData {
        didSet { scheduleSave() }
    }
    @Published var serverHealth: [UUID: ServerHealth] = [:]
    @Published var repositoryStatus: [UUID: RepositoryStatus] = [:]
    @Published var deadlines: [ConferenceDeadline] = []
    @Published var agenda: [CalendarAgendaItem] = []
    @Published var codexUsage: CodexUsageSnapshot = .empty
    @Published var isRefreshing = false
    @Published var isInteractionLocked = false
    @Published var toastMessage: String?
    @Published var outlookDeviceMessage: String?

    private let persistenceURL: URL
    private var saveTask: Task<Void, Never>?
    private var refreshTimer: Timer?

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ResearchWorkbench", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        persistenceURL = base.appendingPathComponent("workbench.json")

        if let raw = try? Data(contentsOf: persistenceURL),
           var decoded = try? JSONDecoder.workbench.decode(WorkbenchData.self, from: raw) {
            let didMigrate = Self.migrateLegacyGenericDefaults(in: &decoded)
            data = decoded
            if didMigrate,
               let encoded = try? JSONEncoder.workbench.encode(decoded) {
                try? encoded.write(to: persistenceURL, options: .atomic)
            }
        } else {
            let english = AppLanguage.systemDefault == .english
            data = WorkbenchData(
                projects: [
                    ResearchProject(
                        title: "Research Workbench",
                        summary: english
                            ? "Start in Settings by naming your team and connecting servers, repositories, Outlook, and Calendar."
                            : "从设置开始配置团队名称、服务器、仓库、Outlook 与研究日程。",
                        stage: .active,
                        progress: 0.15,
                        tasks: [
                            ResearchTask(title: english ? "Configure the first server" : "配置第一台服务器", priority: .high),
                            ResearchTask(title: english ? "Add a paper repository" : "添加论文仓库", priority: .medium),
                            ResearchTask(title: english ? "Connect Outlook paper email" : "连接 Outlook 论文邮件", priority: .medium)
                        ]
                    )
                ]
            )
        }
        startRefreshTimer()
    }

    /// Earlier generic builds shipped one branded onboarding project. Migrate
    /// only that exact starter card so genuine user-created lab projects remain
    /// untouched.
    @discardableResult
    static func migrateLegacyGenericDefaults(in data: inout WorkbenchData) -> Bool {
        let legacyTitles: Set<String> = [
            "kai lab 科研工作台",
            "kai lab research workbench",
            "kai lab workbench"
        ]
        let starterTasks: Set<Set<String>> = [
            ["配置第一台服务器", "添加论文仓库", "连接 Outlook 论文邮件"],
            ["Configure the first server", "Add a paper repository", "Connect Outlook paper email"]
        ]
        var didMigrate = false

        for index in data.projects.indices {
            let project = data.projects[index]
            let normalizedTitle = project.title
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let looksLikeStarterProject = project.stage == .active
                && abs(project.progress - 0.15) < 0.000_1
                && project.repositoryURL.isEmpty
                && project.members.isEmpty
                && starterTasks.contains(Set(project.tasks.map(\.title)))

            guard legacyTitles.contains(normalizedTitle), looksLikeStarterProject else { continue }
            data.projects[index].title = "Research Workbench"
            data.projects[index].summary = data.settings.language == .english
                ? "Start in Settings by naming your team and connecting servers, repositories, Outlook, and Calendar."
                : "从设置开始配置团队名称、服务器、仓库、Outlook 与研究日程。"
            didMigrate = true
        }
        return didMigrate
    }

    func startRefreshTimer() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: max(30, data.settings.refreshInterval), repeats: true) { _ in
            Task { @MainActor in await self.refreshAll() }
        }
    }

    func refreshAll() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        async let infra: Void = refreshInfrastructure()
        async let ddl: Void = refreshDeadlines()
        async let cal: Void = refreshCalendar()
        async let codex: Void = refreshCodexUsage()
        _ = await (infra, ddl, cal, codex)
    }

    func refreshInfrastructure() async {
        let servers = data.servers
        await withTaskGroup(of: (UUID, ServerHealth).self) { group in
            for server in servers {
                serverHealth[server.id] = ServerHealth(state: .checking, detail: "检测中…")
                group.addTask { (server.id, await ServerMonitor.check(server)) }
            }
            for await (id, health) in group { serverHealth[id] = health }
        }

        let repos = data.repositories
        await withTaskGroup(of: (UUID, RepositoryStatus).self) { group in
            for repo in repos {
                group.addTask { (repo.id, await RepositoryMonitor.status(for: repo)) }
            }
            for await (id, status) in group { repositoryStatus[id] = status }
        }
    }

    func refreshDeadlines() async {
        do {
            var fetched = try await DeadlineService.fetchUpcoming(
                categories: Set(data.settings.ccfCategories),
                ranks: Set(data.settings.ccfRanks)
            )
            for index in fetched.indices {
                fetched[index].isFavorite = data.favoriteDeadlineIDs.contains(fetched[index].id)
            }
            deadlines = fetched
        } catch {
            showToast("CCF DDL 更新失败：\(error.localizedDescription)")
        }
    }

    func refreshCalendar() async {
        do { agenda = try await CalendarService.shared.fetchUpcoming(days: 14) }
        catch { agenda = [] }
    }

    func refreshCodexUsage() async {
        codexUsage = await CodexUsageService.readLatest()
    }

    func refreshPaperInbox() async {
        do {
            let messages = try await OutlookService.shared.fetchPaperMessages(settings: data.settings.outlook)
            var known = Dictionary(uniqueKeysWithValues: data.paperInbox.map { ($0.id, $0) })
            for message in messages {
                var item = message
                item.isRead = known[item.id]?.isRead ?? false
                known[item.id] = item
            }
            data.paperInbox = known.values.sorted { $0.receivedAt > $1.receivedAt }
        } catch {
            showToast("Outlook 同步失败：\(error.localizedDescription)")
        }
    }

    func toggleDeadlineFavorite(_ deadline: ConferenceDeadline) {
        if data.favoriteDeadlineIDs.contains(deadline.id) {
            data.favoriteDeadlineIDs.remove(deadline.id)
        } else {
            data.favoriteDeadlineIDs.insert(deadline.id)
        }
        if let index = deadlines.firstIndex(where: { $0.id == deadline.id }) {
            deadlines[index].isFavorite.toggle()
        }
    }

    func showToast(_ message: String) {
        let localizedMessage = L(message)
        toastMessage = localizedMessage
        Task {
            try? await Task.sleep(for: .seconds(3))
            if toastMessage == localizedMessage { toastMessage = nil }
        }
    }

    func persistNow() {
        saveTask?.cancel()
        do {
            let encoded = try JSONEncoder.workbench.encode(data)
            try encoded.write(to: persistenceURL, options: .atomic)
        } catch {
            toastMessage = "本地保存失败：\(error.localizedDescription)"
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            persistNow()
        }
    }
}

extension JSONEncoder {
    static var workbench: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

extension JSONDecoder {
    static var workbench: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
