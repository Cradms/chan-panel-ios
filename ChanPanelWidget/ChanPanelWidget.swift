import WidgetKit
import SwiftUI

struct ChanPanelWidgetEntry: TimelineEntry {
    let date: Date
}

struct ChanPanelWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> ChanPanelWidgetEntry {
        ChanPanelWidgetEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (ChanPanelWidgetEntry) -> Void) {
        completion(ChanPanelWidgetEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ChanPanelWidgetEntry>) -> Void) {
        let entry = ChanPanelWidgetEntry(date: Date())
        completion(Timeline(entries: [entry], policy: .never))
    }
}

private struct WidgetAction: Identifiable {
    let id: String
    let title: String
    let icon: String
    let color: Color
}

private let widgetActions: [WidgetAction] = [
    WidgetAction(id: "lock", title: "锁车", icon: "lock.fill", color: Color(hex: 0xE5484D)),
    WidgetAction(id: "unlock", title: "解锁", icon: "lock.open.fill", color: Color(hex: 0x2D7FF9)),
    WidgetAction(id: "openAir", title: "开空调", icon: "snowflake", color: Color(hex: 0x0EA5A4)),
    WidgetAction(id: "searchCar", title: "寻车", icon: "location.fill", color: Color(hex: 0xF59E0B)),
    WidgetAction(id: "openTrunk", title: "后备箱", icon: "suitcase.fill", color: Color(hex: 0x64748B)),
    WidgetAction(id: "remoteStart", title: "启动", icon: "power", color: Color(hex: 0x16A34A))
]

private extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255.0,
                  green: Double((hex >> 8) & 0xFF) / 255.0,
                  blue: Double(hex & 0xFF) / 255.0, opacity: 1)
    }
}

struct ChanPanelWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    var entry: ChanPanelWidgetEntry

    @ViewBuilder
    var body: some View {
        if #available(iOSApplicationExtension 17.0, *) {
            content
                .containerBackground(for: .widget) { background }
        } else {
            content
                .padding(8)
                .background(background)
        }
    }

    @ViewBuilder
    private var content: some View {
        if family == .systemMedium {
            mediumView
        } else {
            smallView
        }
    }

    private var background: some View {
        LinearGradient(colors: [Color(hex: 0x16233A), Color(hex: 0x070B14)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(Array(widgetActions.prefix(4))) { action in
                    actionButton(action, compact: true)
                }
            }
        }
    }

    private var mediumView: some View {
        VStack(alignment: .leading, spacing: 9) {
            header
            HStack(spacing: 6) {
                ForEach(Array(widgetActions.prefix(4))) { action in
                    actionButton(action, compact: false)
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "car.side.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 22, height: 22)
                .background(Color(hex: 0xE5484D))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            Text("CHAN-Panel")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundColor(.white)
            Spacer(minLength: 0)
            Text("快捷控车")
                .font(.system(size: 8, weight: .medium))
                .foregroundColor(Color(hex: 0xA9B8CE))
        }
    }

    private func actionButton(_ action: WidgetAction, compact: Bool) -> some View {
        Link(destination: URL(string: "chanpanel://control/\(action.id)")!) {
            VStack(spacing: 4) {
                Image(systemName: action.icon)
                    .font(.system(size: compact ? 14 : 15, weight: .semibold))
                    .foregroundColor(action.color)
                Text(action.title)
                    .font(.system(size: compact ? 9.5 : 10.5, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .frame(height: compact ? 42 : 44)
            .background(Color.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 0.6))
        }
    }
}

@main
struct ChanPanelWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ChanPanelWidget", provider: ChanPanelWidgetProvider()) { entry in
            ChanPanelWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("CHAN-Panel 控车")
        .description("一键打开 CHAN-Panel 执行锁车、解锁、空调和寻车。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
