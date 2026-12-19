import Foundation

/// 本机安全守护与点熄火消息。正常→异常时生成，同类 30 分钟内去重。
enum InfoCenter {
    static let kindSafety = "safety"
    static let kindIgnition = "ignition"

    private static let d = UserDefaults.standard
    private static let itemsKey = "info_center_items"
    private static let lastKey = "info_center_last"

    static func messages() -> [LocalMessage] {
        guard let s = d.string(forKey: itemsKey), let data = s.data(using: .utf8),
              let arr = try? JSONDecoder().decode([LocalMessage].self, from: data) else { return [] }
        return arr.sorted { $0.time > $1.time }
    }

    static func unreadCount(kind: String? = nil) -> Int {
        messages().filter { !$0.read && (kind == nil || $0.kind == kind) }.count
    }

    static func markAllRead() {
        let arr = messages().map { m -> LocalMessage in var x = m; x.read = true; return x }
        save(arr)
    }

    private static func save(_ arr: [LocalMessage]) {
        if let data = try? JSONEncoder().encode(arr), let s = String(data: data, encoding: .utf8) {
            d.set(s, forKey: itemsKey)
        }
    }

    private static func lastState() -> [String: Any] {
        guard let s = d.string(forKey: lastKey) else { return [:] }
        return jsonObject(s) ?? [:]
    }

    private static func saveLast(_ obj: [String: Any]) {
        d.set(stringify(obj), forKey: lastKey)
    }

    /// 返回新增的消息。
    @discardableResult
    static func observe(_ status: VehicleStatus) -> [LocalMessage] {
        var items = messages()
        var last = lastState()
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        var fresh: [(String, String, String)] = []

        func check(_ key: String, _ bad: Bool, _ title: String, _ detail: String) {
            if !bad { last[key] = false; return }
            if !(last[key] as? Bool ?? false) { fresh.append((kindSafety, title, detail)) }
            last[key] = true
        }

        if let locked = status.locked { check("lock", !locked, "车辆未上锁", "远程锁车，或确认钥匙已随身带走") }
        if let closed = status.windowsClosed { check("window", !closed, "车窗未关", "下雨或过夜前建议远程关窗") }
        if let open = status.sunroofOpen { check("sunroof", open, "天窗未关", "天窗开着容易进水，建议远程关闭") }
        if let open = status.trunkOpen { check("trunk", open, "后备箱未关", "确认行李已放置好并关闭尾门") }
        if let open = status.hoodOpen { check("hood", open, "引擎盖未关", "引擎盖未关会影响行车，请立即检查") }

        var tyres: [String] = []
        func tyre(_ name: String, _ v: Int) {
            if v >= 1 && v <= 179 { tyres.append("\(name) \(v) kPa 偏低") }
            else if v > 320 { tyres.append("\(name) \(v) kPa 偏高") }
        }
        tyre("左前", status.i("lfTyrePressure") ?? 0)
        tyre("右前", status.i("rfTyrePressure") ?? 0)
        tyre("左后", status.i("lrTyrePressure") ?? 0)
        tyre("右后", status.i("rrTyrePressure") ?? 0)
        check("tyre", !tyres.isEmpty, "胎压异常", tyres.joined(separator: "，"))

        let battery = status.d("batteryVoltage") ?? 0
        check("battery", battery >= 0.1 && battery <= 11.7, "电瓶电压偏低",
              String(format: "%.1f V，长时间停放可能打不着火", battery))
        if let kp = status.i("keyLowPower") { check("key", kp > 0, "车钥匙电量低", "尽快更换钥匙电池，避免无法感应解锁") }

        if let engine = status.i("engineStatus"), engine == 1 || engine == 2 {
            let prevEngine = (last["engine"] as? NSNumber)?.intValue ?? -1
            if prevEngine != engine {
                if prevEngine != -1 {
                    let title = engine == 1 ? "车辆已启动" : "车辆已熄火"
                    let detail = engine == 1 ? "发动机开始运转，若非本人操作请及时确认" : "发动机已停止，本次行程结束"
                    fresh.append((kindIgnition, title, detail))
                }
                last["engine"] = engine
            }
        }

        var nextId = items.map { $0.id }.max() ?? 0
        var added: [LocalMessage] = []
        for (kind, title, detail) in fresh {
            let dup = items.contains { $0.title == title && now - $0.time < 30 * 60 * 1000 }
            if dup { continue }
            nextId += 1
            let m = LocalMessage(id: nextId, kind: kind, title: title, detail: detail, time: now, read: false)
            items.append(m); added.append(m)
        }
        items = Array(items.sorted { $0.time > $1.time }.prefix(120))
        save(items)
        saveLast(last)
        return added
    }
}
