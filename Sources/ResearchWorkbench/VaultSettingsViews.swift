import AppKit
import SwiftUI

struct VaultView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingAdd = false
    @State private var revealed: [UUID: String] = [:]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                SectionHeader(
                    eyebrow: "Local secure storage",
                    title: "密码与 API Key",
                    subtitle: "密钥值保存在 macOS Keychain；工作台数据文件只保存名称与用途。",
                    symbol: "key.fill",
                    trailing: AnyView(Button("保存新密钥", systemImage: "plus") { showingAdd = true })
                )
                GlassCard {
                    if model.data.vaultEntries.isEmpty {
                        EmptyState(symbol: "lock.shield", title: "Keychain 中暂无条目", message: "适合保存 GitHub PAT、服务器密码和实验 API Key。")
                    } else {
                        VStack(spacing: 0) {
                            ForEach(model.data.vaultEntries) { entry in
                                vaultRow(entry)
                                Divider().opacity(0.25)
                            }
                        }
                    }
                }
                GlassCard {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "checkmark.shield.fill").font(.title2).foregroundStyle(WorkbenchTheme.green)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("安全边界").font(.headline)
                            Text("密钥不会出现在 workbench.json、日志或界面快照中。复制后 60 秒会尝试清空剪贴板；删除条目会同时删除对应 Keychain 数据。")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 18)
        }
        .scrollIndicators(.never)
        .sheet(isPresented: $showingAdd) { AddVaultEntrySheet() }
    }

    private func vaultRow(_ entry: VaultEntry) -> some View {
        HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 11).fill(WorkbenchTheme.amber.opacity(0.14)).frame(width: 42, height: 42)
                Image(systemName: "key.horizontal.fill").foregroundStyle(WorkbenchTheme.amber)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(entry.label).font(.headline)
                    MetricPill(text: entry.category, color: WorkbenchTheme.amber)
                }
                Text(entry.account.isEmpty ? "未填写账号" : entry.account).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(revealed[entry.id] ?? "••••••••••••")
                .font(.callout.monospaced())
                .lineLimit(1)
                .frame(maxWidth: 220, alignment: .trailing)
                .textSelection(.enabled)
            Button {
                reveal(entry)
            } label: { Image(systemName: revealed[entry.id] == nil ? "eye" : "eye.slash") }
            .buttonStyle(.plain).help("临时显示")
            Button {
                copy(entry)
            } label: { Image(systemName: "doc.on.doc") }
            .buttonStyle(.plain).help("复制，60 秒后清空")
            Button(role: .destructive) {
                do {
                    try KeychainService.delete(KeychainService.secretKey(for: entry))
                    revealed.removeValue(forKey: entry.id)
                    model.data.vaultEntries.removeAll { $0.id == entry.id }
                } catch { model.showToast(error.localizedDescription) }
            } label: { Image(systemName: "trash") }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 9)
    }

    private func reveal(_ entry: VaultEntry) {
        if revealed[entry.id] != nil {
            revealed.removeValue(forKey: entry.id)
            return
        }
        do {
            revealed[entry.id] = try KeychainService.get(KeychainService.secretKey(for: entry)) ?? ""
            Task {
                try? await Task.sleep(for: .seconds(30))
                revealed.removeValue(forKey: entry.id)
            }
        } catch { model.showToast(error.localizedDescription) }
    }

    private func copy(_ entry: VaultEntry) {
        do {
            guard let secret = try KeychainService.get(KeychainService.secretKey(for: entry)) else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(secret, forType: .string)
            model.showToast("已复制，60 秒后清空剪贴板")
            Task {
                try? await Task.sleep(for: .seconds(60))
                if NSPasteboard.general.string(forType: .string) == secret { NSPasteboard.general.clearContents() }
            }
        } catch { model.showToast(error.localizedDescription) }
    }
}

