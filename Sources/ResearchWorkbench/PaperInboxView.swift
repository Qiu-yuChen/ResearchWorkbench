import AppKit
import SwiftUI

struct PaperInboxView: View {
    @EnvironmentObject private var model: AppModel
    @State private var search = ""

    private var papers: [PaperCandidate] {
        model.data.paperInbox.filter {
            search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.preview.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            SectionHeader(
                eyebrow: "Paper intelligence",
                title: "论文收件箱",
                subtitle: "从 Outlook 邮件自动提取论文线索、DOI 和 arXiv 编号。",
                symbol: "doc.text.magnifyingglass",
                trailing: AnyView(HStack {
                    TextField("筛选论文", text: $search).textFieldStyle(.roundedBorder).frame(width: 170)
                    Button("同步", systemImage: "arrow.triangle.2.circlepath") { Task { await model.refreshPaperInbox() } }
                })
            )
            GlassCard(padding: 12) {
                if papers.isEmpty {
                    EmptyState(
                        symbol: "envelope.badge",
                        title: "暂无论文邮件",
                        message: "在设置中填写 Microsoft Entra Client ID 并连接 Outlook；邮件内容只在本机筛选。"
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(papers) { paper in
                                paperRow(paper)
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

    private func paperRow(_ paper: PaperCandidate) -> some View {
        HStack(alignment: .top, spacing: 13) {
            Circle()
                .fill(paper.isRead ? Color.secondary.opacity(0.35) : WorkbenchTheme.cyan)
                .frame(width: 8, height: 8)
                .padding(.top, 7)
            VStack(alignment: .leading, spacing: 5) {
                Text(paper.title).font(.headline).lineLimit(2)
                HStack(spacing: 7) {
                    Text(paper.sender).font(.caption).foregroundStyle(.secondary)
                    Text(paper.receivedAt.workbenchShort).font(.caption2).foregroundStyle(.secondary)
                    if let doi = paper.doi { MetricPill(text: "DOI \(doi)", color: WorkbenchTheme.violet) }
                    if let arxiv = paper.arxivID { MetricPill(text: "arXiv \(arxiv)", color: WorkbenchTheme.red) }
                }
                Text(paper.preview).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Button {
                if let index = model.data.paperInbox.firstIndex(where: { $0.id == paper.id }) {
                    model.data.paperInbox[index].isRead.toggle()
                }
            } label: { Image(systemName: paper.isRead ? "envelope" : "envelope.open") }
            .buttonStyle(.plain).help(paper.isRead ? "标记未读" : "标记已读")
            Button {
                Task {
                    do {
                        try await ZoteroService.push(paper: paper, userID: model.data.settings.zoteroUserID)
                        model.showToast("已推送到 Zotero")
                    } catch { model.showToast(error.localizedDescription) }
                }
            } label: { Image(systemName: "tray.and.arrow.down") }
            .buttonStyle(.plain).help("推送到 Zotero")
            .disabled(model.data.settings.zoteroUserID.isEmpty)
            if let url = URL(string: paper.sourceURL), !paper.sourceURL.isEmpty {
                Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "arrow.up.right.square") }
                    .buttonStyle(.plain).help("打开 Outlook 邮件")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 11)
    }
}

enum ZoteroService {
    static func push(paper: PaperCandidate, userID: String) async throws {
        guard !userID.isEmpty else { throw ServiceError.message("请先在设置中填写 Zotero User ID") }
        guard let key = try KeychainService.get("integration.zotero-api-key"), !key.isEmpty else {
            throw ServiceError.message("请先在设置中保存 Zotero API Key")
        }
        guard let url = URL(string: "https://api.zotero.org/users/\(userID)/items") else {
            throw ServiceError.message("Zotero User ID 无效")
        }
        let item: [String: Any] = [
            "itemType": "journalArticle",
            "title": paper.title,
            "url": paper.sourceURL,
            "DOI": paper.doi ?? "",
            "abstractNote": paper.preview,
            "creators": []
        ]
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "Zotero-API-Key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [item])
        let (_, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw ServiceError.message("Zotero 返回 HTTP \(status)") }
    }
}
