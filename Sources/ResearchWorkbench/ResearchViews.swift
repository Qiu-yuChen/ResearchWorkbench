import AppKit
import SwiftUI

struct ProjectsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingNewProject = false
    @State private var expandedProject: UUID?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                SectionHeader(
                    eyebrow: "Research pipeline",
                    title: "科研项目",
                    subtitle: "从选题、实验、写作到投稿，把进度和责任人留在一个视图。",
                    symbol: "point.3.connected.trianglepath.dotted",
                    trailing: AnyView(Button("新建项目", systemImage: "plus") { showingNewProject = true })
                )
                if model.data.projects.isEmpty {
                    GlassCard { EmptyState(symbol: "square.stack.3d.up", title: "还没有项目", message: "新建一个研究项目，拆分里程碑与行动项。") }
                } else {
                    ForEach(Array(model.data.projects.enumerated()), id: \.element.id) { index, project in
                        projectCard(project, index: index)
                    }
                }
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 18)
        }
        .scrollIndicators(.never)
        .sheet(isPresented: $showingNewProject) { NewProjectSheet() }
    }

    private func projectCard(_ project: ResearchProject, index: Int) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(project.title).font(.title3.bold())
                            MetricPill(text: project.stage.localizedTitle, color: stageColor(project.stage))
                        }
                        Text(project.summary.isEmpty ? "暂无项目说明" : project.summary)
                            .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer()
                    if let due = project.dueDate {
                        VStack(alignment: .trailing) {
                            Text("目标日期").font(.caption2).foregroundStyle(.secondary)
                            Text(due.workbenchShort).font(.caption.weight(.semibold))
                        }
                    }
                    Menu {
                        Button("添加任务") { addTask(to: index) }
                        Divider()
                        Button("删除项目", role: .destructive) { model.data.projects.remove(at: index) }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton)
                }
                HStack {
                    ProgressView(value: project.progress)
                        .tint(stageColor(project.stage))
                    Text(project.progress, format: .percent.precision(.fractionLength(0)))
                        .font(.caption.monospacedDigit())
                }
                HStack(spacing: 8) {
                    MetricPill(text: "\(project.tasks.filter { $0.isDone }.count)/\(project.tasks.count) 任务", color: WorkbenchTheme.blue)
                    if !project.members.isEmpty { MetricPill(text: project.members.joined(separator: " · "), color: WorkbenchTheme.cyan) }
                    Spacer()
                    Button(expandedProject == project.id ? "收起" : "查看任务") {
                        expandedProject = expandedProject == project.id ? nil : project.id
                    }
                    .buttonStyle(.link)
                }
                if expandedProject == project.id {
                    Divider().opacity(0.35)
                    if project.tasks.isEmpty {
                        Text("暂无任务").font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(project.tasks.enumerated()), id: \.element.id) { taskIndex, task in
                            HStack {
                                Button {
                                    model.data.projects[index].tasks[taskIndex].isDone.toggle()
                                    updateProgress(projectIndex: index)
                                } label: {
                                    Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(task.isDone ? WorkbenchTheme.green : .secondary)
                                }
                                .buttonStyle(.plain)
                                Text(task.title)
                                    .strikethrough(task.isDone)
                                    .foregroundStyle(task.isDone ? .secondary : .primary)
                                Spacer()
                                MetricPill(text: task.priority.localizedTitle, color: priorityColor(task.priority))
                                if !task.owner.isEmpty { Text(task.owner).font(.caption).foregroundStyle(.secondary) }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
        }
    }

    private func addTask(to index: Int) {
        model.data.projects[index].tasks.append(ResearchTask(title: "新任务", priority: .medium))
        expandedProject = model.data.projects[index].id
        updateProgress(projectIndex: index)
    }

    private func updateProgress(projectIndex: Int) {
        let tasks = model.data.projects[projectIndex].tasks
        model.data.projects[projectIndex].progress = tasks.isEmpty ? 0 : Double(tasks.filter(\.isDone).count) / Double(tasks.count)
    }

    private func stageColor(_ stage: ProjectStage) -> Color {
        switch stage {
        case .idea: WorkbenchTheme.cyan
        case .active: WorkbenchTheme.blue
        case .writing: WorkbenchTheme.violet
        case .submitted: WorkbenchTheme.amber
        case .completed: WorkbenchTheme.green
        case .paused: .secondary
        }
    }

    private func priorityColor(_ priority: TaskPriority) -> Color {
        switch priority { case .high: WorkbenchTheme.red; case .medium: WorkbenchTheme.amber; case .low: WorkbenchTheme.green }
    }
}

