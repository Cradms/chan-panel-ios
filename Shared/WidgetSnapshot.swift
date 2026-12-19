import Foundation

/// 主 App 与 Widget 扩展共享的最小车辆快照。
/// 需要两个 target 的签名 Profile 都包含 App Group：group.io.github.aw1y2z.changan。
struct WidgetSnapshot: Codable, Equatable {
    var updatedAt: TimeInterval = 0
    var carName: String = ""
    var rangeKm: Double? = nil
    var fuelLiters: Double? = nil
    var fuelPercent: Int? = nil
    var fuelEco: Double? = nil
    var odometerKm: Double? = nil
    var locked: Bool? = nil
    var engineOn: Bool? = nil
    var address: String = ""
    var latitude: Double? = nil
    var longitude: Double? = nil
    var lastActionStatus: String = ""

    static let appGroupID = "group.io.github.aw1y2z.changan"
    static let suiteKey = "chanpanel.widget.snapshot.v1"

    static var defaults: UserDefaults? {
        UserDefaults(suiteName: appGroupID)
    }

    static func load() -> WidgetSnapshot? {
        guard let data = defaults?.data(forKey: suiteKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    static func save(_ snapshot: WidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults?.set(data, forKey: suiteKey)
    }

    static func clear() {
        defaults?.removeObject(forKey: suiteKey)
    }

    static let sample = WidgetSnapshot(
        updatedAt: Date().timeIntervalSince1970,
        carName: "UNI-V",
        rangeKm: 257,
        fuelLiters: 20,
        fuelPercent: 38,
        fuelEco: 8.6,
        odometerKm: 11230,
        locked: true,
        engineOn: false,
        address: "重庆市渝北区 · 车辆位置",
        latitude: 29.6,
        longitude: 106.5
    )

    var locationText: String {
        if !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return address }
        if let lat = latitude, let lng = longitude {
            return String(format: "%.4f, %.4f", lat, lng)
        }
        return "位置未同步"
    }

    var rangeText: String { rangeKm.map { String(format: "%.0f", $0) } ?? "--" }
    var fuelText: String { fuelLiters.map { String(format: "%.0f", $0) } ?? "--" }
    var fuelPercentText: String { fuelPercent.map { "\($0)%" } ?? "--" }
    var odometerText: String { odometerKm.map { String(format: "%.0f km", $0) } ?? "--" }
    var fuelEcoText: String { fuelEco.map { String(format: "%.1f L/100km", $0) } ?? "--" }
    var isFresh: Bool { Date().timeIntervalSince1970 - updatedAt < 1800 }

    var lockTitle: String { locked == true ? "解锁" : "锁车" }
    var lockAction: String { locked == true ? "unlock" : "lock" }
    var lockIcon: String { locked == true ? "lock.open.fill" : "lock.fill" }
    var lockStateText: String {
        guard let locked = locked else { return "车锁 --" }
        return locked ? "已上锁" : "未上锁"
    }
    var engineText: String {
        guard let engineOn = engineOn else { return "发动机 --" }
        return engineOn ? "运行中" : "已熄火"
    }
    var updatedText: String {
        guard updatedAt > 0 else { return "尚未同步" }
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: Date(timeIntervalSince1970: updatedAt))
    }
}
