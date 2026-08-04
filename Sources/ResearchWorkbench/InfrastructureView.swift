import AppKit
import SwiftUI

struct InfrastructureView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingServer = false
    @State private var showingRepository = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                SectionHeader(
                    eyebrow: "Infrastructure",
                    title: "服务器与仓库",
                    subtitle: "轻量健康检测、本地工作区状态和远端仓库动态。",
                    symbol: "server.rack",
                    trailing: AnyView(HStack {
                        Button("添加服务器", systemImage: "plus") { showingServer = true }
                        Button("添加仓库", systemImage: "folder.badge.plus") { showingRepository = true }
                    })
                )
                serverSection
                repositorySection
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 18)
        }
        .scrollIndicators(.never)
        .sheet(isPresented: $showingServer) { AddServerSheet() }
        .sheet(isPresented: $showingRepository) { AddRepositorySheet() }
    }

    private var serverSection: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: "计算节点与服务", symbol: "network", trailing: "\(model.data.servers.count)")
                if model.data.servers.isEmpty {
                    EmptyState(symbol: "server.rack", title: "还没有服务器", message: "添加 HTTPS、SSH 或 TCP 端点，工作台会定时检查可达性。")
                } else {
                    ForEach(model.data.servers) { server in
                        serverRow(server)
                        if server.id != model.data.servers.last?.id { Divider().opacity(0.3) }
                    }
                }
            }
        }
    }

    private func serverRow(_ server: ServerEndpoint) -> some View {
        let health = model.serverHealth[server.id] ?? ServerHealth()
        return HStack(spacing: 12) {
            StatusDot(state: health.state)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(server.name).font(.headline)
                    MetricPill(text: server.kind.rawValue, color: WorkbenchTheme.cyan)
                }
                Text("\(server.host):\(server.port)\(server.kind == .http || server.kind == .https ? server.path : "")")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(health.latencyMS.map { "\($0) ms" } ?? "—")
                    .font(.callout.monospacedDigit().weight(.semibold))
                Text(L(health.detail)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Button(role: .destructive) {
                model.data.servers.removeAll { $0.id == server.id }
                model.serverHealth.removeValue(forKey: server.id)
            } label: { Image(systemName: "trash") }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
    }

    private var repositorySection: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(title: "代码仓库", symbol: "arrow.triangle.branch", tint: WorkbenchTheme.violet, trailing: "\(model.data.repositories.count)")
                if model.data.repositories.isEmpty {
                    EmptyState(symbol: "folder.badge.plus", title: "还没有仓库", message: "关联本地 Git 路径；填写 owner/repo 后还能读取公开 GitHub 状态。")
                } else {
                    ForEach(model.data.repositories) { repo in
                        repositoryRow(repo)
                        if repo.id != model.data.repositories.last?.id { Divider().opacity(0.3) }
                    }
                }
            }
        }
    }

    private func repositoryRow(_ repo: RepositoryBookmark) -> some View {
        let status = model.repositoryStatus[repo.id] ?? RepositoryStatus()
        return HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(WorkbenchTheme.violet.opacity(0.14)).frame(width: 38, height: 38)
                Image(systemName: "chevron.left.forwardslash.chevron.right").foregroundStyle(WorkbenchTheme.violet)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(repo.name).font(.headline)
                    MetricPill(text: status.branch, color: WorkbenchTheme.violet)
                }
                Text(L(status.lastCommit)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if status.changes > 0 { MetricPill(text: "\(status.changes) 未提交", color: WorkbenchTheme.amber) }
            if status.ahead > 0 { MetricPill(text: "↑ \(status.ahead)", color: WorkbenchTheme.green) }
            if status.behind > 0 { MetricPill(text: "↓ \(status.behind)", color: WorkbenchTheme.red) }
            if let issues = status.openIssues { MetricPill(text: "\(issues) issues", color: WorkbenchTheme.blue) }
            if !repo.workflowURL.isEmpty, let url = URL(string: repo.workflowURL) {
                Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "play.circle") }
                    .buttonStyle(.plain).help("打开 GitHub Workflow")
            }
            Button(role: .destructive) {
                model.data.repositories.removeAll { $0.id == repo.id }
                model.repositoryStatus.removeValue(forKey: repo.id)
            } label: { Image(systemName: "trash") }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
    }
}

private struct AddServerSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var host = ""
    @State private var port = 22
    @State private var kind: ServerKind = .ssh
    @State private var path = "/"
    @State private var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("添加服务器或服务").font(.title2.bold())
            Form {
                TextField("名称", text: $name)
                Picker("类型", selection: $kind) { ForEach(ServerKind.allCases) { Text($0.rawValue).tag($0) } }
                TextField("主机名 / IP", text: $host)
                TextField("端口", value: $port, format: .number)
                if kind == .http || kind == .https { TextField("健康检查路径", text: $path) }
                TextField("备注", text: $note)
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("添加") {
                    model.data.servers.append(ServerEndpoint(name: name, host: host, port: port, kind: kind, path: path, note: note))
                    dismiss()
                    Task { await model.refreshInfrastructure() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.isEmpty || host.isEmpty || port < 1)
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}

private struct AddRepositorySheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var localPath = ""
    @State private var githubSlug = ""
    @State private var workflowURL = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("关联代码仓库").font(.title2.bold())
            Form {
                TextField("显示名称", text: $name)
                HStack {
                    TextField("本地路径", text: $localPath)
                    Button("选择…") { chooseFolder() }
                }
                TextField("GitHub owner/repo（可选）", text: $githubSlug)
                TextField("Actions / Workflow URL（可选）", text: $workflowURL)
            }
            Text("本地 Git 检查不会执行 pull、push 或修改工作区。")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("添加") {
                    model.data.repositories.append(RepositoryBookmark(name: name, localPath: localPath, githubSlug: githubSlug, workflowURL: workflowURL))
                    dismiss()
                    Task { await model.refreshInfrastructure() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.isEmpty || (localPath.isEmpty && githubSlug.isEmpty))
            }
        }
        .padding(24)
        .frame(width: 520)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            localPath = url.path
            if name.isEmpty { name = url.lastPathComponent }
        }
    }
}
