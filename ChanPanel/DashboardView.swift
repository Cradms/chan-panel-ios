import SwiftUI
import UIKit

struct DashboardView: View {
    @EnvironmentObject var session: AppSession

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                telemetryCard
                sectionHeader
                LazyVGrid(columns: columns, spacing: 10) {
                    statTile("车锁", lockText, "lock.fill", abnormal: session.status?.locked == false)
                    statTile("车门", doorText, "rectangle.portrait.and.arrow.forward", abnormal: doorText == "未关")
                    statTile("车窗", windowText, "rectangle.split.3x1", abnormal: windowText == "未关")
                    statTile("天窗", boolText(session.status?.sunroofOpen, "未关", "已关"), "sun.max.fill", abnormal: session.status?.sunroofOpen == true)
                    statTile("后备箱", boolText(session.status?.trunkOpen, "未关", "已关"), "suitcase.fill", abnormal: session.status?.trunkOpen == true)
                    statTile("引擎盖", boolText(session.status?.hoodOpen, "未关", "已关"), "car.side.fill", abnormal: session.status?.hoodOpen == true)
                    statTile("空调", acText, "snowflake", abnormal: false)
                    statTile("电瓶", (session.status?.battery ?? "--") + " V", "battery.75percent", abnormal: batteryLow)
                    statTile("前胎压", (session.status?.tyreFront ?? "--") + " kPa", "circle.circle", abnormal: tyreWarn(session.status?.tyreFront))
                    statTile("后胎压", (session.status?.tyreRear ?? "--") + " kPa", "circle.circle", abnormal: tyreWarn(session.status?.tyreRear))
                    statTile("PM2.5", session.status?.pm25 ?? "--", "aqi.medium", abnormal: false)
                    statTile("车内 / 车外", "\(session.status?.inTemp ?? "--") / \(session.status?.outTemp ?? "--") ℃", "thermometer.medium", abnormal: false)
                    statTile("总里程", (session.status?.odometer ?? "--") + " km", "speedometer", abnormal: false)
                    statTile("油量", fuelSummary, "fuelpump.fill", abnormal: fuelLow)
                    NavigationLink { FuelView() } label: {
                        statTile("油耗", (session.status?.fuelEco ?? "--") + " L/100km", "chart.bar.fill", abnormal: false)
                    }.buttonStyle(.plain)
                    statTile("钥匙", session.status?.keyPower ?? "--", "key.fill", abnormal: session.status?.keyPower == "低")
                    statTile("水温", (session.status?.waterTemp ?? "--") + " ℃", "drop.fill", abnormal: false)
                }
                locationCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 48)
            .padding(.bottom, 28)
        }
        .background(AppBackground())
        .navigationBarHidden(true)
        .refreshable { await session.refreshAll() }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            ScreenHeader(eyebrow: "MIDNIGHT COCKPIT · TELEMETRY", title: "仪表盘",
                         subtitle: "\(session.carTitle) · \(updatedText)")
            Spacer(minLength: 0)
            CircleIconButton(icon: "arrow.clockwise", tint: Brand.accent) {
                Task { await session.refreshAll() }
            }
            .accessibilityLabel("刷新车况")
        }
    }

    private var updatedText: String {
        guard let d = session.lastUpdated else { return "等待刷新" }
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return "更新于 \(f.string(from: d))"
    }

    // MARK: Telemetry hero

    private var telemetryCard: some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(LinearGradient(colors: [Brand.heroTop, Brand.heroBottom],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().fill(Brand.accent.opacity(0.20))
                .frame(width: 190, height: 190).blur(radius: 36).offset(x: 60, y: -84)
            Circle().fill(Brand.blue.opacity(0.16))
                .frame(width: 170, height: 170).blur(radius: 38).offset(x: -160, y: 120)

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("车辆遥测")
                            .font(.system(size: 10.5, weight: .bold)).tracking(1.2)
                            .foregroundColor(Brand.heroMuted)
                        HStack(spacing: 6) {
                            Circle().fill(Brand.green).frame(width: 7, height: 7)
                            Text("实时车况").font(.system(size: 12, weight: .semibold)).foregroundColor(Brand.heroText)
                        }
                    }
                    Spacer()
                    if let img = session.carImage {
                        Image(uiImage: img)
                            .resizable().scaledToFit().padding(5)
                            .frame(width: 132, height: 74)
                            .background(Brand.heroInset)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Brand.heroInsetStroke, lineWidth: 1))
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: 16).fill(Brand.heroInset)
                            Image(systemName: "car.side.fill").font(.system(size: 38)).foregroundColor(Brand.heroText.opacity(0.62))
                        }
                        .frame(width: 128, height: 72)
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Brand.heroInsetStroke, lineWidth: 1))
                    }
                }

                HStack(spacing: 22) {
                    MetricBlock(label: "续航", value: session.status?.range ?? "--", unit: "km",
                                tint: rangeLow ? Brand.orange : Brand.heroText)
                    MetricBlock(label: "油量", value: session.status?.fuel ?? "--", unit: "L",
                                tint: fuelLow ? Brand.orange : Brand.heroText)
                    MetricBlock(label: "总里程", value: session.status?.odometer ?? "--", unit: "km")
                }

                HStack(spacing: 6) {
                    Image(systemName: "clock").font(.system(size: 11))
                    Text(terminalText)
                        .font(.system(size: 11.5)).lineLimit(1)
                    Spacer()
                    Image(systemName: "location.fill").font(.system(size: 10))
                    Text(addressShort).font(.system(size: 11.5)).lineLimit(1)
                }
                .foregroundColor(Brand.heroMuted)
            }
            .padding(18)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Brand.heroStroke, lineWidth: 1))
        .shadow(color: .black.opacity(0.26), radius: 22, y: 12)
    }

    private var rangeLow: Bool { (Double(session.status?.range ?? "") ?? 999) < 50 }
    private var fuelLow: Bool { (Double(session.status?.fuel ?? "") ?? 999) < 8 }

    private var terminalText: String {
        let t = session.status?.terminalTime ?? ""
        return t.isEmpty ? "车端时间 --" : t
    }

    private var addressShort: String {
        if let a = session.location?["address"] as? String, !a.isEmpty { return a }
        if let lat = session.status?.lat, let lng = session.status?.lng {
            return String(format: "%.4f, %.4f", lat, lng)
        }
        return "位置获取中"
    }

    private var sectionHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("车辆状态").font(.system(size: 17, weight: .bold)).foregroundColor(Brand.text)
            Spacer()
            Text(session.status == nil ? "等待刷新" : "17 项检测")
                .font(.system(size: 11.5, weight: .medium)).foregroundColor(Brand.tertiary)
        }
        .padding(.top, 4)
    }

    private func statTile(_ label: String, _ value: String, _ icon: String, abnormal: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            IconBadge(icon: icon, tint: abnormal ? Brand.orange : Brand.secondary, size: 36)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(label).font(.system(size: 11.5, weight: .medium)).foregroundColor(Brand.tertiary)
                    if abnormal { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9)).foregroundColor(Brand.orange) }
                }
                Text(value)
                    .font(.system(size: 14.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundColor(abnormal ? Brand.orange : Brand.text)
                    .lineLimit(1).minimumScaleFactor(0.68)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
        .background(Brand.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .stroke(abnormal ? Brand.orange.opacity(0.35) : Brand.stroke, lineWidth: 1))
        .shadow(color: .black.opacity(0.04), radius: 8, y: 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label)，\(value)\(abnormal ? "，需注意" : "")")
    }

    private var fuelSummary: String {
        let fuel = session.status?.fuel ?? "--"
        if let p = session.status?.fuelPercent { return "\(fuel) L · \(p)%" }
        return "\(fuel) L"
    }

    private var lockText: String {
        guard let v = session.status?.locked else { return "--" }
        return v ? "已锁" : "未锁"
    }

    private var doorText: String {
        guard let s = session.status else { return "--" }
        let keys = ["leftFrontDoor", "rightFrontDoor", "leftRearDoor", "rightRearDoor", "driverDoor", "passengerDoor"]
        var seen = false
        for k in keys {
            if let v = VehicleStatus.int(s.raw[k]) { seen = true; if v != 0 { return "未关" } }
        }
        return seen ? "已关" : "--"
    }

    private var windowText: String {
        guard let c = session.status?.windowsClosed else { return "--" }
        return c ? "已关" : "未关"
    }

    private func boolText(_ v: Bool?, _ open: String, _ closed: String) -> String {
        guard let b = v else { return "--" }
        return b ? open : closed
    }

    private var acText: String {
        guard let on = session.status?.acOn else { return "--" }
        if !on { return "已关" }
        let w = session.status?.acWind ?? ""
        return "\(session.status?.acTemperature ?? "--")℃" + (w.isEmpty ? "" : " · \(w) 档")
    }

    private var batteryLow: Bool {
        if let v = Double(session.status?.battery ?? "") { return v > 0.1 && v < 11.7 }
        return false
    }

    private func tyreWarn(_ text: String?) -> Bool {
        guard let t = text, t != "--" else { return false }
        for part in t.split(separator: "/") {
            if let v = Int(part.trimmingCharacters(in: .whitespaces)) {
                if (v >= 1 && v <= 179) || v > 320 { return true }
            }
        }
        return false
    }

    // MARK: Location

    private var locationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                IconBadge(icon: "location.fill", tint: Brand.accent, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text("车辆位置").font(.system(size: 15, weight: .semibold)).foregroundColor(Brand.text)
                    Text(metaText).font(.system(size: 11.5)).foregroundColor(Brand.tertiary).lineLimit(1)
                }
                Spacer()
                Button {
                    openMap()
                } label: {
                    HStack(spacing: 5) {
                        Text("导航").font(.system(size: 12.5, weight: .semibold))
                        Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .bold))
                    }
                    .foregroundColor(Brand.accent)
                    .padding(.horizontal, 12).frame(minHeight: 38)
                    .background(Brand.redSoft).clipShape(Capsule())
                }
                .buttonStyle(PressableTileStyle())
                .disabled(session.status?.lat == nil || session.status?.lng == nil)
            }
            Text(addressText)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(Brand.text)
                .lineLimit(2)
        }
        .card(radius: 20, padding: 14)
    }

    private var addressText: String {
        if let a = session.location?["address"] as? String, !a.isEmpty { return a }
        if let a = session.status?.s("address", "locationAddress"), !a.isEmpty { return a }
        if let lat = session.status?.lat, let lng = session.status?.lng {
            return String(format: "%.5f, %.5f", lat, lng)
        }
        return "获取中…"
    }

    private var metaText: String {
        var parts: [String] = []
        if let lat = session.status?.lat, let lng = session.status?.lng {
            parts.append(String(format: "%.5f, %.5f", lat, lng))
        }
        if let t = (session.location?["gpsTime"] as? String), !t.isEmpty { parts.append(t) }
        else if !(session.status?.terminalTime ?? "").isEmpty { parts.append(session.status?.terminalTime ?? "") }
        return parts.isEmpty ? "--" : parts.joined(separator: " · ")
    }

    private func openMap() {
        guard let lat = session.status?.lat, let lng = session.status?.lng else { return }
        let name = "车辆位置".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "车辆位置"
        if let url = URL(string: "http://maps.apple.com/?ll=\(lat),\(lng)&q=\(name)") {
            UIApplication.shared.open(url)
        }
    }
}
