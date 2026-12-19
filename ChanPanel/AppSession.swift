import Foundation
import UIKit
import SwiftUI
import WidgetKit

@MainActor
final class AppSession: ObservableObject {
    @Published var loggedIn: Bool = SessionStore.isLoggedIn
    @Published var cars: [CarInfo] = []
    @Published var selectedCarId: String = SessionStore.carId
    @Published var status: VehicleStatus?
    @Published var location: [String: Any]?
    @Published var profile = UserProfile()
    @Published var carImage: UIImage?
    @Published var loading = false
    @Published var lastUpdated: Date?
    @Published var errorMessage: String?
    @Published var infoUnread = 0
    @Published var themeMode: Int = SessionStore.themeMode
    /// 来自桌面小部件 chanpanel://control/<rawValue> 的一次性动作。
    @Published var pendingWidgetAction: ControlAction?

    let api = ChanAPI.shared

    var selectedCar: CarInfo? {
        cars.first { $0.carId == selectedCarId } ?? cars.first
    }

    var carTitle: String {
        if let c = selectedCar {
            let alias = SessionStore.aliasOf(c.carId)
            return alias.isEmpty ? c.displayName : alias
        }
        return SessionStore.carName.isEmpty ? "长安汽车" : SessionStore.carName
    }

    init() {
        let data = SessionStore.carsCache.data(using: .utf8)
        if let d = data, let list = try? JSONDecoder().decode([CarInfo].self, from: d) { cars = list }
        if selectedCarId.isEmpty, let f = cars.first { selectedCarId = f.carId }
        if let s = VehicleStatus.parse(SessionStore.statusCache) { status = s }
        if let d = SessionStore.profileCache.data(using: .utf8),
           let p = try? JSONDecoder().decode(UserProfile.self, from: d) { profile = p }
        infoUnread = InfoCenter.unreadCount()
    }

    func bootstrap() async {
        guard loggedIn else { return }
        await refreshAll()
    }

    func refreshAll() async {
        guard loggedIn, !loading else { return }
        loading = true
        errorMessage = nil
        defer { loading = false }

        let fetched = await api.fetchCars()
        if !fetched.isEmpty {
            cars = fetched
            if selectedCarId.isEmpty || !fetched.contains(where: { $0.carId == selectedCarId }) {
                selectedCarId = fetched.first?.carId ?? ""
                if let c = fetched.first { api.selectCar(c) }
            } else if let c = fetched.first(where: { $0.carId == selectedCarId }) {
                api.selectCar(c)
            }
        }
        if let s = await api.fetchStatus() {
            status = s
            SessionStore.statusCache = s.jsonString
            SessionStore.statusCacheAt = Date().timeIntervalSince1970
            let added = InfoCenter.observe(s)
            if !added.isEmpty { infoUnread = InfoCenter.unreadCount() }
        }
        if let loc = await api.fetchLocation() {
            location = loc
            var merged = status?.raw ?? [:]
            if let lat = loc["lat"] { merged["lat"] = lat }
            if let lng = loc["lng"] { merged["lng"] = lng }
            if let addr = loc["address"] { merged["address"] = addr }
            if let t = loc["gpsTime"] { merged["gpsTime"] = t }
            status = VehicleStatus(merged)
        }
        profile = await api.fetchUniProfile()
        if !SessionStore.carId.isEmpty {
            if let data = await api.ensureCarImage(carId: SessionStore.carId), let img = UIImage(data: data) {
                carImage = img
            } else if carImage == nil {
                // 网络车图接口失败/未登录时也展示 C281 官方外观回退图，避免只剩 SF Symbol。
                carImage = UIImage(named: "CarFallback")
            }
        }
        lastUpdated = Date()
        syncWidgetSnapshot()
    }

    /// 把车况、位置写入 App Group，主 App 不负责绘制小组件，只负责刷新快照。
    func syncWidgetSnapshot() {
        let s = status
        let loc = location ?? [:]
        func number(_ text: String?) -> Double? {
            guard let t = text else { return nil }
            let cleaned = t.components(separatedBy: CharacterSet(charactersIn: "0123456789.-").inverted).joined()
            return Double(cleaned)
        }
        func locDouble(_ keys: [String]) -> Double? {
            for key in keys {
                if let n = loc[key] as? NSNumber { return n.doubleValue }
                if let t = loc[key] as? String, let d = Double(t) { return d }
            }
            return nil
        }
        var snap = WidgetSnapshot()
        snap.updatedAt = (lastUpdated ?? Date()).timeIntervalSince1970
        snap.carName = carTitle
        snap.rangeKm = number(s?.range)
        snap.fuelLiters = number(s?.fuel)
        snap.fuelPercent = s?.fuelPercent
        snap.fuelEco = number(s?.fuelEco)
        snap.odometerKm = number(s?.odometer)
        snap.locked = s?.locked
        snap.engineOn = s?.engineOn
        snap.address = loc["address"] as? String ?? ""
        snap.latitude = locDouble(["lat", "latitude"])
        snap.longitude = locDouble(["lng", "lon", "longitude"])
        WidgetSnapshot.save(snap)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func selectCar(_ car: CarInfo) async {
        api.selectCar(car)
        selectedCarId = car.carId
        status = nil
        carImage = nil
        await refreshAll()
    }

    func logout() {
        SessionStore.clearSession()
        loggedIn = false
        cars = []
        selectedCarId = ""
        status = nil
        location = nil
        profile = UserProfile()
        carImage = nil
        infoUnread = 0
        WidgetSnapshot.clear()
        WidgetCenter.shared.reloadAllTimelines()
    }

    func onLoginSuccess() async {
        loggedIn = true
        await refreshAll()
    }

    func setTheme(_ mode: Int) {
        themeMode = mode
        SessionStore.themeMode = mode
    }

    func handleWidgetURL(_ url: URL) {
        guard url.scheme?.lowercased() == "chanpanel" else { return }
        let raw = url.pathComponents.last ?? url.host ?? ""
        guard let action = ControlAction(rawValue: raw) else { return }
        pendingWidgetAction = action
    }

    func updateAlias(_ alias: String) {
        guard !selectedCarId.isEmpty else { return }
        SessionStore.setAlias(selectedCarId, alias)
        objectWillChange.send()
    }

    func sendControl(_ action: ControlAction, temperature: String? = nil) async -> ControlOutcome {
        let outcome = await api.sendControl(action, temperature: temperature)
        if outcome.ok {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if let s = await api.fetchStatus() {
                status = s
                SessionStore.statusCache = s.jsonString
                SessionStore.statusCacheAt = Date().timeIntervalSince1970
                _ = InfoCenter.observe(s)
                infoUnread = InfoCenter.unreadCount()
            }
            syncWidgetSnapshot()
        }
        return outcome
    }
}
