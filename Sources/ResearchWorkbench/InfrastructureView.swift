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
                    subtitle: "SSH 资源监控、本地工作区状态和远端仓库动态。",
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
                    EmptyState(symbol: "server.rack", title: "还没有服务器", message: "添加 HTTPS、SSH 或 TCP 端点；SSH 节点会自动读取 GPU 和系统资源。")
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
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 12) {
                StatusDot(state: health.state)
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(server.name).font(.headline)
                        MetricPill(text: server.kind.rawValue, color: WorkbenchTheme.cyan)
                    }
                    Text("\(server.host):\(server.port)\(server.kind == .http || server.kind == .https ? server.path : "")")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    if server.kind == .ssh {
                        Text("SSH · \(server.effectiveSSHTarget)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.tertiary)
                    }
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

            if let metrics = health.metrics {
                resourceSummary(metrics)
                ForEach(metrics.gpus) { gpu in
                    gpuRow(gpu)
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func resourceSummary(_ metrics: ServerResourceMetrics) -> some View {
        HStack(spacing: 7) {
            if let cpu = metrics.cpuUsagePercent {
                MetricPill(text: cpuSummary(cpu, metrics: metrics), color: usageColor(cpu))
            }
            if let memory = metrics.memoryUsagePercent,
               let used = metrics.memoryUsedBytes,
               let total = metrics.memoryTotalBytes {
                let text = String(
                    format: L("内存 %.0f%% · %@ / %@"),
                    memory,
                    formatBytes(used),
                    formatBytes(total)
                )
                MetricPill(text: text, color: usageColor(memory))
            }
            if let disk = metrics.diskUsagePercent,
               let used = metrics.diskUsedBytes,
               let total = metrics.diskTotalBytes {
                let text = String(
                    format: L("硬盘 %.0f%% · %@ / %@"),
                    disk,
                    formatBytes(used),
                    formatBytes(total)
                )
                MetricPill(text: text, color: usageColor(disk))
            }
            if let load = metrics.loadAverage.first {
                MetricPill(text: String(format: "Load %.2f", load), color: WorkbenchTheme.violet)
            }
            if let processCount = metrics.gpuProcessCount, processCount > 0 {
                MetricPill(text: String(format: L("%d 个 GPU 进程"), processCount), color: WorkbenchTheme.blue)
            }
            Spacer()
            if let tool = metrics.gpuTool {
                Text(tool).font(.caption2.monospaced()).foregroundStyle(.tertiary)
            }
        }
    }

    private func gpuRow(_ gpu: GPUResourceSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Image(systemName: "memorychip")
                    .foregroundStyle(WorkbenchTheme.green)
                Text("GPU \(gpu.index)").font(.caption.weight(.bold)).monospacedDigit()
                Text(gpu.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                if let utilization = gpu.utilizationPercent {
                    MetricPill(text: String(format: "%@ %.0f%%", L("占用"), utilization), color: usageColor(utilization))
                }
                if let used = gpu.memoryUsedMB, let total = gpu.memoryTotalMB {
                    let memory = String(format: "%@ %.1f / %.1f GB", L("显存"), Double(used) / 1024, Double(total) / 1024)
                    MetricPill(text: memory, color: usageColor(gpu.memoryUsagePercent ?? 0))
                }
                if let temperature = gpu.temperatureCelsius {
                    MetricPill(text: String(format: "%.0f℃", temperature), color: temperature >= 80 ? WorkbenchTheme.red : WorkbenchTheme.amber)
                }
                if let power = gpu.powerWatts {
                    MetricPill(text: String(format: "%.0f W", power), color: WorkbenchTheme.cyan)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(L("使用者"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(gpu.users.isEmpty ? L("无活动 GPU 进程") : gpu.users.map(userSummary).joined(separator: "  ·  "))
                    .font(.caption2.monospaced())
                    .foregroundStyle(gpu.users.isEmpty ? .tertiary : .secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 22)
        }
        .padding(.leading, 20)
    }

    private func userSummary(_ user: GPUUserUsageSnapshot) -> String {
        let processText = String(format: L("%d 个进程"), user.processCount)
        guard let memory = user.memoryUsedMB else { return "\(user.username) · \(processText)" }
        return "\(user.username) · \(processText) · \(formatGPUMemory(memory))"
    }

    private func cpuSummary(_ usage: Double, metrics: ServerResourceMetrics) -> String {
        guard let usedCores = metrics.cpuUsedCores, let totalCores = metrics.cpuLogicalCores else {
            return String(format: "CPU %.0f%%", usage)
        }
        return String(format: L("CPU %.0f%% · %.1f / %d 核"), usage, usedCores, totalCores)
    }

    private func formatGPUMemory(_ megabytes: Int) -> String {
        String(format: "%.1f GB", Double(megabytes) / 1024)
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .binary)
    }

    private func usageColor(_ percent: Double) -> Color {
        if percent >= 90 { return WorkbenchTheme.red }
        if percent >= 75 { return WorkbenchTheme.amber }
        return WorkbenchTheme.green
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
    @State private var sshTarget = ""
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
                if kind == .ssh {
                    TextField("SSH 目标（别名或 user@host）", text: $sshTarget)
                    Text(L("留空时使用服务器名称；推荐填写 ~/.ssh/config 中的 Host 别名。"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if kind == .http || kind == .https { TextField("健康检查路径", text: $path) }
                TextField("备注", text: $note)
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("添加") {
                    let target = sshTarget.trimmingCharacters(in: .whitespacesAndNewlines)
                    model.data.servers.append(ServerEndpoint(
                        name: name,
                        host: host,
                        port: port,
                        kind: kind,
                        sshTarget: target.isEmpty ? nil : target,
                        path: path,
                        note: note
                    ))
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
