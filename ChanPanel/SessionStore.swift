import Foundation

/// 本机会话与设置。所有 token、控车码、车辆别名只保存在本机。
enum SessionStore {
    private static let d = UserDefaults.standard

    // MARK: keys
    private enum K {
        static let openToken = "open_token"
        static let openRefresh = "open_refresh"
        static let secretKey = "open_secret"
        static let openExpire = "open_expire"
        static let vcsUid = "open_uid"
        static let xiaoanToken = "xiaoan_token"
        static let xiaoanRefresh = "xiaoan_refresh"
        static let xiaoanUid = "xiaoan_uid"
        static let xiaoanExpire = "xiaoan_expire"
        static let uniToken = "uni_token"
        static let uniAccess = "uni_access"
        static let uniRefresh = "uni_refresh"
        static let uniExpire = "uni_expire"
        static let uniNick = "uni_nick"
        static let uniAvatar = "uni_avatar"
        static let phone = "login_phone"
        static let carId = "current_car_id"
        static let carName = "current_car_name"
        static let vin = "current_vin"
        static let carsCache = "cars_cache"
        static let profileCache = "profile_cache"
        static let officialUid = "official_uid"
        static let controlPin = "control_pin"
        static let protocolMode = "control_protocol"
        static let lastOkProtocol = "last_ok_protocol"
        static let themeMode = "theme_mode"
        static let statusCache = "status_cache"
        static let statusCacheAt = "status_cache_at"
        static let avatarFile = "avatar_local_path"
        static let controlOrder = "control_order"
        static let controlWidths = "control_widths"
        static let lastOfficialUserId = "last_official_user_id"
    }

    // MARK: tokens
    static var openToken: String { get { d.string(forKey: K.openToken) ?? "" } set { d.set(newValue, forKey: K.openToken) } }
    static var openRefresh: String { get { d.string(forKey: K.openRefresh) ?? "" } set { d.set(newValue, forKey: K.openRefresh) } }
    static var secretKey: String { get { d.string(forKey: K.secretKey) ?? "" } set { d.set(newValue, forKey: K.secretKey) } }
    static var openExpire: Int64 { get { Int64(d.double(forKey: K.openExpire)) } set { d.set(Double(newValue), forKey: K.openExpire) } }
    static var vcsUid: String { get { d.string(forKey: K.vcsUid) ?? "" } set { d.set(newValue, forKey: K.vcsUid) } }

    static var xiaoanToken: String { get { d.string(forKey: K.xiaoanToken) ?? "" } set { d.set(newValue, forKey: K.xiaoanToken) } }
    static var xiaoanRefresh: String { get { d.string(forKey: K.xiaoanRefresh) ?? "" } set { d.set(newValue, forKey: K.xiaoanRefresh) } }
    static var xiaoanUid: String { get { d.string(forKey: K.xiaoanUid) ?? "" } set { d.set(newValue, forKey: K.xiaoanUid) } }
    static var xiaoanExpire: Int64 { get { Int64(d.double(forKey: K.xiaoanExpire)) } set { d.set(Double(newValue), forKey: K.xiaoanExpire) } }

    static var uniToken: String { get { d.string(forKey: K.uniToken) ?? "" } set { d.set(newValue, forKey: K.uniToken) } }
    static var uniAccess: String { get { d.string(forKey: K.uniAccess) ?? "" } set { d.set(newValue, forKey: K.uniAccess) } }
    static var uniRefresh: String { get { d.string(forKey: K.uniRefresh) ?? "" } set { d.set(newValue, forKey: K.uniRefresh) } }
    static var uniExpire: Int64 { get { Int64(d.double(forKey: K.uniExpire)) } set { d.set(Double(newValue), forKey: K.uniExpire) } }
    static var uniNick: String { get { d.string(forKey: K.uniNick) ?? "" } set { d.set(newValue, forKey: K.uniNick) } }
    static var uniAvatar: String { get { d.string(forKey: K.uniAvatar) ?? "" } set { d.set(newValue, forKey: K.uniAvatar) } }
    static var phone: String { get { d.string(forKey: K.phone) ?? "" } set { d.set(newValue, forKey: K.phone) } }

