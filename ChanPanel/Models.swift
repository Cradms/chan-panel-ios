import Foundation

// MARK: - 车辆 / 账号

struct CarInfo: Codable, Identifiable, Hashable {
    var carId: String
    var carName: String
    var vin: String
    var plateNumber: String
    var seriesName: String
    var confName: String
    var img: String

    var id: String { carId }

    init(from dict: [String: Any]) {
        carId = Self.str(dict["carId"])
        carName = Self.str(dict["carName"])
        vin = Self.str(dict["vin"])
        plateNumber = Self.str(dict["plateNumber"])
        seriesName = Self.str(dict["seriesName"])
        confName = Self.str(dict["confName"])
        img = Self.str(dict["img"])
    }

    init(carId: String = "", carName: String = "", vin: String = "", plateNumber: String = "",
         seriesName: String = "", confName: String = "", img: String = "") {
        self.carId = carId
        self.carName = carName
        self.vin = vin
        self.plateNumber = plateNumber
        self.seriesName = seriesName
        self.confName = confName
        self.img = img
    }

    static func str(_ v: Any?) -> String {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }

    var displayName: String {
        if !carName.isEmpty { return carName }
        if !seriesName.isEmpty { return seriesName }
        if !plateNumber.isEmpty { return plateNumber }
        return "未命名车辆"
    }
}

struct UserProfile: Codable, Equatable {
    var mobile: String = ""
    var nickName: String = ""
    var avatarUrl: String = ""
    var userId: String = ""
}

// MARK: - 控车指令

enum ControlAction: String, CaseIterable, Identifiable {
    case lock, unlock, remoteStart, remoteStop
    case openWindows, closeWindows, windowSlit
    case openSunroof, closeSunroof
    case hornWhistle, flashLight, searchCar
    case openAir, closeAir, openTrunk, closeTrunk

    var id: String { rawValue }

    var label: String {
        switch self {
        case .lock: return "锁车"
        case .unlock: return "解锁"
        case .remoteStart: return "远程启动"
        case .remoteStop: return "熄火"
        case .openWindows: return "开车窗"
        case .closeWindows: return "关车窗"
        case .windowSlit: return "车窗微开"
        case .openSunroof: return "开天窗"
        case .closeSunroof: return "关天窗"
        case .hornWhistle: return "鸣笛"
        case .flashLight: return "闪灯"
        case .searchCar: return "寻车"
        case .openAir: return "开空调"
        case .closeAir: return "关空调"
        case .openTrunk: return "开后备箱"
        case .closeTrunk: return "关后备箱"
        }
    }

    var cmd: String {
        switch self {
        case .lock: return "LockDoor"
        case .unlock: return "UnLockDoor"
        case .remoteStart: return "OpenEngine"
        case .remoteStop: return "CloseEngine"
        case .openWindows: return "OpenWindow"
        case .closeWindows: return "CloseWindow"
        case .windowSlit: return "WindowSlit"
        case .openSunroof: return "OpenDormer"
        case .closeSunroof: return "CloseDormer"
        case .hornWhistle: return "Whistle"
        case .flashLight: return "FlashLight"
        case .searchCar: return "RemoteSearchCar"
        case .openAir: return "OpenAir"
        case .closeAir: return "CloseAir"
        case .openTrunk: return "OpenTrunk"
        case .closeTrunk: return "CloseTrunk"
        }
    }

    var path: String {
        switch self {
        case .lock: return "lockDoor"
        case .unlock: return "unLockDoor"
        case .remoteStart: return "openEngine"
        case .remoteStop: return "closeEngine"
        case .openWindows: return "openWindow"
        case .closeWindows: return "closeWindow"
        case .windowSlit: return "windowSlit"
        case .openSunroof: return "openDormer"
        case .closeSunroof: return "closeDormer"
        case .hornWhistle: return "whistle"
        case .flashLight: return "flashLight"
        case .searchCar: return "remoteSearchCar"
        case .openAir: return "openAir"
        case .closeAir: return "closeAir"
        case .openTrunk: return "openTrunk"
        case .closeTrunk: return "closeTrunk"
        }
    }

    var icon: String {
        switch self {
        case .lock: return "lock.fill"
        case .unlock: return "lock.open.fill"
        case .remoteStart: return "power"
        case .remoteStop: return "poweroff"
        case .openWindows: return "arrow.up.to.line"
        case .closeWindows: return "arrow.down.to.line"
        case .windowSlit: return "rectangle.split.3x1"
        case .openSunroof: return "sun.max.fill"
        case .closeSunroof: return "sun.min.fill"
        case .hornWhistle: return "megaphone.fill"
        case .flashLight: return "flashlight.on.fill"
        case .searchCar: return "location.fill"
        case .openAir: return "snowflake"
        case .closeAir: return "fanblades"
        case .openTrunk: return "suitcase.fill"
        case .closeTrunk: return "suitcase"
        }
    }

