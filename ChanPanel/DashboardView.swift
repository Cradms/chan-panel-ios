import SwiftUI
import UIKit

struct DashboardView: View {
    @EnvironmentObject var session: AppSession

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                topCard
                statsCard
                locationCard
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 20)
        }
        .background(Brand.bg.ignoresSafeArea())
        .navigationTitle("仪表盘")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { Task { await session.refreshAll() } } label: {
                    Image(systemName: "arrow.clockwise").foregroundColor(Brand.red)
                }
            }
        }
        .refreshable { await session.refreshAll() }
    }

    private var topCard: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.carTitle).font(.system(size: 18, weight: .bold)).foregroundColor(Brand.text)
                    Text(session.selectedCar?.vin ?? SessionStore.vin)
                        .font(.system(size: 11)).foregroundColor(Brand.tertiary).lineLimit(1)
                }
                Spacer()
                Text("● 在线").font(.system(size: 11, weight: .medium)).foregroundColor(Brand.green)
            }

            HStack(spacing: 10) {
                statBox("续航", session.status?.range ?? "--", "km", warn: (Double(session.status?.range ?? "") ?? 999) < 50)
                statBox("油量", session.status?.fuel ?? "--", "L", warn: (Double(session.status?.fuel ?? "") ?? 999) < 8)
            }

            if let img = session.carImage {
                Image(uiImage: img).resizable().scaledToFit().frame(maxWidth: .infinity).frame(height: 120)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 14).fill(Brand.bg).frame(height: 120)
                    Image(systemName: "car.side.fill").font(.system(size: 46)).foregroundColor(Brand.tertiary)
                }
            }

            Text(updatedText).font(.system(size: 11)).foregroundColor(Brand.tertiary)
        }
        .card(radius: 16, padding: 14)
    }

    private func statBox(_ label: String, _ value: String, _ unit: String, warn: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.system(size: 11.5)).foregroundColor(Brand.tertiary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(warn ? Brand.orange : Brand.text)
                Text(unit).font(.system(size: 11)).foregroundColor(Brand.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Brand.bg)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var updatedText: String {
        guard let d = session.lastUpdated else { return "等待刷新" }
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        return "更新于 \(f.string(from: d))"
    }

    private var statsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "车辆状态", trailing: session.status == nil ? "等待刷新" : "")
            LazyVGrid(columns: columns, spacing: 8) {
                stat("车锁", lockText, abnormal: session.status?.locked == false)
                stat("车门", doorText, abnormal: doorText == "未关")
                stat("车窗", windowText, abnormal: windowText == "未关")
                stat("天窗", boolText(session.status?.sunroofOpen, open: "未关", closed: "已关"), abnormal: session.status?.sunroofOpen == true)
                stat("后备箱", boolText(session.status?.trunkOpen, open: "未关", closed: "已关"), abnormal: session.status?.trunkOpen == true)
                stat("引擎盖", boolText(session.status?.hoodOpen, open: "未关", closed: "已关"), abnormal: session.status?.hoodOpen == true)
                stat("空调", acText, abnormal: false)
                stat("电瓶", (session.status?.battery ?? "--") + " V", abnormal: batteryLow)
                stat("前胎压", (session.status?.tyreFront ?? "--") + " kPa", abnormal: tyreWarn(session.status?.tyreFront))
                stat("后胎压", (session.status?.tyreRear ?? "--") + " kPa", abnormal: tyreWarn(session.status?.tyreRear))
                stat("PM2.5", session.status?.pm25 ?? "--", abnormal: false)
                stat("车内 / 车外", "\(session.status?.inTemp ?? "--") / \(session.status?.outTemp ?? "--") ℃", abnormal: false)
                stat("总里程", (session.status?.odometer ?? "--") + " km", abnormal: false)
                stat("油耗", (session.status?.fuelEco ?? "--") + " L/100km", abnormal: false)
                stat("钥匙", session.status?.keyPower ?? "--", abnormal: session.status?.keyPower == "低")
                stat("水温", (session.status?.waterTemp ?? "--") + " ℃", abnormal: false)
            }
        }
        .card(radius: 16, padding: 14)
    }

    private func stat(_ label: String, _ value: String, abnormal: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.system(size: 11.5)).foregroundColor(Brand.tertiary)
            Text(value).font(.system(size: 14.5, weight: .semibold))
                .foregroundColor(abnormal ? Brand.orange : Brand.text)
                .lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Brand.bg)
        .clipShape(RoundedRectangle(cornerRadius: 10))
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

    private func boolText(_ v: Bool?, open: String, closed: String) -> String {
        guard let b = v else { return "--" }
        return b ? open : closed
    }

    private var acText: String {
        guard let on = session.status?.acOn else { return "--" }
        if !on { return "已关" }
        let w = session.status?.acWind ?? ""
        return "开 \(session.status?.acTemperature ?? "--")℃" + (w.isEmpty ? "" : " · \(w)档")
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

    private var locationCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("车辆位置").font(.system(size: 14, weight: .semibold)).foregroundColor(Brand.text)
                Spacer()
                Button("查看地图 ›") { openMap() }
                    .font(.system(size: 12.5, weight: .medium)).foregroundColor(Brand.red)
                    .disabled(session.status?.lat == nil || session.status?.lng == nil)
            }
            Text(addressText).font(.system(size: 14)).foregroundColor(Brand.text)
            Text(metaText).font(.system(size: 11.5)).foregroundColor(Brand.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 16, padding: 14)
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
