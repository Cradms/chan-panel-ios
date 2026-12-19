import WidgetKit
import SwiftUI

struct ChanPanelWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct ChanPanelWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> ChanPanelWidgetEntry {
        ChanPanelWidgetEntry(date: Date(), snapshot: WidgetSnapshot.sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (ChanPanelWidgetEntry) -> Void) {
        completion(ChanPanelWidgetEntry(date: Date(), snapshot: WidgetSnapshot.load() ?? WidgetSnapshot.sample))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ChanPanelWidgetEntry>) -> Void) {
        let entry = ChanPanelWidgetEntry(date: Date(), snapshot: WidgetSnapshot.load())
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

private struct WidgetQuickAction: Identifiable {
    let id: String
    let title: String
    let icon: String
    let color: Color
}

private extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255.0,
                  green: Double((hex >> 8) & 0xFF) / 255.0,
                  blue: Double(hex & 0xFF) / 255.0, opacity: 1)
    }
}

private let widgetBrandRed = Color(hex: 0xE5484D)
private let widgetTeal = Color(hex: 0x0EA5A4)
private let widgetBlue = Color(hex: 0x2D7FF9)
private let widgetOrange = Color(hex: 0xF59E0B)
private let widgetPurple = Color(hex: 0x8B5CF6)
private let widgetSlate = Color(hex: 0x94A3B8)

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
                .padding(10)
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

    private var snapshot: WidgetSnapshot? { entry.snapshot }

    private var carName: String {
        let name = snapshot?.carName.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "CHAN-Panel" : name
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "car.side.fill")
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 20, height: 20)
                .background(widgetBrandRed)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            Text("CHAN-Panel")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundColor(.white)
            Spacer(minLength: 0)
            Text(snapshot.map { "更新 \($0.updatedText)" } ?? "打开 App 同步")
                .font(.system(size: 8.5, weight: .medium))
                .foregroundColor(Color(hex: 0xA9B8CE))
                .lineLimit(1)
        }
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 7) {
            header
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(carName)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Circle()
                    .fill(snapshot?.locked == true ? Color(hex: 0x22C55E) : widgetOrange)
                    .frame(width: 6, height: 6)
            }
            HStack(alignment: .lastTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("续航").font(.system(size: 9, weight: .medium)).foregroundColor(Color(hex: 0xA9B8CE))
                    HStack(alignment: .lastTextBaseline, spacing: 3) {
                        Text(snapshot?.rangeText ?? "--")
                            .font(.system(size: 25, weight: .heavy, design: .rounded))
                            .foregroundColor(.white)
                            .monospacedDigit()
                        Text("km").font(.system(size: 9, weight: .semibold)).foregroundColor(Color(hex: 0xA9B8CE))
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("油量 \(snapshot?.fuelPercentText ?? "--")")
                        .font(.system(size: 9, weight: .medium)).foregroundColor(Color(hex: 0xA9B8CE))
                    Text("\(snapshot?.fuelText ?? "--") L")
                        .font(.system(size: 13, weight: .bold, design: .rounded)).foregroundColor(.white)
                    Text(snapshot?.engineText ?? "发动机 --")
                        .font(.system(size: 9, weight: .medium)).foregroundColor(Color(hex: 0xA9B8CE))
                }
            }
            HStack(spacing: 4) {
                Image(systemName: "mappin.and.ellipse").font(.system(size: 9, weight: .semibold)).foregroundColor(widgetBrandRed)
                Text(snapshot?.locationText ?? "位置未同步")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundColor(Color(hex: 0xD7DEE8))
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                quickButton(lockAction, compact: true)
                quickButton(WidgetQuickAction(id: "searchCar", title: "寻车", icon: "location.fill", color: widgetOrange), compact: true)
                quickButton(WidgetQuickAction(id: "openAir", title: "空调", icon: "snowflake", color: widgetTeal), compact: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
    }

    private var mediumView: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(carName)
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Text(snapshot?.lockStateText ?? "车锁 --")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(snapshot?.locked == true ? Color(hex: 0x86EFAC) : Color(hex: 0xFDE68A))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.white.opacity(0.08))
                            .clipShape(Capsule())
                    }
                    HStack(spacing: 4) {
                        Image(systemName: "mappin.and.ellipse").font(.system(size: 9, weight: .semibold)).foregroundColor(widgetBrandRed)
                        Text(snapshot?.locationText ?? "位置未同步")
                            .font(.system(size: 10, weight: .medium)).foregroundColor(Color(hex: 0xD7DEE8))
                            .lineLimit(2).minimumScaleFactor(0.75)
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 1) {
                    Text("续航").font(.system(size: 9, weight: .medium)).foregroundColor(Color(hex: 0xA9B8CE))
                    HStack(alignment: .lastTextBaseline, spacing: 3) {
                        Text(snapshot?.rangeText ?? "--")
                            .font(.system(size: 27, weight: .heavy, design: .rounded)).foregroundColor(.white).monospacedDigit()
                        Text("km").font(.system(size: 9, weight: .semibold)).foregroundColor(Color(hex: 0xA9B8CE))
                    }
                }
            }
            HStack(spacing: 8) {
                metricChip(icon: "fuelpump.fill", title: "油量", value: "\(snapshot?.fuelText ?? "--") L · \(snapshot?.fuelPercentText ?? "--")")
                metricChip(icon: "engine.combustion.fill", title: "发动机", value: snapshot?.engineText ?? "--")
                metricChip(icon: "gauge.with.dots.needle.50percent", title: "里程", value: snapshot?.odometerText ?? "--")
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                quickButton(lockAction, compact: false)
                quickButton(WidgetQuickAction(id: "openAir", title: "开空调", icon: "snowflake", color: widgetTeal), compact: false)
                quickButton(WidgetQuickAction(id: "openTrunk", title: "后备箱", icon: "suitcase.fill", color: widgetPurple), compact: false)
                quickButton(WidgetQuickAction(id: "searchCar", title: "寻车", icon: "location.fill", color: widgetOrange), compact: false)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var lockAction: WidgetQuickAction {
        WidgetQuickAction(id: snapshot?.lockAction ?? "lock",
                          title: snapshot?.lockTitle ?? "锁车",
                          icon: snapshot?.lockIcon ?? "lock.fill",
                          color: widgetBrandRed)
    }

    private func metricChip(icon: String, title: String, value: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 9, weight: .semibold)).foregroundColor(Color(hex: 0xA9B8CE))
            Text(title).font(.system(size: 9, weight: .medium)).foregroundColor(Color(hex: 0xA9B8CE))
            Text(value).font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundColor(.white)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7).padding(.vertical, 5)
        .background(Color.white.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func quickButton(_ action: WidgetQuickAction, compact: Bool) -> some View {
        Link(destination: URL(string: "chanpanel://control/\(action.id)")!) {
            HStack(spacing: compact ? 3 : 4) {
                Image(systemName: action.icon)
                    .font(.system(size: compact ? 10 : 11, weight: .semibold))
                    .foregroundColor(action.color)
                Text(action.title)
                    .font(.system(size: compact ? 9.5 : 10.5, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)
            }
            .frame(maxWidth: .infinity)
            .frame(height: compact ? 30 : 34)
            .background(Color.white.opacity(0.09))
            .clipShape(RoundedRectangle(cornerRadius: compact ? 9 : 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: compact ? 9 : 10, style: .continuous).stroke(Color.white.opacity(0.13), lineWidth: 0.6))
        }
    }
}

@main
struct ChanPanelWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ChanPanelWidget", provider: ChanPanelWidgetProvider()) { entry in
            ChanPanelWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("CHAN-Panel 车况")
        .description("显示续航、油量、车锁和车辆位置；点击快捷按钮打开 App 直接控车。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
