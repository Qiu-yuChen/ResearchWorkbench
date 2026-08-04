import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @State private var hoveredSection: WorkbenchSection?

    var body: some View {
        HStack(spacing: 14) {
            navigationRail
                .zIndex(100)
            VStack(spacing: 12) {
                topBar
                Group {
                    switch model.selectedSection {
                    case .overview: DashboardView()
                    case .infrastructure: InfrastructureView()
                    case .research: ProjectsView()
                    case .papers: PaperInboxView()
                    case .deadlines: DeadlinesView()
                    case .meetings: MeetingsView()
                    case .calendar: CalendarView()
                    case .vault: VaultView()
                    case .settings: SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
        .overlay {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.42), WorkbenchTheme.cyan.opacity(0.28), .white.opacity(0.18)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.5
                )
                .padding(3)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            if let toast = model.toastMessage {
                Text(toast)
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .overlay { Capsule().stroke(.white.opacity(0.16)) }
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .padding(.top, 12)
                }
        }
        .background {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(.thinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .fill(Color.black.opacity(0.08))
                }
        }
        .compositingGroup()
        .animation(.spring(response: 0.35, dampingFraction: 0.86), value: model.toastMessage)
        .onChange(of: model.isInteractionLocked) { _, value in
            DesktopWindowController.apply(model: model, locked: value)
        }
        .onChange(of: model.data.settings.desktopLevel) { _, _ in
            DesktopWindowController.apply(model: model, locked: model.isInteractionLocked)
        }
        .preferredColorScheme(.dark)
    }

    private var navigationRail: some View {
        GlassCard(padding: 8) {
            VStack(spacing: 5) {
                ProductIconView(size: 52)
                .padding(.bottom, 8)

                ForEach(WorkbenchSection.allCases) { section in
                    ZStack(alignment: .leading) {
                        Button {
                            model.selectedSection = section
                        } label: {
                            Image(systemName: section.symbol)
                                .font(.system(size: 16, weight: .semibold))
                                .frame(width: 40, height: 36)
                                .background(
                                    model.selectedSection == section ? AnyShapeStyle(WorkbenchTheme.gradient) : AnyShapeStyle(Color.clear),
                                    in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                                )
                                .foregroundStyle(model.selectedSection == section ? .white : .secondary)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(section.localizedTitle)

                        if hoveredSection == section {
                            Text(section.localizedTitle)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.black.opacity(0.88), in: Capsule())
                                .overlay { Capsule().stroke(WorkbenchTheme.cyan.opacity(0.35)) }
                                .fixedSize()
                                .offset(x: 50)
                                .allowsHitTesting(false)
                                .transition(.opacity.combined(with: .move(edge: .leading)))
                        }
                    }
                    .zIndex(hoveredSection == section ? 20 : 0)
                    .onHover { hovering in
                        withAnimation(.easeOut(duration: 0.12)) {
                            hoveredSection = hovering ? section : (hoveredSection == section ? nil : hoveredSection)
                        }
                    }
                }
                Spacer(minLength: 4)
            }
            .frame(width: 48)
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.data.settings.organizationTagline.uppercased())
                    .font(.system(size: 10, weight: .heavy))
                    .tracking(1.5)
                    .foregroundStyle(WorkbenchTheme.cyan)
                Text(model.selectedSection.localizedTitle)
                    .font(.system(size: 18, weight: .bold))
            }
            Spacer()
            Button {
                guard !model.data.settings.desktopLevel else { return }
                model.data.settings.desktopLevel = true
                model.isInteractionLocked = true
                model.showToast("已固定到桌面；点击 Dock 图标返回编辑")
            } label: {
                Label(L(model.data.settings.desktopLevel ? "已固定到桌面" : "固定到桌面"), systemImage: model.data.settings.desktopLevel ? "pin.fill" : "pin")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WorkbenchTheme.cyan)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.34), in: Capsule())
                    .overlay { Capsule().stroke(.white.opacity(0.2), lineWidth: 1) }
            }
            .buttonStyle(.plain)
            .disabled(model.data.settings.desktopLevel)
            .opacity(model.data.settings.desktopLevel ? 0.68 : 1)
            .help(L(model.data.settings.desktopLevel ? "点击 Dock 图标返回编辑" : "固定到桌面并锁定位置与尺寸"))
            TimelineView(.periodic(from: .now, by: 60)) { context in
                Text(context.date.formatted(.dateTime.weekday(.wide).month().day().hour().minute().locale(.workbench)))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Button {
                Task { await model.refreshAll() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .rotationEffect(model.isRefreshing ? .degrees(360) : .zero)
                    .animation(model.isRefreshing ? .linear(duration: 0.8).repeatForever(autoreverses: false) : .default, value: model.isRefreshing)
            }
            .buttonStyle(.plain)
            .disabled(model.isRefreshing)
            .help("刷新全部")
        }
        .padding(.horizontal, 6)
        .frame(height: 44)
    }
}
