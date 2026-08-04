import AppKit
import SwiftUI

enum WorkbenchTheme {
    static let cyan = Color(red: 0.24, green: 0.85, blue: 0.91)
    static let blue = Color(red: 0.35, green: 0.48, blue: 1.0)
    static let violet = Color(red: 0.67, green: 0.42, blue: 1.0)
    static let green = Color(red: 0.35, green: 0.88, blue: 0.62)
    static let amber = Color(red: 1.0, green: 0.70, blue: 0.28)
    static let red = Color(red: 1.0, green: 0.39, blue: 0.43)
    static let gradient = LinearGradient(colors: [cyan, blue, violet], startPoint: .topLeading, endPoint: .bottomTrailing)
}

struct ProductIconView: View {
    var size: CGFloat = 48

    var body: some View {
        Group {
            if let url = Bundle.module.url(forResource: "AppIcon", withExtension: "png"),
               let icon = NSImage(contentsOf: url) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
            } else {
                Image(systemName: "atom")
                    .resizable()
                    .interpolation(.high)
                    .padding(size * 0.2)
                    .background(WorkbenchTheme.gradient, in: RoundedRectangle(cornerRadius: size * 0.24))
            }
        }
            .scaledToFit()
            .frame(width: size, height: size)
            .shadow(color: WorkbenchTheme.cyan.opacity(0.22), radius: 8, y: 3)
            .accessibilityHidden(true)
    }
}

struct GlassCard<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .opacity(model.data.settings.cardOpacity)
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [.white.opacity(0.34), WorkbenchTheme.cyan.opacity(0.16), .white.opacity(0.12)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.25
                            )
                    }
                    .shadow(color: .black.opacity(0.2), radius: 20, y: 9)
            }
    }
}

struct SectionHeader: View {
    var eyebrow: String
    var title: String
    var subtitle: String
    var symbol: String
    var trailing: AnyView? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(WorkbenchTheme.gradient)
                    .frame(width: 46, height: 46)
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(eyebrow.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.4)
                    .foregroundStyle(WorkbenchTheme.cyan)
                Text(L(title))
                    .font(.system(size: 25, weight: .bold))
                Text(L(subtitle))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            trailing
        }
    }
}

struct CardTitle: View {
    var title: String
    var symbol: String
    var tint: Color = WorkbenchTheme.cyan
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .font(.system(size: 14, weight: .semibold))
            Text(L(title))
                .font(.system(size: 14, weight: .semibold))
            Spacer()
            if let trailing {
                Text(L(trailing))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct StatusDot: View {
    var state: HealthState

    var color: Color {
        switch state {
        case .online: WorkbenchTheme.green
        case .degraded: WorkbenchTheme.amber
        case .offline: WorkbenchTheme.red
        case .checking: WorkbenchTheme.blue
        case .unknown: .secondary
        }
    }

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .shadow(color: color.opacity(0.7), radius: 4)
    }
}

struct MetricPill: View {
    var text: String
    var color: Color = WorkbenchTheme.blue

    var body: some View {
        Text(L(text))
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.17), in: Capsule())
            .foregroundStyle(color)
    }
}

struct EmptyState: View {
    var symbol: String
    var title: String
    var message: String

    var body: some View {
        VStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 27, weight: .light))
                .foregroundStyle(WorkbenchTheme.gradient)
            Text(L(title)).font(.headline)
            Text(L(message))
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 130)
    }
}

extension Date {
    var workbenchShort: String { formatted(.dateTime.month().day().hour().minute().locale(.workbench)) }
}

extension View {
    func workbenchTextField() -> some View {
        self.textFieldStyle(.plain)
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.1)) }
    }
}