    /// 手机号/小安通道支持的 5 个指令。
    var xiaoanCode: String? {
        switch self {
        case .unlock: return "00"
        case .lock: return "01"
        case .openWindows: return "02"
        case .closeWindows: return "03"
        case .openTrunk: return "04"
        default: return nil
        }
    }

    /// 成对动作在主界面合并为一个双态开关，只保留左侧动作作为主键。
    var togglePrimary: ControlAction {
        switch self {
        case .unlock: return .lock
        case .remoteStop: return .remoteStart
        case .closeAir: return .openAir
        case .closeWindows: return .openWindows
        case .closeSunroof: return .openSunroof
        case .closeTrunk: return .openTrunk
        default: return self
        }
    }

    /// 当前主键对应的另一侧动作。
    var togglePartner: ControlAction? {
        switch self {
        case .lock: return .unlock
        case .remoteStart: return .remoteStop
        case .openAir: return .closeAir
        case .openWindows: return .closeWindows
        case .openSunroof: return .closeSunroof
        case .openTrunk: return .closeTrunk
        default: return nil
        }
    }

    static let defaultOrder: [ControlAction] = [
        .lock, .openAir, .remoteStart, .openWindows, .windowSlit,
        .openSunroof, .openTrunk, .flashLight, .hornWhistle, .searchCar
    ]
}

struct ControlOutcome {
    let ok: Bool
    let message: String
    let taskId: String
}

// MARK: - 官方消息 / 本机消息

struct OfficialMessage: Codable, Identifiable, Equatable {
    var id: String
    var stubId: String = ""
    var title: String
    var content: String
    var createdAt: String
    var typeName: String = ""
    var typePath: String = ""
    var read: Bool
    var jumpParam: String = ""
}

struct LocalMessage: Codable, Identifiable, Equatable {
    var id: Int
    var kind: String
    var title: String
    var detail: String
    var time: Int64
    var read: Bool
}

// MARK: - 车辆数据

struct OperationRecord: Identifiable, Equatable {
    var id: String
    var cmd: String
    var label: String
    var status: String
    var ok: Bool
    var result: String
    var sendTime: String
    var finishTime: String
    var user: String
}

struct Trip: Identifiable, Equatable {
    var id: String
    var startTime: String
    var endTime: String
    var startAddr: String
    var endAddr: String
    var mileage: Double
    var minutes: Double
    var avgSpeed: Double
    var score: Int
}

struct FuelTrendPoint: Identifiable, Equatable {
    var id: String { date }
    var date: String
    var label: String
    var value: Double?
}

struct FuelTrend: Equatable {
    var points: [FuelTrendPoint] = []
    var validValues: [Double] { points.compactMap { $0.value } }
    var average: Double? {
        let v = validValues
        return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }
    var latest: Double? { points.compactMap { $0.value }.last }
}

struct MediaItem: Identifiable, Equatable {
    var id: String
    var url: String
    var thumb: String
    var time: String
    var name: String
    var taskId: String
}

// MARK: - 车况快照

struct VehicleStatus {
    var raw: [String: Any]

    init(_ raw: [String: Any]) { self.raw = raw }

