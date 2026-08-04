import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MeetingsView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var speech = SpeechTranscriptionService()
    @State private var title = "\(L("组会")) \(Date().formatted(.dateTime.month().day().locale(.workbench)))"
    @State private var attendees = ""
    @State private var showingRecorder = false
    @State private var importingAudio = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                SectionHeader(
                    eyebrow: "Lab meeting memory",
                    title: "组会纪要",
                    subtitle: "现场录音实时转写，或导入已有音频生成可检索文字稿。",
                    symbol: "waveform.and.mic",
                    trailing: AnyView(HStack {
                        Button("导入音频", systemImage: "square.and.arrow.down") { importingAudio = true }
                        Button("开始记录", systemImage: "mic.fill") { showingRecorder = true }
                    })
                )
                if model.data.meetings.isEmpty {
                    GlassCard { EmptyState(symbol: "waveform.and.mic", title: "还没有组会纪要", message: "开始录音或导入 m4a、wav、mp3 等音频文件。") }
                } else {
                    ForEach(model.data.meetings.sorted { $0.date > $1.date }) { note in
                        MeetingCard(note: note)
                    }
                }
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 18)
        }
        .scrollIndicators(.never)
        .sheet(isPresented: $showingRecorder) {
            RecorderSheet(title: $title, attendees: $attendees, speech: speech)
        }
        .fileImporter(isPresented: $importingAudio, allowedContentTypes: [.audio]) { result in
            guard case .success(let url) = result else { return }
            Task {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                do {
                    let transcript = try await speech.transcribe(file: url)
                    model.data.meetings.append(MeetingNote(title: url.deletingPathExtension().lastPathComponent, transcript: transcript, audioPath: url.path))
                } catch { model.showToast("音频转写失败：\(error.localizedDescription)") }
            }
        }
    }
}

private struct RecorderSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Binding var title: String
    @Binding var attendees: String
    @ObservedObject var speech: SpeechTranscriptionService

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading) {
                    Text("组会录音与转写").font(.title2.bold())
                    Text(L(speech.status)).font(.caption).foregroundStyle(speech.isRecording ? WorkbenchTheme.red : .secondary)
                }
                Spacer()
                if speech.isRecording {
                    Circle().fill(WorkbenchTheme.red).frame(width: 10, height: 10)
                        .shadow(color: WorkbenchTheme.red, radius: 5)
                }
            }
            TextField("会议标题", text: $title).workbenchTextField()
            TextField("参会人", text: $attendees).workbenchTextField()
            TextEditor(text: $speech.transcript)
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(minHeight: 260)
                .background(.black.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
            HStack {
                Button("取消") {
                    speech.stop()
                    dismiss()
                }
                Spacer()
                if speech.isRecording {
                    Button("停止并保存", systemImage: "stop.fill") {
                        speech.stop()
                        model.data.meetings.append(MeetingNote(
                            title: title,
                            attendees: attendees,
                            transcript: speech.transcript,
                            audioPath: speech.recordedURL?.path
                        ))
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WorkbenchTheme.red)
                } else {
                    Button("开始录音", systemImage: "mic.fill") {
                        Task {
                            do { try await speech.start() }
                            catch { model.showToast(error.localizedDescription) }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(24)
        .frame(width: 650, height: 520)
    }
}

private struct MeetingCard: View {
    @EnvironmentObject private var model: AppModel
    var note: MeetingNote
    @State private var expanded = false

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(note.title).font(.title3.bold())
                        Text("\(note.date.workbenchShort)\(note.attendees.isEmpty ? "" : " · \(note.attendees)")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if note.audioPath != nil { MetricPill(text: "有录音", color: WorkbenchTheme.red) }
                    Button(expanded ? "收起" : "展开全文") { expanded.toggle() }.buttonStyle(.link)
                    Button(role: .destructive) { model.data.meetings.removeAll { $0.id == note.id } } label: { Image(systemName: "trash") }
                        .buttonStyle(.plain)
                }
                Text(note.summary.isEmpty ? note.transcript : note.summary)
                    .font(.callout)
                    .foregroundStyle(note.transcript.isEmpty ? .secondary : .primary)
                    .lineLimit(expanded ? nil : 4)
                    .textSelection(.enabled)
                if expanded, !note.actionItems.isEmpty {
                    Divider().opacity(0.3)
                    ForEach(note.actionItems, id: \.self) { item in Label(item, systemImage: "checkmark.circle") }
                }
            }
        }
    }
}