private struct NewProjectSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var summary = ""
    @State private var stage: ProjectStage = .idea
    @State private var members = ""
    @State private var hasDeadline = false
    @State private var dueDate = Date().addingTimeInterval(30 * 86_400)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("新建科研项目").font(.title2.bold())
            Form {
                TextField("项目名称", text: $title)
                TextField("一句话目标", text: $summary, axis: .vertical)
                Picker("阶段", selection: $stage) { ForEach(ProjectStage.allCases) { Text($0.localizedTitle).tag($0) } }
                TextField("成员（逗号分隔）", text: $members)
                Toggle("设置目标日期", isOn: $hasDeadline)
                if hasDeadline { DatePicker("日期", selection: $dueDate, displayedComponents: .date) }
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("创建") {
                    let people = members.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    model.data.projects.append(ResearchProject(title: title, summary: summary, stage: stage, dueDate: hasDeadline ? dueDate : nil, members: people))
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(title.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 500)
    }
}

struct DeadlinesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var search = ""
    @State private var favoritesOnly = false

    private var filtered: [ConferenceDeadline] {
        model.deadlines.filter {
            (!favoritesOnly || $0.isFavorite) &&
            (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.description.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            SectionHeader(
                eyebrow: "Conference radar",
                title: "CCF 截止日期",
                subtitle: "来自 ccfddl 开源数据；收藏、倒计时并一键写入系统日历。",
                symbol: "hourglass.bottomhalf.filled",
                trailing: AnyView(HStack {
                    TextField("搜索会议", text: $search).textFieldStyle(.roundedBorder).frame(width: 180)
                    Toggle("仅收藏", isOn: $favoritesOnly).toggleStyle(.checkbox)
                })
            )
            GlassCard(padding: 12) {
                if filtered.isEmpty {
                    EmptyState(symbol: "hourglass", title: "没有匹配的 DDL", message: "检查网络或在设置中调整 CCF 类别和等级。")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(filtered) { deadline in
                                deadlineRow(deadline)
                                Divider().opacity(0.25)
                            }
                        }
                    }
                    .scrollIndicators(.never)
                }
            }
        }
        .padding(.horizontal, 2)
    }

    private func deadlineRow(_ item: ConferenceDeadline) -> some View {
        HStack(spacing: 13) {
            VStack(spacing: 1) {
                Text("\(item.daysRemaining)").font(.system(size: 25, weight: .bold).monospacedDigit())
                Text("天").font(.caption2).foregroundStyle(.secondary)
            }
            .frame(width: 48, height: 48)
            .background((item.daysRemaining < 14 ? WorkbenchTheme.red : WorkbenchTheme.blue).opacity(0.13), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("\(item.title) \(item.year)").font(.headline)
                    MetricPill(text: "CCF \(item.rank)", color: item.rank == "A" ? WorkbenchTheme.amber : WorkbenchTheme.cyan)
                    MetricPill(text: item.category, color: WorkbenchTheme.violet)
                    MetricPill(text: L(item.deadlineLabel), color: WorkbenchTheme.green)
                }
                Text(item.description).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Text("\(item.deadline.workbenchShort) · \(item.timezone)\(item.place.isEmpty ? "" : " · \(item.place)")")
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button {
                model.toggleDeadlineFavorite(item)
            } label: {
                Image(systemName: item.isFavorite ? "star.fill" : "star")
                    .foregroundStyle(item.isFavorite ? WorkbenchTheme.amber : .secondary)
            }
            .buttonStyle(.plain)
            Button {
                Task {
                    do {
                        try await CalendarService.shared.addEvent(
                            title: "[DDL] \(item.title) \(item.year) \(item.deadlineLabel)",
                            start: item.deadline.addingTimeInterval(-3_600),
                            end: item.deadline,
                            notes: item.website
                        )
                        model.showToast("已添加到系统日历")
                        await model.refreshCalendar()
                    } catch { model.showToast(error.localizedDescription) }
                }
            } label: { Image(systemName: "calendar.badge.plus") }
            .buttonStyle(.plain).help("添加到日历")
            if let url = URL(string: item.website), !item.website.isEmpty {
                Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "arrow.up.right.square") }
                    .buttonStyle(.plain).help("打开官网")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 10)
    }
}