    static func int(_ v: Any?) -> Int? {
        if let i = v as? Int { return i }
        if let d = v as? Double { return Int(d) }
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String { return Int(s.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    static func double(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    func i(_ keys: String...) -> Int? {
        for k in keys { if let v = Self.int(raw[k]) { return v } }
        return nil
    }

    func d(_ keys: String...) -> Double? {
        for k in keys { if let v = Self.double(raw[k]) { return v } }
        return nil
    }

    func s(_ keys: String...) -> String? {
        for k in keys {
            if let v = raw[k] as? String, !v.isEmpty { return v }
            if let n = raw[k] as? NSNumber { return n.stringValue }
        }
        return nil
    }

    var locked: Bool? {
        guard let v = i("passengerDoorLock", "doorLock", "lockStatus") else { return nil }
        return v == 0
    }

    var engineOn: Bool? {
        guard let v = i("engineStatus") else { return nil }
        return v == 1
    }

    var windowsClosed: Bool? {
        let keys = ["diverWindow", "passengerWindow", "leftFrontDoorrWindow",
                    "leftRearDoorrWindow", "rightFrontDoorrWindow", "rightRearWindow"]
        var seen = false
        for k in keys {
            if let v = Self.int(raw[k]) {
                seen = true
                if v != 0 { return false }
            }
        }
        return seen ? true : nil
    }

    var sunroofOpen: Bool? { i("sunroof").map { $0 > 0 } }
    var trunkOpen: Bool? { i("trunk").map { $0 > 0 } }
    var hoodOpen: Bool? { i("hood").map { $0 > 0 } }

    var acOn: Bool? {
        if let s = s("air.status", "airStatus", "acStatus") {
            if let n = Int(s) { return n != 0 }
            if s == "true" { return true }
            if s == "false" { return false }
        }
        if let v = i("airConditioningStatus", "acStatus") { return v != 0 }
        return nil
    }

    var acTemperature: String {
        if let v = d("airConditioningSetTemperature", "setTemperature") { return String(format: "%.0f", v) }
        return "--"
    }

    var acWind: String {
        if let v = i("airConditioningWindLevel", "windLevel") { return "\(v)" }
        return ""
    }

    var range: String {
        if let v = d("remainedOilMile", "range", "remainRange") { return String(format: "%.0f", v) }
        return "--"
    }

    var fuel: String {
        if let v = d("fuelLeftover", "fuel") { return String(format: "%.0f", v) }
        return "--"
    }

    /// 优先后端百分比，缺失时按 C281/common 参数 53L 估算。
    var fuelPercent: Int? {
        if let v = d("fuelPercent", "fuelPct", "oilPercent", "oilPct") {
            return max(0, min(100, Int(v.rounded())))
        }
        guard let f = d("fuelLeftover", "fuel"), f > 0 else { return nil }
        return max(0, min(100, Int((f / 53.0 * 100).rounded())))
    }

    var fuelPercentIsEstimated: Bool {
        d("fuelPercent", "fuelPct", "oilPercent", "oilPct") == nil
    }

    var odometer: String {
        if let v = d("totalOdometer", "odometer") { return String(format: "%.0f", v) }
        return "--"
    }

    var fuelEco: String {
        if let v = d("fuelConsumption100km", "fuelConsumption") { return String(format: "%.1f", v) }
        return "--"
    }

    var waterTemp: String {
        if let v = d("engineWaterTemp") { return String(format: "%.0f", v) }
        return "--"
    }

    var battery: String {
        if let v = d("batteryVoltage") { return String(format: "%.1f", v) }
        return "--"
    }

    var keyPower: String {
        if let v = i("keyLowPower") { return v > 0 ? "低" : "正常" }
        if let v = i("keyBatteryLevel", "keyPower") { return "\(v)%" }
        return "--"
    }

    var pm25: String {
        if let v = d("pm25") { return String(format: "%.0f", v) }
        return "--"
    }

    var inTemp: String {
        if let v = d("inTemperature", "interiorTemp", "insideTemp") { return String(format: "%.0f", v) }
        return "--"
    }

    var outTemp: String {
        if let v = d("environmentalTemp", "outTemperature") { return String(format: "%.0f", v) }
        return "--"
    }

    var tyreFront: String {
        let l = i("lfTyrePressure") ?? 0
        let r = i("rfTyrePressure") ?? 0
        if l == 0 && r == 0 { return "--" }
        return "\(l) / \(r)"
    }

    var tyreRear: String {
        let l = i("lrTyrePressure") ?? 0
        let r = i("rrTyrePressure") ?? 0
        if l == 0 && r == 0 { return "--" }
        return "\(l) / \(r)"
    }

    var lat: Double? { d("lat", "latitude", "gpsLat") }
    var lng: Double? { d("lng", "longitude", "gpsLng") }
    var terminalTime: String { s("terminalTime", "updateTime", "gpsTime") ?? "" }

    var jsonString: String {
        if let data = try? JSONSerialization.data(withJSONObject: raw, options: []),
           let s = String(data: data, encoding: .utf8) { return s }
        return "{}"
    }

    static func parse(_ text: String) -> VehicleStatus? {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return VehicleStatus(obj)
    }
}

// MARK: - JSON helpers

func jsonObject(_ text: String) -> [String: Any]? {
    guard let d = text.data(using: .utf8),
          let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
    return o
}

func jsonArray(_ text: String) -> [[String: Any]]? {
    guard let d = text.data(using: .utf8),
          let o = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return nil }
    return o
}

func stringify(_ obj: Any) -> String {
    guard JSONSerialization.isValidJSONObject(obj),
          let d = try? JSONSerialization.data(withJSONObject: obj, options: []),
          let s = String(data: d, encoding: .utf8) else { return "{}" }
    return s
}
