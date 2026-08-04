import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var model: AppModel
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: 3)

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                SectionHeader(
                    eyebrow: "Research command center",
                    title: greeting,
                    subtitle: "把实验室状态、论文、DDL 和下一步行动放在同一层桌面上。",
                    symbol: "sparkles"
                )
                LazyVGrid(columns: columns, spacing: 14) {
                    infrastructureCard
                    projectCard
                    deadlineCard
                    paperCard
                    calendarCard
                    codexCard
                }
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 18)
        }
        .scrollIndicators(.never)
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let key = hour < 12 ? "早上好，%@" : (hour < 18 ? "下午好，%@" : "晚上好，%@")
        return String(format: L(key), model.data.settings.organizationName)
    }

    private var infrastructureCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: "基础设施", symbol: "server.rack", trailing: String(format: L("%d 台"), model.data.servers.count))
                HStack(alignment: .firstTextBaseline) {
                    Text("\(model.serverHealth.values.filter { $0.state == .online }.count)")
                        .font(.system(size: 36, weight: .bold))
                    Text("在线").foregroundStyle(.secondary)
                    Spacer()
                    StatusDot(state: model.serverHealth.values.contains { $0.state == .offline } ? .offline : .online)
                }
                Text(model.data.repositories.isEmpty
                    ? L("还没有添加仓库")
                    : String(format: L("%d 个仓库 · %d 个有未提交修改"), model.data.repositories.count, dirtyRepos))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("查看服务器与仓库") { model.selectedSection = .infrastructure }
                    .buttonStyle(.link)
            }
        }
        .frame(minHeight: 225)
    }

    private var projectCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: "科研项目", symbol: "point.3.connected.trianglepath.dotted", tint: WorkbenchTheme.violet)
                let openTasks = model.data.projects.flatMap(\.tasks).filter { !$0.isDone }
                Text("\(openTasks.count)")
                    .font(.system(size: 36, weight: .bold))
                Text(String(
                    format: L("%d 项待办 · %d 个活跃项目"),
                    openTasks.count,
                    model.data.projects.filter { $0.stage == .active || $0.stage == .writing }.count
                ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ProgressView(value: averageProgress)
                    .tint(WorkbenchTheme.violet)
                Button("进入项目面板") { model.selectedSection = .research }.buttonStyle(.link)
            }
        }
        .frame(minHeight: 225)
    }

    private var deadlineCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: "下一场 CCF DDL", symbol: "hourglass", tint: WorkbenchTheme.amber)
                if let next = model.deadlines.first(where: { $0.deadline > Date() }) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(next.title).font(.system(size: 28, weight: .bold))
                        MetricPill(text: "CCF \(next.rank)", color: WorkbenchTheme.amber)
                    }
                    Text("\(L(next.deadlineLabel)) · \(next.deadline.workbenchShort)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ProgressView(value: min(1, 1 / max(1, Double(next.daysRemaining))))
                        .tint(WorkbenchTheme.amber)
                    Button("查看全部截止日期") { model.selectedSection = .deadlines }.buttonStyle(.link)
                } else {
                    EmptyState(symbol: "hourglass", title: "正在同步", message: "联网后自动读取 ccfddl 数据")
                }
            }
        }
        .frame(minHeight: 225)
    }

    private var paperCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: "论文收件箱", symbol: "doc.text.magnifyingglass", tint: WorkbenchTheme.cyan)
                Text("\(model.data.paperInbox.filter { !$0.isRead }.count)")
                    .font(.system(size: 36, weight: .bold))
                Text("篇待阅读 · 来自 Outlook 的论文邮件")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let latest = model.data.paperInbox.first {
                    Text(latest.title).font(.callout.weight(.medium)).lineLimit(2)
                } else {
                    Text("在设置中连接 Outlook 后自动提取 DOI、arXiv 与链接。")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Button("打开论文收件箱") { model.selectedSection = .papers }.buttonStyle(.link)
            }
        }
        .frame(minHeight: 225)
    }

    private var calendarCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: "近期日程", symbol: "calendar", tint: WorkbenchTheme.green, trailing: "14 天")
                if let event = model.agenda.first {
                    Text(event.startDate.formatted(.dateTime.day().month(.abbreviated).locale(.workbench)))
                        .font(.system(size: 31, weight: .bold))
                    Text(event.title).font(.headline).lineLimit(1)
                    Text("\(event.startDate.formatted(date: .omitted, time: .shortened)) · \(event.calendarName)")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    EmptyState(symbol: "calendar.badge.plus", title: "暂无日程", message: "授权系统日历后在这里聚合未来两周安排")
                }
                Button("查看日程") { model.selectedSection = .calendar }.buttonStyle(.link)
            }
        }
        .frame(minHeight: 225)
    }

    private var codexCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: "Codex 余量", symbol: "terminal", tint: WorkbenchTheme.blue)
                let used = model.codexUsage.usedPercent
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(used.map { String(format: "%.0f", 100 - $0) } ?? "—")
                        .font(.system(size: 36, weight: .bold))
                    Text("% 剩余").foregroundStyle(.secondary)
                }
                ProgressView(value: (used ?? 0) / 100)
                    .tint(WorkbenchTheme.blue)
                Text(codexDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .frame(minHeight: 225)
    }

    private var dirtyRepos: Int { model.repositoryStatus.values.filter { $0.changes > 0 }.count }
    private var averageProgress: Double {
        guard !model.data.projects.isEmpty else { return 0 }
        return model.data.projects.map(\.progress).reduce(0, +) / Double(model.data.projects.count)
    }
    private var codexDetail: String {
        guard let reset = model.codexUsage.resetsAt else { return "未找到本机 Codex 用量记录" }
        let plan = model.codexUsage.planType?.uppercased() ?? "CODEX"
        return String(format: L("%@ · %@重置"), plan, reset.formatted(.relative(presentation: .named)))
    }
}