private struct AddVaultEntrySheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var label = ""
    @State private var account = ""
    @State private var category = "API Key"
    @State private var secret = ""
    @State private var note = ""

    private let categories = ["API Key", "服务器", "GitHub", "数据库", "邮箱", "其他"]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("保存到 macOS Keychain").font(.title2.bold())
            Form {
                TextField("名称", text: $label)
                TextField("账号 / 标识", text: $account)
                Picker("类别", selection: $category) { ForEach(categories, id: \.self) { Text(L($0)) } }
                SecureField("密码 / API Key", text: $secret)
                TextField("备注", text: $note)
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("安全保存") {
                    let entry = VaultEntry(label: label, account: account, category: category, note: note)
                    do {
                        try KeychainService.set(secret, for: KeychainService.secretKey(for: entry))
                        model.data.vaultEntries.append(entry)
                        dismiss()
                    } catch { model.showToast(error.localizedDescription) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(label.isEmpty || secret.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 480)
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var outlookConnected = false
    @State private var isConnectingOutlook = false
    @State private var zoteroKey = ""
    @State private var showZoteroKey = false
    @State private var appliedLanguage: AppLanguage = .simplifiedChinese

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                SectionHeader(
                    eyebrow: "Configuration",
                    title: "工作台设置",
                    subtitle: "连接外部服务，调整桌面呈现和研究关注范围。",
                    symbol: "gearshape"
                )
                identityCard
                appearanceCard
                ccfCard
                outlookCard
                zoteroCard
                privacyCard
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 18)
        }
        .scrollIndicators(.never)
        .task {
            outlookConnected = await OutlookService.shared.isConnected()
            zoteroKey = (try? KeychainService.get("integration.zotero-api-key")) ?? ""
            appliedLanguage = AppLanguage(rawValue: Bundle.main.preferredLocalizations.first ?? "zh-Hans") ?? .simplifiedChinese
        }
    }

    private var identityCard: some View {
        GlassCard {
            HStack(alignment: .top, spacing: 18) {
                ProductIconView(size: 72)
                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(title: "工作区与语言", symbol: "character.bubble", tint: WorkbenchTheme.violet)
                    HStack {
                        TextField("实验室 / 团队名称", text: $model.data.settings.organizationName).workbenchTextField()
                        TextField("顶部标语", text: $model.data.settings.organizationTagline).workbenchTextField()
                    }
                    HStack {
                        Text("界面语言").font(.callout.weight(.medium))
                        Picker("界面语言", selection: $model.data.settings.language) {
                            ForEach(AppLanguage.allCases) { language in
                                Text(language.displayName).tag(language)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 150)
                        Button("应用语言并重新启动") {
                            model.persistNow()
                            LanguageController.applyAndRelaunch(model.data.settings.language)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.data.settings.language == appliedLanguage)
                        Spacer()
                        Text("语言切换需要重新启动应用")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var appearanceCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(title: "桌面呈现", symbol: "macwindow", tint: WorkbenchTheme.cyan)
                LabeledContent("卡片透明度") {
                    HStack {
                        Slider(value: $model.data.settings.cardOpacity, in: 0.35...0.96)
                        Text(model.data.settings.cardOpacity, format: .percent.precision(.fractionLength(0)))
                            .font(.caption.monospacedDigit()).frame(width: 40)
                    }.frame(width: 260)
                }
                LabeledContent("自动刷新") {
                    Picker("", selection: $model.data.settings.refreshInterval) {
                        Text("30 秒").tag(30.0)
                        Text("1 分钟").tag(60.0)
                        Text("5 分钟").tag(300.0)
                        Text("15 分钟").tag(900.0)
                    }
                    .labelsHidden().frame(width: 130)
                }
                Text("点击窗口顶部的“固定到桌面”会同时固定层级并锁定位置与尺寸。需要返回编辑时，请点击 Dock 中的应用图标。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onChange(of: model.data.settings.refreshInterval) { _, _ in model.startRefreshTimer() }
    }

    private var ccfCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 13) {
                CardTitle(title: "CCF DDL 关注范围", symbol: "hourglass", tint: WorkbenchTheme.amber)
                Text("研究方向").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                FlowLayout(spacing: 8) {
                    ForEach(["AI", "SC", "SE", "DB", "NW", "DS", "CT", "CG", "HI", "MX"], id: \.self) { category in
                        toggleChip(category, values: $model.data.settings.ccfCategories)
                    }
                }
                Text("会议等级").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                HStack { ForEach(["A", "B", "C", "N"], id: \.self) { rank in toggleChip("CCF \(rank)", value: rank, values: $model.data.settings.ccfRanks) } }
                Button("立即更新 DDL") { Task { await model.refreshDeadlines() } }.buttonStyle(.link)
            }
        }
    }

    private var outlookCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 13) {
                CardTitle(title: "Outlook 论文邮件", symbol: "envelope", tint: WorkbenchTheme.blue, trailing: L(outlookConnected ? "已连接" : "未连接"))
                TextField("Microsoft Entra Client ID", text: $model.data.settings.outlook.clientID).workbenchTextField()
                HStack {
                    TextField("Tenant（默认 common）", text: $model.data.settings.outlook.tenant).workbenchTextField()
                    TextField("本地筛选词", text: $model.data.settings.outlook.searchQuery).workbenchTextField()
                }
                if let message = model.outlookDeviceMessage {
                    Text(message).font(.caption).foregroundStyle(WorkbenchTheme.cyan).textSelection(.enabled)
                    Button("打开 Microsoft 设备登录页") {
                        NSWorkspace.shared.open(URL(string: "https://microsoft.com/devicelogin")!)
                    }.buttonStyle(.link)
                }
                HStack {
                    if outlookConnected {
                        Button("断开连接", role: .destructive) {
                            Task {
                                await OutlookService.shared.disconnect()
                                outlookConnected = false
                                model.outlookDeviceMessage = nil
                            }
                        }
                    } else {
                        Button(L(isConnectingOutlook ? "等待授权…" : "使用设备码连接")) { connectOutlook() }
                            .buttonStyle(.borderedProminent)
                            .disabled(isConnectingOutlook || model.data.settings.outlook.clientID.isEmpty)
                    }
                    Spacer()
                    Text("权限：Mail.Read · User.Read · offline_access")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Text("需要在 Microsoft Entra 注册“移动和桌面应用”，启用公共客户端流。访问令牌与刷新令牌只保存于 Keychain。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var zoteroCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 13) {
                CardTitle(title: "Zotero 推送", symbol: "tray.and.arrow.down", tint: WorkbenchTheme.red)
                TextField("Zotero User ID", text: $model.data.settings.zoteroUserID).workbenchTextField()
                HStack {
                    Group {
                        if showZoteroKey { TextField("Zotero API Key", text: $zoteroKey) }
                        else { SecureField("Zotero API Key", text: $zoteroKey) }
                    }.workbenchTextField()
                    Button { showZoteroKey.toggle() } label: { Image(systemName: showZoteroKey ? "eye.slash" : "eye") }
                    Button("保存到 Keychain") {
                        do {
                            try KeychainService.set(zoteroKey, for: "integration.zotero-api-key")
                            model.showToast("Zotero API Key 已保存")
                        } catch { model.showToast(error.localizedDescription) }
                    }
                    .disabled(zoteroKey.isEmpty)
                }
                Text("论文收件箱中的条目可以直接创建为 Zotero journalArticle；DOI、邮件链接和摘要预览会一并写入。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var privacyCard: some View {
        GlassCard {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "hand.raised.fill").font(.title2).foregroundStyle(WorkbenchTheme.green)
                VStack(alignment: .leading, spacing: 5) {
                    Text("本地优先").font(.headline)
                    Text("项目、纪要、书签与邮件摘要保存在 ~/Library/Application Support/ResearchWorkbench。密钥在系统 Keychain。服务器检测只发起你配置的健康检查；Git 状态读取不修改仓库。Codex 卡片只扫描 ~/.codex/sessions 中的 token_count 事件。")
                        .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
        }
    }

    private func toggleChip(_ title: String, value: String? = nil, values: Binding<[String]>) -> some View {
        let actual = value ?? title
        let selected = values.wrappedValue.contains(actual)
        return Button {
            if selected { values.wrappedValue.removeAll { $0 == actual } }
            else { values.wrappedValue.append(actual) }
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(selected ? WorkbenchTheme.blue.opacity(0.25) : Color.white.opacity(0.06), in: Capsule())
                .foregroundStyle(selected ? WorkbenchTheme.cyan : .secondary)
        }
        .buttonStyle(.plain)
    }

    private func connectOutlook() {
        isConnectingOutlook = true
        model.outlookDeviceMessage = nil
        let settings = model.data.settings.outlook
        Task {
            do {
                try await OutlookService.shared.connect(settings: settings) { message in
                    Task { @MainActor in model.outlookDeviceMessage = message }
                }
                outlookConnected = true
                await model.refreshPaperInbox()
            } catch { model.showToast(error.localizedDescription) }
            isConnectingOutlook = false
        }
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = layout(proposal: proposal, subviews: subviews)
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = layout(proposal: ProposedViewSize(width: bounds.width, height: bounds.height), subviews: subviews)
        for (index, point) in result.points.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func layout(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, points: [CGPoint]) {
        let width = proposal.width ?? 600
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var points: [CGPoint] = []
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: width, height: y + rowHeight), points)
    }
}