    static var carId: String { get { d.string(forKey: K.carId) ?? "" } set { d.set(newValue, forKey: K.carId) } }
    static var carName: String { get { d.string(forKey: K.carName) ?? "" } set { d.set(newValue, forKey: K.carName) } }
    static var vin: String { get { d.string(forKey: K.vin) ?? "" } set { d.set(newValue, forKey: K.vin) } }
    static var carsCache: String { get { d.string(forKey: K.carsCache) ?? "" } set { d.set(newValue, forKey: K.carsCache) } }
    static var profileCache: String { get { d.string(forKey: K.profileCache) ?? "" } set { d.set(newValue, forKey: K.profileCache) } }
    static var officialUid: String { get { d.string(forKey: K.officialUid) ?? "" } set { d.set(newValue, forKey: K.officialUid) } }

    static var controlPin: String {
        get {
            let cid = carId
            if !cid.isEmpty, let v = d.string(forKey: K.controlPin + "_" + cid) { return v }
            return d.string(forKey: K.controlPin) ?? ""
        }
        set {
            let cid = carId
            if !cid.isEmpty { d.set(newValue, forKey: K.controlPin + "_" + cid) }
            d.set(newValue, forKey: K.controlPin)
        }
    }

    /// 默认主页：0 仪表盘 / 1 云端控车 / 2 蓝牙控车 / 3 我的
    static var defaultPage: Int {
        get {
            let v = d.object(forKey: "default_page") as? Int ?? 1
            return (0...3).contains(v) ? v : 1
        }
        set { d.set(max(0, min(3, newValue)), forKey: "default_page") }
    }
    static var protocolMode: String { get { d.string(forKey: K.protocolMode) ?? "auto" } set { d.set(newValue, forKey: K.protocolMode) } }
    static var lastOkProtocol: String { get { d.string(forKey: K.lastOkProtocol) ?? "" } set { d.set(newValue, forKey: K.lastOkProtocol) } }
    static var themeMode: Int { get { d.integer(forKey: K.themeMode) } set { d.set(newValue, forKey: K.themeMode) } }
    static var statusCache: String { get { d.string(forKey: K.statusCache) ?? "" } set { d.set(newValue, forKey: K.statusCache) } }
    static var statusCacheAt: Double { get { d.double(forKey: K.statusCacheAt) } set { d.set(newValue, forKey: K.statusCacheAt) } }

    static var isLoggedIn: Bool {
        !openToken.isEmpty || !xiaoanToken.isEmpty || !uniToken.isEmpty
    }

    static var hasVCS: Bool { !openToken.isEmpty && !secretKey.isEmpty }

    static func clearSession() {
        let keys = [K.openToken, K.openRefresh, K.secretKey, K.openExpire, K.vcsUid,
                    K.xiaoanToken, K.xiaoanRefresh, K.xiaoanUid, K.xiaoanExpire,
                    K.uniToken, K.uniAccess, K.uniRefresh, K.uniExpire, K.uniNick, K.uniAvatar,
                    K.phone, K.carId, K.carName, K.vin, K.carsCache, K.profileCache,
                    K.officialUid, K.controlPin, K.statusCache, K.statusCacheAt]
        keys.forEach { d.removeObject(forKey: $0) }
        for key in d.dictionaryRepresentation().keys where key.hasPrefix(K.controlPin + "_") {
            d.removeObject(forKey: key)
        }
    }

    // MARK: car aliases
    static func aliasKey(_ carId: String) -> String { "alias_\(carId)" }
    static func aliasOf(_ carId: String) -> String { d.string(forKey: aliasKey(carId)) ?? "" }
    static func setAlias(_ carId: String, _ alias: String) {
        if alias.trimmingCharacters(in: .whitespaces).isEmpty { d.removeObject(forKey: aliasKey(carId)) }
        else { d.set(alias, forKey: aliasKey(carId)) }
    }

    // MARK: control tile layout
    static var controlOrder: [String] {
        get {
            if let a = d.stringArray(forKey: K.controlOrder), !a.isEmpty { return a }
            return ControlAction.defaultOrder.map { $0.rawValue }
        }
        set { d.set(newValue, forKey: K.controlOrder) }
    }

    static var controlWidths: [String: Int] {
        get { (d.dictionary(forKey: K.controlWidths) as? [String: Int]) ?? [:] }
        set { d.set(newValue, forKey: K.controlWidths) }
    }

    // MARK: local avatar
    static var localAvatarPath: String {
        get { d.string(forKey: K.avatarFile) ?? "" }
        set { d.set(newValue, forKey: K.avatarFile) }
    }
}
