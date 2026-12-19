import Foundation
import UIKit

/// 长安车联网 iOS 客户端接口层。
/// 三条通道：open.iov（VCS-HMAC 全功能）、m.iov（小安/引力域只读）、incallapi（授权与操作记录）。
final class ChanAPI {
    static let shared = ChanAPI()

    static let openHost = "https://open.iov.changan.com.cn"
    static let miHost = "https://m.iov.changan.com.cn"
    static let incallHost = "https://incallapi.changan.com.cn"

    static let clientId = "b235afd313004785bfde580c188c47bb"
    static let clientSecret = "YjIzNWFmZDMxMzAwNDc4NQ=="
    static let nonce = "WYYL"
    static let xiaoanClientId = "2c918082632162010163388048d60158"

    private var openToken: String { SessionStore.openToken }
    private var secretKey: String { SessionStore.secretKey }
    private var carId: String { SessionStore.carId }

    private func nowMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    private func makeURL(_ base: String, _ path: String, _ query: [(String, String)] = []) -> String {
        if query.isEmpty { return base + path }
        return base + path + "?" + Crypto.queryString(query)
    }

    private func escapeJSON(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    // MARK: - 签名

    private func signBasic(_ pairs: [(String, String)]) -> String {
        var map: [String: String] = [:]
        for p in pairs { map[p.0] = p.1 }
        map["appKey"] = Self.clientSecret
        map.removeValue(forKey: "sign")
        let raw = map.keys.sorted().map { "\($0)=\(map[$0] ?? "")&" }.joined()
        return Crypto.sha256Hex(raw).uppercased()
    }

    private func vcsSign(method: String, path: String, query: [(String, String)]?,
                         body: String?, headers: [(String, String)], timestampMs: Int64,
                         secret: String) -> String {
        let sorted = headers.sorted { $0.0.lowercased() < $1.0.lowercased() }
        let headerStr = sorted.map { "\($0.0.lowercased()):\($0.1)\n" }.joined()
        var canonical = "\(method.uppercased())\n\(path)\n"
        if let q = query, !q.isEmpty {
            canonical += Crypto.queryString(q) + "\n"
        } else {
            canonical += "\n"
        }
        canonical += headerStr
        canonical += "\n" + Crypto.sha256Hex(body ?? "")
        let hashed = Crypto.sha256Hex(canonical)
        let toSign = "VCS-HMAC-SHA256\n\(timestampMs)\n\(hashed)"
        return "VCS-HMAC-SHA256 Signature=" + Crypto.hmacSHA256Hex(key: secret, data: toSign)
    }

    private func vcsHeaders(extraToken: Bool = false) -> ([(String, String)], Int64) {
        let ts = nowMs()
        var h: [(String, String)] = [
            ("X-VCS-User-Access-Token", openToken),
            ("X-VCS-Timestamp", "\(ts)"),
            ("X-VCS-Nonce", Self.nonce)
        ]
        if extraToken { h.append(("X-VCS-Token", openToken)) }
        return (h, ts)
    }

    private func headerDict(_ pairs: [(String, String)]) -> [String: String] {
        var d: [String: String] = [:]
        for p in pairs { d[p.0] = p.1 }
        return d
    }

    // MARK: - 基础请求

    func postFormSigned(_ path: String, _ params: [(String, String)]) async -> String {
        var p = params
        p.append(("timestamp", String(Int64(Date().timeIntervalSince1970))))
        p.append(("nonce", Self.nonce))
        let sign = signBasic(p)
        p.append(("sign", sign))
        let body = HTTP.formBody(p)
        let headers = ["Content-Type": "application/x-www-form-urlencoded; charset=UTF-8"]
        let r = await HTTP.send(url: Self.openHost + path, method: "POST", headers: headers, body: body)
        return r?.text ?? ""
    }

    func postForm(_ path: String, _ params: [(String, String)]) async -> String {
        let body = HTTP.formBody(params)
        let headers = ["Content-Type": "application/x-www-form-urlencoded; charset=UTF-8"]
        let r = await HTTP.send(url: Self.openHost + path, method: "POST", headers: headers, body: body)
        return r?.text ?? ""
    }

    func postPlainFormAt(_ host: String, _ path: String, _ params: [(String, String)]) async -> String {
        let body = HTTP.formBody(params)
        let headers = ["Content-Type": "application/x-www-form-urlencoded; charset=UTF-8"]
        let r = await HTTP.send(url: host + path, method: "POST", headers: headers, body: body)
        return r?.text ?? ""
    }

    func getSigned(_ path: String, _ query: [(String, String)]) async -> String {
        var q = query
        q.append(("timestamp", String(Int64(Date().timeIntervalSince1970))))
        q.append(("nonce", Self.nonce))
        let sign = signBasic(q)
        let url = Self.openHost + path + "?" + Crypto.queryString(q) + "&sign=" + Crypto.urlEncode(sign)
        let r = await HTTP.send(url: url)
        return r?.text ?? ""
    }

    func postFormForBytes(_ path: String, _ params: [(String, String)],
                          extra: [(String, String)] = []) async -> (String?, Data?) {
        var p = params
        p.append(("timestamp", String(Int64(Date().timeIntervalSince1970))))
        p.append(("nonce", Self.nonce))
        let sign = signBasic(p)
        var bodyPairs = p + extra
        bodyPairs.append(("sign", sign))
        let headers = ["Content-Type": "application/x-www-form-urlencoded; charset=UTF-8"]
        let r = await HTTP.send(url: Self.openHost + path, method: "POST", headers: headers,
                                body: HTTP.formBody(bodyPairs))
        return (r?.headers["qrcode_id"], r?.data)
    }

    // MARK: - VCS 请求

    private func vcsPostJSONOnce(_ path: String, _ json: String) async -> String {
        let (headers, ts) = vcsHeaders()
        let auth = vcsSign(method: "POST", path: path, query: nil, body: json, headers: headers,
                           timestampMs: ts, secret: secretKey)
        var h = headerDict(headers)
        h["Authorization"] = auth
        h["Content-Type"] = "application/json; charset=utf-8"
        let r = await HTTP.send(url: Self.openHost + path, method: "POST", headers: h, body: Data(json.utf8))
        return r?.text ?? ""
    }

    private func vcsPostFormOnce(_ path: String, _ form: [(String, String)]) async -> String {
        let bodyStr = Crypto.queryString(form)
        let (headers, ts) = vcsHeaders()
        let auth = vcsSign(method: "POST", path: path, query: nil, body: bodyStr, headers: headers,
                           timestampMs: ts, secret: secretKey)
        var h = headerDict(headers)
        h["Authorization"] = auth
        h["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8"
        let r = await HTTP.send(url: Self.openHost + path, method: "POST", headers: h, body: Data(bodyStr.utf8))
        return r?.text ?? ""
    }

    private func vcsGetOnce(_ path: String, _ query: [(String, String)], extraToken: Bool) async -> String {
        let (headers, ts) = vcsHeaders(extraToken: extraToken)
        let auth = vcsSign(method: "GET", path: path, query: query, body: nil, headers: headers,
                           timestampMs: ts, secret: secretKey)
        var h = headerDict(headers)
        h["Authorization"] = auth
        let r = await HTTP.send(url: makeURL(Self.openHost, path, query), method: "GET", headers: h)
        return r?.text ?? ""
    }

    private func isVcsExpired(_ body: String) -> Bool {
        body.contains("\"code\":46000") || body.contains("\"statusCode\":46000")
    }

    func postJsonVcs(_ path: String, _ json: String) async -> String {
        let first = await vcsPostJSONOnce(path, json)
        if isVcsExpired(first), await refreshOpenToken() { return await vcsPostJSONOnce(path, json) }
        return first
    }

    func postFormVcs(_ path: String, _ form: [(String, String)]) async -> String {
        let first = await vcsPostFormOnce(path, form)
        if isVcsExpired(first), await refreshOpenToken() { return await vcsPostFormOnce(path, form) }
        return first
    }

    func getVcs(_ path: String, _ query: [(String, String)], extraToken: Bool = false) async -> String {
        let first = await vcsGetOnce(path, query, extraToken: extraToken)
        if isVcsExpired(first), await refreshOpenToken() { return await vcsGetOnce(path, query, extraToken: extraToken) }
        return first
    }

    // MARK: - 登录 / 令牌

    private func saveOpenToken(_ resp: String) -> Bool {
        guard let root = jsonObject(resp) else { return false }
        let at = root["access_token"] as? String ?? ""
        if at.isEmpty { return false }
        SessionStore.openToken = at
        SessionStore.openRefresh = root["refresh_token"] as? String ?? ""
        SessionStore.secretKey = root["secret_key"] as? String ?? ""
        SessionStore.vcsUid = root["uid"] as? String ?? ""
        let exp = (root["expires_in"] as? NSNumber)?.doubleValue ?? 0
        SessionStore.openExpire = Int64(Date().timeIntervalSince1970 + exp)
        return true
    }

    func exchangeToken(_ code: String) async -> Bool {
        let resp = await postForm("/oauth/token", [
            ("client_id", Self.clientId), ("client_secret", Self.clientSecret),
            ("grant_type", "authorization_code"), ("redict_uri", ""), ("code", code)
        ])
        return saveOpenToken(resp)
    }

    func refreshOpenToken() async -> Bool {
        if SessionStore.openRefresh.isEmpty { return false }
        let resp = await postForm("/oauth/token", [
            ("client_id", Self.clientId), ("client_secret", Self.clientSecret),
            ("grant_type", "refresh_token"), ("redict_uri", ""),
            ("refresh_token", SessionStore.openRefresh)
        ])
        return saveOpenToken(resp)
    }

    @MainActor
    func requestQrCode() async -> (String, Data)? {
        let device = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
        let params: [(String, String)] = [
            ("client_id", Self.clientId), ("device_id", device),
            ("size", "L"), ("state", "OPPOWATCH")
        ]
        let (qid, data) = await postFormForBytes("/oauth/api/qrcode/generate", params,
                                                extra: [("appCode", "usercenter")])
        guard let q = qid, !q.isEmpty, let d = data, !d.isEmpty else { return nil }
        return (q, d)
    }

    func pollQrStatus(_ qrId: String) async -> String {
        let resp = await getSigned("/oauth/api/qrcode/getQrcodeStatusNoBackend", [("qrcodeId", qrId)])
        guard let root = jsonObject(resp), (root["code"] as? NSNumber)?.intValue == 0 else { return "unauthorized" }
        var data: [String: Any]?
        if let d = root["data"] as? [String: Any] { data = d }
        else if let s = root["data"] as? String { data = jsonObject(s.replacingOccurrences(of: "\\", with: "")) }
        guard let dd = data else { return "unauthorized" }
        switch dd["result"] as? String ?? "" {
        case "authorized":
            let code = dd["code"] as? String ?? ""
            return await exchangeToken(code) ? "authorized" : "token_fail"
        case "scanned": return "scanned"
        default: return "unauthorized"
        }
    }

    /// 用 m.iov / CAC token 自助授权，换 VCS 全功能通道。返回 nil 表示成功。
    func authorizeByTokenDetail(_ mToken: String) async -> String? {
        if mToken.isEmpty { return "缺少登录凭证" }
        guard let (qid, _) = await requestQrCode() else { return "获取授权二维码失败" }
        let resp = await postPlainFormAt(Self.incallHost, "/oauth/api/qrcode/authorize",
                                         [("token", mToken), ("qrcodeId", qid)])
        guard let root = jsonObject(resp), let code = root["data"] as? String, !code.isEmpty else {
            return "授权码换取失败"
        }
        return await exchangeToken(code) ? nil : "授权令牌换取失败"
    }

    func authorizeByXiaoanToken() async -> String? {
        await authorizeByTokenDetail(SessionStore.xiaoanToken)
    }

    // MARK: - 引力域手机号登录

    func sendUniSms(phone: String, graphicsKey: String, graphicsCode: String) async -> String? {
        let r = await UniAuth.sendSmsCodeWithCaptcha(phone: phone, graphicsKey: graphicsKey, graphicsCode: graphicsCode)
        if r.contains("\"code\":0") || r.contains("code=0") || r.contains("操作成功") { return nil }
        return String(r.prefix(160))
    }

    func loginUni(phone: String, code: String) async -> String? {
        let resp = await UniAuth.loginBySmsCode(phone: phone, smsCode: code)
        let token = Self.firstMatch(in: resp, pattern: "\"token\"\\s*:\\s*\"([^\"]+)\"") ?? ""
        if !token.hasPrefix("user:token:") { return String(resp.prefix(220)) }
        SessionStore.uniToken = token
        SessionStore.phone = phone
        if let cac = await UniAuth.getCacToken(uniToken: token) {
            let at = cac["accessToken"] as? String ?? ""
            if !at.isEmpty {
                SessionStore.uniAccess = at
                SessionStore.uniRefresh = cac["refreshToken"] as? String ?? ""
                let exp = (cac["expiresIn"] as? NSNumber)?.doubleValue ?? 3600
                SessionStore.uniExpire = Int64(Date().timeIntervalSince1970 + exp)
            }
        }
        if let prof = await UniAuth.fetchProfile(uniToken: token) {
            let nick = (prof["nickname"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            if !nick.isEmpty { SessionStore.uniNick = nick }
            let avatar = prof["avatar"] as? String ?? ""
            if !avatar.isEmpty { SessionStore.uniAvatar = UniAuth.avatarURL(avatar) }
        }
        let cacToken = SessionStore.uniAccess
        if !cacToken.isEmpty { _ = await authorizeByTokenDetail(cacToken) }
        _ = await fetchCars()
        return nil
    }

    func fetchUniProfile() async -> UserProfile {
        var p = UserProfile()
        p.mobile = SessionStore.phone
        p.nickName = SessionStore.uniNick
        p.avatarUrl = SessionStore.uniAvatar
        p.userId = SessionStore.vcsUid
        if !SessionStore.uniToken.isEmpty {
            if let prof = await UniAuth.fetchProfile(uniToken: SessionStore.uniToken) {
                let nick = (prof["nickname"] as? String ?? "").trimmingCharacters(in: .whitespaces)
                if !nick.isEmpty { SessionStore.uniNick = nick; p.nickName = nick }
                let avatar = prof["avatar"] as? String ?? ""
                if !avatar.isEmpty { SessionStore.uniAvatar = UniAuth.avatarURL(avatar); p.avatarUrl = SessionStore.uniAvatar }
            }
        }
        let cac = await freshCacToken()
        if !cac.isEmpty, let info = await UniAuth.fetchUserInfo(cacToken: cac) {
            let mobile = info["mobile"] as? String ?? ""
            if !mobile.isEmpty { p.mobile = mobile }
            let nick = info["nickName"] as? String ?? ""
            if !nick.isEmpty && p.nickName.isEmpty { p.nickName = nick }
        }
        if let data = try? JSONEncoder().encode(p), let s = String(data: data, encoding: .utf8) {
            SessionStore.profileCache = s
        }
        return p
    }

    // MARK: - 小安手机号登录

    private func baseXiaoanParams(token: String = "") -> [(String, String)] {
        [("token", token), ("isNev", "0"), ("type", "0")]
    }

    func freshCacToken() async -> String {
        let now = Int64(Date().timeIntervalSince1970)
        if !SessionStore.uniAccess.isEmpty && now < SessionStore.uniExpire - 60 { return SessionStore.uniAccess }
        guard !SessionStore.uniToken.isEmpty else { return "" }
        if let jo = await UniAuth.getCacToken(uniToken: SessionStore.uniToken) {
            let at = jo["accessToken"] as? String ?? ""
            if !at.isEmpty {
                SessionStore.uniAccess = at
                SessionStore.uniRefresh = jo["refreshToken"] as? String ?? ""
                let exp = (jo["expiresIn"] as? NSNumber)?.doubleValue ?? 3600
                SessionStore.uniExpire = Int64(Date().timeIntervalSince1970 + exp)
                return at
            }
        }
        return SessionStore.uniAccess
    }

    func readParams() async -> [(String, String)] {
        var token = SessionStore.xiaoanToken
        if !SessionStore.uniToken.isEmpty {
            let cac = await freshCacToken()
            if !cac.isEmpty { token = cac }
        }
        return [("token", token), ("isNev", "0"), ("type", "0")]
    }

    private func xiaoanHeaders() -> [String: String] {
        ["vcs-app-id": "inCall", "charset": "utf-8",
         "content-type": "application/x-www-form-urlencoded"]
    }

    private func xiaoanGet(_ path: String, _ query: [(String, String)]) async -> String {
        let r = await HTTP.send(url: makeURL(Self.miHost, path, query), method: "GET", headers: xiaoanHeaders())
        return r?.text ?? ""
    }

    private func xiaoanPost(_ path: String, _ form: [(String, String)]) async -> String {
        let r = await HTTP.send(url: Self.miHost + path, method: "POST", headers: xiaoanHeaders(),
                                body: HTTP.formBody(form))
        return r?.text ?? ""
    }

    func sendXiaoanCode(_ phone: String) async -> Bool {
        var form = baseXiaoanParams()
        form.append(("mobile", phone))
        let resp = await xiaoanPost("/app2/api/user/login/code", form)
        return (jsonObject(resp)?["code"] as? NSNumber)?.intValue == 0
    }

    func loginXiaoan(phone: String, code: String) async -> String? {
        let form: [(String, String)] = [
            ("phone", phone), ("verifyCode", code), ("needToken", "false"),
            ("isNev", "0"), ("type", "0")
        ]
        let resp = await xiaoanPost("/app2/api/v2/user/login", form)
        guard let root = jsonObject(resp), (root["code"] as? NSNumber)?.intValue == 0 else {
            return (jsonObject(resp)?["msg"] as? String) ?? "登录失败"
        }
        guard let data = root["data"] as? [String: Any] else { return "登录返回无数据" }
        let token = data["token"] as? String ?? ""
        if token.isEmpty { return "未取得 token" }
        SessionStore.xiaoanToken = token
        SessionStore.xiaoanRefresh = data["refreshToken"] as? String ?? ""
        SessionStore.xiaoanUid = data["userId"] as? String ?? ""
        let exp = (data["expiresIn"] as? NSNumber)?.doubleValue ?? (data["expires_in"] as? NSNumber)?.doubleValue ?? 3600
        SessionStore.xiaoanExpire = Int64(Date().timeIntervalSince1970 + exp)
        SessionStore.phone = phone
        _ = await authorizeByXiaoanToken()
        _ = await fetchCars()
        return nil
    }

    // MARK: - 车辆

    private func carsFromArray(_ arr: [[String: Any]]) -> [CarInfo] {
        arr.map { CarInfo(from: $0) }.filter { !$0.carId.isEmpty }
    }

    func fetchCars() async -> [CarInfo] {
        // 1) VCS 新接口
        if SessionStore.hasVCS {
            let resp = await getVcs("/openc-apigw/baseMeta/api/v1/car/getCarListByBrandCode",
                                    [("brandCode", "CHANGAN")], extraToken: true)
            if let root = jsonObject(resp), (root["code"] as? NSNumber)?.intValue == 0,
               let arr = root["data"] as? [[String: Any]], !arr.isEmpty {
                let cars = carsFromArray(arr)
                saveCars(cars)
                return cars
            }
            // 2) 旧接口
            let fallback = await postFormSigned("/open/api/v1.0/car/getList", [
                ("accessToken", openToken), ("pageSize", "10"), ("pageIndex", "1")
            ])
            if let root = jsonObject(fallback), (root["statusCode"] as? NSNumber)?.intValue == 0,
               let arr = root["data"] as? [[String: Any]], !arr.isEmpty {
                let cars = carsFromArray(arr)
                saveCars(cars)
                return cars
            }
        }
        // 3) 小安 / 引力域只读接口
        let resp = await xiaoanGet("/app2/api/user/cars", await readParams())
        if let root = jsonObject(resp), let arr = root["data"] as? [[String: Any]] {
            let cars = carsFromArray(arr)
            saveCars(cars)
            return cars
        }
        return cachedCars()
    }

    private func saveCars(_ cars: [CarInfo]) {
        if let data = try? JSONEncoder().encode(cars), let s = String(data: data, encoding: .utf8) {
            SessionStore.carsCache = s
        }
        if SessionStore.carId.isEmpty, let first = cars.first {
            SessionStore.carId = first.carId
            SessionStore.carName = first.displayName
            SessionStore.vin = first.vin
        }
    }

    func cachedCars() -> [CarInfo] {
        guard let data = SessionStore.carsCache.data(using: .utf8),
              let cars = try? JSONDecoder().decode([CarInfo].self, from: data) else { return [] }
        return cars
    }

    func selectCar(_ car: CarInfo) {
        SessionStore.carId = car.carId
        SessionStore.carName = car.displayName
        SessionStore.vin = car.vin
    }

    func fetchOfficialUserId() async -> String {
        let resp = await postFormSigned("/open/api/v1.0/user/getUserInfo", [("accessToken", openToken)])
        if let root = jsonObject(resp), let d = root["data"] as? [String: Any] {
            let uid = d["userId"] as? String ?? ""
            if !uid.isEmpty { SessionStore.officialUid = uid; return uid }
        }
        return SessionStore.officialUid
    }

    func fetchProtocolType() async -> String {
        let resp = await getVcs("/openc-apigw/vot-api-server/api/v1/product/getProtocolTypeByCarId",
                                [("carId", carId)])
        guard let root = jsonObject(resp) else { return "" }
        if let s = root["data"] as? String { return s }
        if let n = root["data"] as? NSNumber { return n.stringValue }
        if let d = root["data"] as? [String: Any] {
            return d["protocolType"] as? String ?? d["protocolVer"] as? String ?? d["type"] as? String ?? ""
        }
        return ""
    }

    // MARK: - 车况

    private func dataObject(_ root: [String: Any]) -> [String: Any]? {
        if let d = root["data"] as? [String: Any] { return d }
        if let s = root["data"] as? String {
            let cleaned = s.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "\"{", with: "{")
                .replacingOccurrences(of: "}\"", with: "}")
            return jsonObject(cleaned)
        }
        return nil
    }

    func fetchStatus() async -> VehicleStatus? {
        if SessionStore.hasVCS, !carId.isEmpty {
            let resp = await postFormVcs("/openc-apigw/shtu/api/v2/open/car/get-car-condition-map",
                                         [("carId", carId)])
            if let root = jsonObject(resp), (root["code"] as? NSNumber)?.intValue == 0,
               let d = root["data"] as? [String: Any], !d.isEmpty {
                return VehicleStatus(d)
            }
        }
        if !carId.isEmpty {
            var form = await readParams()
            form.append(("carId", carId))
            form.append(("keys", "*"))
            let resp = await xiaoanPost("/app2/api/car/data", form)
            if let root = jsonObject(resp), (root["code"] as? NSNumber)?.intValue == 0,
               let d = root["data"] as? [String: Any], !d.isEmpty {
                return VehicleStatus(d)
            }
        }
        if let cached = VehicleStatus.parse(SessionStore.statusCache) { return cached }
        return nil
    }

    func fetchLocation() async -> [String: Any]? {
        guard !carId.isEmpty else { return nil }
        var q = await readParams()
        q.append(("carId", carId))
        q.append(("mapType", "GCJ02"))
        let resp = await xiaoanGet("/app2/api/car/location", q)
        guard let root = jsonObject(resp), let d = root["data"] as? [String: Any] else { return nil }
        return d
    }

    // MARK: - 控车

    func sendControl(_ action: ControlAction, temperature: String? = nil) async -> ControlOutcome {
        if SessionStore.hasVCS && !carId.isEmpty {
            return await sendVcs(action, temperature: temperature)
        }
        if !SessionStore.xiaoanToken.isEmpty {
            return await sendXiaoan(action)
        }
        return ControlOutcome(ok: false, message: "请先登录", taskId: "")
    }

    private func sendVcs(_ action: ControlAction, temperature: String?) async -> ControlOutcome {
        let args: String
        if action == .openAir, let t = temperature, !t.isEmpty {
            args = "{\"temperature\":\"\(t)\"}"
        } else {
            args = "{}"
        }
        let body = "{\"mapArgsJson\":\"\(escapeJSON(args))\",\"senderType\":\"APP\",\"cmd\":\"\(action.cmd)\",\"carId\":\"\(carId)\"}"
        let path = "/openc-apigw/vrtm-agent/api/v2/open/car-control/\(action.path)"
        let resp = await postJsonVcs(path, body)
        guard let root = jsonObject(resp) else { return ControlOutcome(ok: false, message: "网络异常，指令未下发", taskId: "") }
        let code = (root["code"] as? NSNumber)?.intValue ?? -1
        if code != 0 {
            return ControlOutcome(ok: false, message: "「\(action.label)」下发失败(\(code))：\(root["msg"] as? String ?? "")", taskId: "")
        }
        var taskId = ""
        if let d = root["data"] as? [String: Any] { taskId = d["taskId"] as? String ?? "" }
        else if let s = root["data"] as? String { taskId = s }
        if taskId.isEmpty { return ControlOutcome(ok: false, message: "「\(action.label)」未返回 taskId", taskId: "") }
        return await pollVcs(action, taskId: taskId)
    }

    private func pollVcs(_ action: ControlAction, taskId: String) async -> ControlOutcome {
        let deadline = Date().addingTimeInterval(60)
        var first = true
        while Date() < deadline {
            if !first { try? await Task.sleep(nanoseconds: 3_000_000_000) }
            first = false
            let resp = await getVcs("/openc-apigw/vrtm-agent/api/v2/open/car-control/get-control-result",
                                    [("taskId", taskId)])
            guard let root = jsonObject(resp) else { return ControlOutcome(ok: false, message: "结果解析失败", taskId: taskId) }
            let code = (root["code"] as? NSNumber)?.intValue ?? -1
            if code != 0 {
                if code == 3002 { continue }
                return ControlOutcome(ok: false, message: "「\(action.label)」查询失败(\(code))：\(root["msg"] as? String ?? "")", taskId: taskId)
            }
            guard let data = dataObject(root) else { continue }
            let status = (data["cmdStatus"] as? String ?? "").lowercased()
            if status == "initialized" || status == "running" { continue }
            if status == "completed" { return ControlOutcome(ok: true, message: "「\(action.label)」执行成功", taskId: taskId) }
            let msg = data["msg"] as? String ?? ""
            if msg.contains("已处于") || msg.contains("已经处于") || msg.contains("已经是") {
                return ControlOutcome(ok: true, message: "「\(action.label)」\(msg)", taskId: taskId)
            }
            return ControlOutcome(ok: false, message: "「\(action.label)」执行失败：\(msg)（\(status)）", taskId: taskId)
        }
        return ControlOutcome(ok: false, message: "「\(action.label)」执行超时", taskId: taskId)
    }

    private func sendXiaoan(_ action: ControlAction) async -> ControlOutcome {
        guard let code = action.xiaoanCode else {
            return ControlOutcome(ok: false, message: "该指令需要引力域通道（扫码或引力域手机号登录）", taskId: "")
        }
        return await sendXiaoanRaw(code: code, type: "0", label: action.label)
    }

    /// 远程全景拍照：有引力域开放账号时优先走免 PIN 的 VCS；无 PIN 车不再强制弹控车码。
    func sendPhotograph() async -> ControlOutcome {
        if SessionStore.xiaoanToken.isEmpty && SessionStore.uniToken.isEmpty {
            return ControlOutcome(ok: false, message: "请先登录引力域或小安账号后远程拍照", taskId: "")
        }
        if SessionStore.hasVCS {
            let vcs = await sendVcsPhotograph()
            if vcs.ok { return vcs }
        }
        if SessionStore.controlPin.isEmpty {
            // 车端未设置控车码：不拦在前端，尝试开放平台免密路径与 m.iov 无 PIN 载荷。
            return await sendXiaoanRaw(code: "0", type: "photograph", label: "拍照",
                                       successMessage: "拍照指令已下发，约 30 秒后可刷新查看",
                                       allowEmptyPin: true)
        }
        return await sendXiaoanRaw(code: "0", type: "photograph", label: "拍照",
                                   successMessage: "拍照指令已下发，约 30 秒后可刷新查看")
    }

    /// 参考长安车控 4.7.3 的开放平台免 PIN 路径（m1mgmtlj）：POST car-control/<cmd>，不带 pin/pinVerifyCode。
    private func sendVcsPhotograph() async -> ControlOutcome {
        guard !carId.isEmpty else { return ControlOutcome(ok: false, message: "还没有选中车辆", taskId: "") }
        let candidates: [(path: String, cmd: String)] = [
            ("photograph", "photograph"), ("takePhoto", "takePhoto"),
            ("photograph", "takePhoto"), ("takePhoto", "photograph")
        ]
        var last = ControlOutcome(ok: false, message: "拍照指令下发失败", taskId: "")
        for item in candidates {
            let body = "{\"mapArgsJson\":\"{}\",\"senderType\":\"APP\",\"cmd\":\"\(item.cmd)\",\"carId\":\"\(escapeJSON(carId))\"}"
            let resp = await postJsonVcs("/openc-apigw/vrtm-agent/api/v2/open/car-control/\(item.path)", body)
            guard let root = jsonObject(resp) else {
                last = ControlOutcome(ok: false, message: "网络异常，指令未下发", taskId: "")
                continue
            }
            let code = (root["code"] as? NSNumber)?.intValue ?? -1
            if code == 0 {
                var taskId = ""
                if let d = root["data"] as? [String: Any] { taskId = d["taskId"] as? String ?? "" }
                else if let s = root["data"] as? String { taskId = s }
                return ControlOutcome(ok: true, message: "拍照指令已下发，约 30 秒后可刷新查看", taskId: taskId)
            }
            last = ControlOutcome(ok: false, message: "拍照指令下发失败(\(code))：\(root["msg"] as? String ?? "")", taskId: "")
        }
        return last
    }

    private func sendXiaoanRaw(code: String, type: String, label: String,
                               successMessage: String? = nil,
                               allowEmptyPin: Bool = false) async -> ControlOutcome {
        let pin = SessionStore.controlPin
        if pin.isEmpty && !allowEmptyPin {
            return ControlOutcome(ok: false, message: "请先填写控车码", taskId: "")
        }
        var q = await readParams()
        q.append(("carId", carId))
        guard let token = q.first(where: { $0.0 == "token" })?.1, !token.isEmpty else {
            return ControlOutcome(ok: false, message: "登录凭证为空，请重新登录", taskId: "")
        }
        let keyResp = await xiaoanGet("/app2/api/v2/security/key", q)
        guard let pubB64 = jsonObject(keyResp)?["data"] as? String, !pubB64.isEmpty else {
            return ControlOutcome(ok: false, message: "获取加密公钥失败，请重试", taskId: "")
        }
        var pv = ""
        if !pin.isEmpty || allowEmptyPin {
            let pvResp = await xiaoanPost("/app2/api/control/createPinVerifyCode", await readParams())
            pv = jsonObject(pvResp)?["data"] as? String ?? ""
            if pv.isEmpty && !allowEmptyPin {
                return ControlOutcome(ok: false, message: "获取控车校验码失败，请重试", taskId: "")
            }
        }
        var plains: [String] = []
        if pin.isEmpty && allowEmptyPin {
            // 无控车码车辆：先按纯 type=photograph 下发，再兼容空 pin + pinVerifyCode 的服务端实现。
            plains.append("{\"cmd\":\"\(escapeJSON(code))\",\"type\":\"\(escapeJSON(type))\",\"notifyTuType\":\"0\"}")
            plains.append("{\"cmd\":\"\(escapeJSON(code))\",\"type\":\"\(escapeJSON(type))\",\"notifyTuType\":\"0\",\"pin\":\"\",\"pinVerifyCode\":\"\(escapeJSON(pv))\"}")
            plains.append("{\"cmd\":\"\(escapeJSON(code))\",\"type\":\"\(escapeJSON(type))\",\"notifyTuType\":\"0\",\"pin\":\"\",\"pinVerifyCode\":\"\"}")
        } else {
            plains.append("{\"cmd\":\"\(escapeJSON(code))\",\"type\":\"\(escapeJSON(type))\",\"notifyTuType\":\"0\",\"pin\":\"\(escapeJSON(pin))\",\"pinVerifyCode\":\"\(escapeJSON(pv))\"}")
        }
        var lastMsg = "指令下发失败"
        for plain in plains {
            guard let s = RSACrypto.encryptOAEP(plain, publicKeyBase64: pubB64) else {
                return ControlOutcome(ok: false, message: "指令加密失败", taskId: "")
            }
            var form = await readParams()
            form.append(("carId", carId))
            form.append(("s", s))
            let resp = await xiaoanPost("/app2/api/v3/control/execute", form)
            guard let root = jsonObject(resp) else {
                lastMsg = "网络异常，指令未下发"
                continue
            }
            let rc = (root["code"] as? NSNumber)?.intValue ?? -1
            if rc != 0 {
                lastMsg = (rc == 3 || rc == 21) ? "控车码错误，请重新填写" : (root["msg"] as? String ?? "指令下发失败(\(rc))")
                continue
            }
            var taskId = ""
            var requestId = ""
            if let d = root["data"] as? [String: Any] {
                taskId = d["taskId"] as? String ?? d["id"] as? String ?? ""
                requestId = d["requestId"] as? String ?? ""
            } else if let s = root["data"] as? String { taskId = s }
            if let fixed = successMessage {
                return ControlOutcome(ok: true, message: fixed, taskId: taskId)
            }
            if !taskId.isEmpty {
                for _ in 0..<12 {
                    var q2 = await readParams()
                    q2.append(("carId", carId))
                    q2.append(("taskId", taskId))
                    if !requestId.isEmpty { q2.append(("requestId", requestId)) }
                    let info = await xiaoanPost("/app2/api/car/getControlInfo", q2)
                    if let ir = jsonObject(info), (ir["code"] as? NSNumber)?.intValue == 0,
                       let d = ir["data"] as? [String: Any] {
                        let st = (d["cmdStatus"] as? String ?? d["status"] as? String ?? "").lowercased()
                        if st == "completed" || st == "success" {
                            return ControlOutcome(ok: true, message: "「\(label)」执行成功", taskId: taskId)
                        }
                    }
                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                }
            }
            return ControlOutcome(ok: true, message: "「\(label)」指令已下发", taskId: taskId)
        }
        if allowEmptyPin && pin.isEmpty {
            return ControlOutcome(ok: false, message: "该车未设置控车码，免密拍照通道下发失败：\(lastMsg)", taskId: "")
        }
        return ControlOutcome(ok: false, message: lastMsg, taskId: "")
    }

    // MARK: - 消息中心

    func fetchOfficialMessages(offset: Int, path: String, trackUserId: String) async -> (items: [OfficialMessage], total: Int) {
        let form: [(String, String)] = [
            ("actionType", "1"), ("trackUserId", trackUserId), ("realReceiverId", carId),
            ("trunkFullPath", path), ("startLength", "\(offset)"), ("displayLength", "20")
        ]
        let resp = await postFormVcs("/openc-apigw/fc/api/v2/open/information/getReceiverInformations", form)
        guard let root = jsonObject(resp), (root["code"] as? NSNumber)?.intValue == 0,
              let data = root["data"] as? [String: Any] else { return ([], 0) }
        let arr = data["content"] as? [[String: Any]] ?? []
        let total = (data["totalElements"] as? NSNumber)?.intValue ?? arr.count
        let items: [OfficialMessage] = arr.map { o in
            OfficialMessage(
                id: o["id"] as? String ?? "",
                stubId: o["stubId"] as? String ?? "",
                title: o["title"] as? String ?? "",
                content: (o["content"] as? String ?? "").isEmpty ? (o["summary"] as? String ?? "") : (o["content"] as? String ?? ""),
                createdAt: o["createdAt"] as? String ?? "",
                typeName: o["infoTypeName"] as? String ?? "",
                typePath: o["infoTypeFullPath"] as? String ?? "",
                read: ((o["readStatus"] as? NSNumber)?.intValue ?? 0) != 0,
                jumpParam: o["jumpParam"] as? String ?? ""
            )
        }
        return (items, total)
    }

    func markMessagesRead(_ msgs: [OfficialMessage], trackUserId: String) async -> Bool {
        if msgs.isEmpty { return true }
        let ids = msgs.map { $0.id }.joined(separator: ",")
        let form: [(String, String)] = [
            ("infoTrackId", ids), ("readStatus", "1"), ("trackUserId", trackUserId)
        ]
        let resp = await postFormVcs("/openc-apigw/fc/api/v2/open/information/updateInformationStatus", form)
        if let root = jsonObject(resp), (root["code"] as? NSNumber)?.intValue == 0 { return true }
        let form2: [(String, String)] = [
            ("infoTrackIds", ids), ("readStatus", "1"), ("trackUserId", trackUserId), ("realReceiverId", carId)
        ]
        let resp2 = await postFormVcs("/openc-apigw/fc/api/v2/open/information/updateInformationStatus", form2)
        return (jsonObject(resp2)?["code"] as? NSNumber)?.intValue == 0
    }

    // MARK: - 车辆数据

    private func dayString(_ date: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private func timeString(_ date: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: date)
    }

    func fetchFuelTrend() async -> FuelTrend {
        guard !carId.isEmpty else { return FuelTrend() }
        let token = await readParams().first(where: { $0.0 == "token" })?.1 ?? ""
        guard !token.isEmpty else { return FuelTrend() }
        let now = Date()
        let dateFmt = DateFormatter(); dateFmt.locale = Locale(identifier: "en_US_POSIX"); dateFmt.dateFormat = "yyyy-MM-dd"
        let dayFmt = DateFormatter(); dayFmt.locale = Locale(identifier: "en_US_POSIX"); dayFmt.dateFormat = "yyyyMMdd"
        let query: [(String, String)] = [
            ("carId", carId), ("queryType", "0"), ("date", dateFmt.string(from: now)),
            ("queryDay", dayFmt.string(from: now)), ("token", token)
        ]
        let resp = await xiaoanGet("/app2/api/car-report/car-energy-trend", query)
        guard let root = jsonObject(resp), (root["code"] as? NSNumber)?.intValue == 0,
              let data = root["data"] as? [String: Any] else { return FuelTrend() }
        let dates = (data["dateList"] as? [Any] ?? []).map { "\($0)" }
        let raw = data["fuelAvgList"] as? [Any] ?? []
        var points: [FuelTrendPoint] = []
        for (i, dt) in dates.enumerated() {
            var value: Double? = nil
            if i < raw.count {
                if let n = raw[i] as? NSNumber { value = n.doubleValue > 0 ? n.doubleValue : nil }
                else if let s = raw[i] as? String, let d = Double(s), d > 0 { value = d }
            }
            let label: String
            if dt.count >= 8 { label = "\(dt.dropFirst(4).prefix(2))/\(dt.suffix(2))" } else { label = dt }
            points.append(FuelTrendPoint(date: dt, label: String(label), value: value))
        }
        return FuelTrend(points: points)
    }

    func fetchTrips(days: Int) async -> [Trip] {
        guard !carId.isEmpty else { return [] }
        let now = Date()
        let start = now.addingTimeInterval(-Double(max(days, 1) - 1) * 86400)
        var q = await readParams()
        q.append(("carId", carId))
        q.append(("startDate", dayString(start)))
        q.append(("endDate", dayString(now)))
        let resp = await xiaoanGet("/app2/api/driving", q)
        guard let root = jsonObject(resp), (root["code"] as? NSNumber)?.intValue == 0,
              let arr = root["data"] as? [[String: Any]] else { return [] }
        return arr.map { o in
            Trip(id: o["drivingHistoryId"] as? String ?? UUID().uuidString,
                 startTime: o["startTime"] as? String ?? "",
                 endTime: o["endTime"] as? String ?? "",
                 startAddr: o["startAddressName"] as? String ?? "",
                 endAddr: o["endAddressName"] as? String ?? "",
                 mileage: (o["mileage"] as? NSNumber)?.doubleValue ?? 0,
                 minutes: (o["spendTime"] as? NSNumber)?.doubleValue ?? 0,
                 avgSpeed: (o["avrgSpeed"] as? NSNumber)?.doubleValue ?? 0,
                 score: (o["score"] as? NSNumber)?.intValue ?? 0)
        }
    }

    func fetchMedia(page: Int = 1) async -> [MediaItem] {
        guard !carId.isEmpty else { return [] }
        var q = await readParams()
        let uid = SessionStore.xiaoanUid.isEmpty ? SessionStore.vcsUid : SessionStore.xiaoanUid
        q.append(("userId", uid))
        q.append(("carId", carId))
        q.append(("page", "\(page)"))
        q.append(("pageSize", "30"))
        q.append(("fileType", "1"))
        let path = "/appserver/api/file/getMediaFilesByUserIdAndCarId"
        var resp = await xiaoanGet(path, q)
        var root = jsonObject(resp)
        if root?["data"] == nil {
            let r = await HTTP.send(url: makeURL(Self.incallHost, path, q),
                                    method: "GET", headers: xiaoanHeaders())
            resp = r?.text ?? ""
            root = jsonObject(resp)
        }
        if root?["data"] == nil {
            // 参考 ca-lite 的兼容路径：POST 空 body + query / m.iov token。
            let r = await HTTP.send(url: makeURL(Self.miHost, path, q), method: "POST",
                                    headers: xiaoanHeaders(), body: Data())
            resp = r?.text ?? ""
            root = jsonObject(resp)
        }
        guard let r = root, (r["code"] as? NSNumber)?.intValue == 0 else { return [] }
        let data = r["data"]
        var arr: [[String: Any]] = []
        if let a = data as? [[String: Any]] { arr = a }
        else if let d = data as? [String: Any] {
            arr = (d["list"] as? [[String: Any]]) ?? (d["data"] as? [[String: Any]])
                ?? (d["rows"] as? [[String: Any]]) ?? (d["records"] as? [[String: Any]]) ?? []
        }
        return arr.compactMap { o in
            func firstString(_ keys: [String]) -> String {
                for k in keys {
                    if let s = o[k] as? String, !s.isEmpty { return s }
                    if let n = o[k] as? NSNumber { return n.stringValue }
                }
                return ""
            }
            let rawFull = firstString(["url", "filePath", "path", "thumbnail", "thumb"])
            let rawThumb = firstString(["thumb", "thumbnail", "filePath", "path", "url"])
            guard let full = normalizeResourceURL(rawFull), let thumb = normalizeResourceURL(rawThumb.isEmpty ? rawFull : rawThumb) else { return nil }
            let id = firstString(["id", "fileId", "task_id", "taskId"])
            let time = firstString(["time", "createTime", "uploadTime"]).replacingOccurrences(of: ".0", with: "")
            return MediaItem(id: id.isEmpty ? UUID().uuidString : id, url: full, thumb: thumb,
                             time: time, name: firstString(["name", "fileName"]),
                             taskId: firstString(["task_id", "taskId"]))
        }
    }

    private let cmdLabels: [String: String] = [
        "LockDoor": "锁车", "UnLockDoor": "解锁", "OpenWindow": "打开车窗", "CloseWindow": "关闭车窗",
        "WindowSlit": "车窗留缝", "OpenAir": "打开空调", "CloseAir": "关闭空调", "OpenEngine": "启动引擎",
        "CloseEngine": "熄火", "FlashLight": "闪灯", "Whistle": "鸣笛", "RemoteSearchCar": "寻车",
        "OpenTrunk": "打开后备箱", "CloseTrunk": "关闭后备箱", "OpenDormer": "打开天窗",
        "CloseDormer": "关闭天窗", "takePhoto": "远程拍照", "photograph": "360 全景拍摄"
    ]

    private let statusLabels: [String: String] = [
        "Completed": "成功", "RunFailure": "失败", "Timeout": "超时", "Sended": "已下发"
    ]

    func fetchActionRecords() async -> [OperationRecord] {
        guard !carId.isEmpty else { return [] }
        let now = Date()
        let start = now.addingTimeInterval(-365 * 86400)
        let token = await readParams().first(where: { $0.0 == "token" })?.1 ?? ""
        let q: [(String, String)] = [
            ("carId", carId), ("pageSize", "50"), ("page", "0"),
            ("startTime", timeString(start)), ("endTime", timeString(now)),
            ("toast", "false"), ("ErrorAutoProjectile", "false"), ("token", token), ("isNev", "0")
        ]
        let url = makeURL(Self.incallHost, "/appserver/api/car/getControlActionHistory", q)
        let headers = ["vcs-app-id": "inCall", "charset": "utf-8",
                       "content-type": "application/x-www-form-urlencoded"]
        let r = await HTTP.send(url: url, method: "POST", headers: headers, body: Data())
        guard let root = jsonObject(r?.text ?? ""), (root["code"] as? NSNumber)?.intValue == 0,
              let data = root["data"] as? [String: Any],
              let arr = data["data"] as? [[String: Any]] else { return [] }
        return arr.map { o in
            let cmd = o["tboxCmd"] as? String ?? ""
            let st = o["handleStatus"] as? String ?? ""
            let label = cmdLabels[cmd] ?? ((cmd.isEmpty || cmd == "0") ? "未知指令" : cmd)
            return OperationRecord(id: o["cmdLogId"] as? String ?? UUID().uuidString,
                cmd: cmd, label: label, status: statusLabels[st] ?? st, ok: st == "Completed",
                result: o["resultDesc"] as? String ?? "",
                sendTime: o["cmdSendTime"] as? String ?? "",
                finishTime: o["cmdFinishTime"] as? String ?? "",
                user: o["userName"] as? String ?? "")
        }
    }

    func fetchPinSwitch() async -> Bool {
        guard !carId.isEmpty else { return false }
        var q = await readParams()
        q.append(("carId", carId))
        let resp = await xiaoanGet("/app2/api/v2/pin/get-pin-set", q)
        if let d = jsonObject(resp)?["data"] as? [String: Any] {
            return d["pinSwitch"] as? Bool ?? false
        }
        return false
    }

    // MARK: - 车图

    /// 车图接口可能使用小安 token 或引力域 CAC token；逐项尝试，避免 mobile 通道 token 切错后只剩占位图。
    private func carImageTokens() async -> [String] {
        var values: [String] = []
        let rp = await readParams()
        if let t = rp.first(where: { $0.0 == "token" })?.1, !t.isEmpty { values.append(t) }
        if !SessionStore.xiaoanToken.isEmpty { values.append(SessionStore.xiaoanToken) }
        if !SessionStore.uniAccess.isEmpty { values.append(SessionStore.uniAccess) }
        let cac = await freshCacToken()
        if !cac.isEmpty { values.append(cac) }
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }

    private func normalizeResourceURL(_ raw: String) -> String? {
        var u = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if u.isEmpty { return nil }
        if u.hasPrefix("//") { u = "https:" + u }
        if u.hasPrefix("http://") { u = "https://" + String(u.dropFirst(7)) }
        if u.hasPrefix("/") { u = "https://m.iov.changan.com.cn" + u }
        guard u.hasPrefix("https://") else { return nil }
        return u
    }

    func fetchCarImageURL(_ carId: String) async -> String? {
        let tokens = await carImageTokens()
        let variants: [(String, String)] = [("isNev", "0"), ("type", "0"), ("carId", carId), ("pubCode", "CARPNG")]
        for token in tokens {
            let query: [(String, String)] = [("token", token)] + variants
            let resp = await xiaoanGet("/app2/api/resource/list", query)
            guard let root = jsonObject(resp) else { continue }
            let dataDict = root["data"] as? [String: Any]
            let list = (dataDict?["list"] as? [[String: Any]])
                ?? (root["data"] as? [[String: Any]])
                ?? (root["list"] as? [[String: Any]]) ?? []
            for item in list {
                var candidates: [String] = []
                if let post = item["post"] as? [String: Any], let files = post["files"] as? [[String: Any]] {
                    candidates.append(contentsOf: files.compactMap { $0["url"] as? String })
                }
                if let files = item["files"] as? [[String: Any]] {
                    candidates.append(contentsOf: files.compactMap { $0["url"] as? String })
                }
                if let te = item["threadExt"] as? [String: Any], let img = te["imgRes"] as? [String: Any],
                   let files = img["imgResFile"] as? [[String: Any]] {
                    candidates.append(contentsOf: files.compactMap { $0["url"] as? String })
                }
                if let th = item["thread"] as? [String: Any], let pics = th["pics"] as? [String] {
                    candidates.append(contentsOf: pics)
                }
                for raw in candidates {
                    if let url = normalizeResourceURL(raw) { return url }
                }
            }
        }
        return nil
    }

    func carImageFile(_ carId: String) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let tail = String(carId.suffix(12)).replacingOccurrences(of: "/", with: "_")
        return dir.appendingPathComponent("hero_\(tail).png")
    }

    func ensureCarImage(carId: String, force: Bool = false) async -> Data? {
        let file = carImageFile(carId)
        if !force, let d = try? Data(contentsOf: file), d.count > 1024 { return d }
        guard let urlStr = await fetchCarImageURL(carId),
              let r = await HTTP.send(url: urlStr, headers: ["Accept": "image/*", "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15"]),
              r.status == 200 else { return nil }
        let d = r.data
        if d.count < 1024 || UIImage(data: d) == nil { return nil }
        try? d.write(to: file, options: .atomic)
        return d
    }

    // MARK: - regex helper

    static func firstMatch(in text: String, pattern: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges > 1 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }
}