struct CalendarView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingAdd = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                SectionHeader(
                    eyebrow: "Research rhythm",
                    title: "日程",
                    subtitle: "读取 macOS 系统日历，聚合课程、组会、项目节点和投稿时间。",
                    symbol: "calendar",
                    trailing: AnyView(Button("新建日程", systemImage: "plus") { showingAdd = true })
                )
                GlassCard {
                    if model.agenda.isEmpty {
                        VStack {
                            EmptyState(symbol: "calendar", title: "未来两周暂无日程", message: "只有在你点击下方按钮后，应用才会请求系统日历权限。")
                            Button("授权并读取系统日历", systemImage: "calendar.badge.checkmark") {
                                Task {
                                    do {
                                        try await CalendarService.shared.requestAccess()
                                        await model.refreshCalendar()
                                    } catch { model.showToast(error.localizedDescription) }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    } else {
                        VStack(spacing: 0) {
                            ForEach(groupedDays, id: \.0) { day, events in
                                HStack(alignment: .top, spacing: 16) {
                                    VStack {
                                        Text(day.formatted(.dateTime.day())).font(.system(size: 26, weight: .bold))
                                        Text(day.formatted(.dateTime.weekday(.abbreviated).locale(.workbench)))
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }.frame(width: 42)
                                    VStack(spacing: 8) {
                                        ForEach(events) { event in
                                            HStack {
                                                RoundedRectangle(cornerRadius: 2).fill(WorkbenchTheme.blue).frame(width: 4, height: 34)
                                                VStack(alignment: .leading) {
                                                    Text(event.title).font(.headline)
                                                    Text("\(event.startDate.formatted(date: .omitted, time: .shortened)) – \(event.endDate.formatted(date: .omitted, time: .shortened)) · \(event.calendarName)")
                                                        .font(.caption).foregroundStyle(.secondary)
                                                }
                                                Spacer()
                                                if let location = event.location, !location.isEmpty {
                                                    Label(location, systemImage: "mappin").font(.caption).foregroundStyle(.secondary)
                                                }
                                            }
                                            .padding(10)
                                            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
                                        }
                                    }
                                }
                                .padding(.vertical, 10)
                                Divider().opacity(0.25)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 18)
        }
        .scrollIndicators(.never)
        .sheet(isPresented: $showingAdd) { AddCalendarEventSheet() }
    }

    private var groupedDays: [(Date, [CalendarAgendaItem])] {
        let grouped = Dictionary(grouping: model.agenda) { Calendar.current.startOfDay(for: $0.startDate) }
        return grouped.sorted { $0.key < $1.key }
    }
}

private struct AddCalendarEventSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var start = Date().addingTimeInterval(3_600)
    @State private var end = Date().addingTimeInterval(7_200)
    @State private var notes = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("新建日程").font(.title2.bold())
            Form {
                TextField("标题", text: $title)
                DatePicker("开始", selection: $start)
                DatePicker("结束", selection: $end, in: start...)
                TextField("备注", text: $notes, axis: .vertical)
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("写入系统日历") {
                    Task {
                        do {
                            try await CalendarService.shared.addEvent(title: title, start: start, end: end, notes: notes)
                            await model.refreshCalendar()
                            dismiss()
                        } catch { model.showToast(error.localizedDescription) }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(title.isEmpty || end <= start)
            }
        }
        .padding(24)
        .frame(width: 480)
    }
}
