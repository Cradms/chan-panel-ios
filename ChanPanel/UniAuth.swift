import Foundation

struct UniGraphics {
    let key: String
    let imageB64: String
}

/// 引力域 App（UNI）加密接口。协议来自 B 线 UniAuth.kt 的可读实现。
enum UniAuth {
    static let host = "https://api.uni.changan.com.cn"
    private static let salt = "hyzh-unistar-5KWJKH291IvadR"
    private static let channel = "codelabs"
    private static let tenant = "ca-boot-ui-yunli-app"

    /// 官方 libliquibase.so 还原的固定服务端 RSA 公钥（DER/Base64）。
    static let pub2DER = "MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAh6TftQYoCDVhRrjCRSvcr2zGxZambFtnIJ8Ju1f466DI0YRMIxndXsTcVU/tt6C45fwKW+nwNWMvCucrWjzx2iJU3S4N0QtNz9a7+TtkKHyTgE3sLtylrJuJKHHotMapi5o6t/D31G2OhsTx3QVuH3piwVpvDptkWEeh8Fj814GzEt4ID5HSMW/kLKnIU0fL0+JF4/3jJBfEAcIgk22YjvltaooSnYxe+8LipD2KA8I5OyqJWH80scuBHMd2jj4kAcX27rdurPocp7LAn7khpNV0QJMxEm617Ka+Kyo7kJyget5HfpLeqWmsZX5ISYYBOXcvI2tlGnsWViq+kZBLvQIDAQAB"

    private static let rule: [Character: Character] = [
        "a": "Q", "b": "U", "c": "P", "d": "A", "e": "L", "f": "Z",
        "g": "M", "h": "T", "i": "G", "j": "B", "k": "W", "l": "O",
        "m": "K", "n": "S", "o": "N", "p": "X", "q": "E", "r": "V",
        "s": "C", "t": "Y", "u": "D", "v": "X", "w": "R", "x": "w",
        "y": "u", "z": "V",
        "D": "E", "F": "H", "I": "l", "J": "q", "K": "z",
        "N": "m", "O": "p", "R": "o", "S": "n"
    ]

    static func transformation(_ key: String) -> String {
        if key.isEmpty { return "" }
        if key.count <= 3 { return key.map { rule[$0].map(String.init) ?? String($0) }.joined() }
        let head = String(key.prefix(key.count - 3))
        let tail = String(key.suffix(3))
        return head + tail.map { rule[$0].map(String.init) ?? String($0) }.joined()
    }

    static func randomKey() -> String {
        String(Int64(Date().timeIntervalSince1970 * 1000)) + "aaa"
    }

    private static func nowMs() -> String { String(Int64(Date().timeIntervalSince1970 * 1000)) }

    private static func buildHeaders(key: String, token: String?, signBody: String, ts: String) -> [String: String] {
        var h: [String: String] = [
            "Content-Type": "application/json; charset=utf-8",
            "codelab": channel,
            "seccode": RSACrypto.encryptPKCS1(key, publicKeyBase64: pub2DER) ?? "",
            "sign": Crypto.md5Upper(signBody + ts + salt),
            "timestamp": ts,
            "os": "Android",
            "osversion": "14",
            "model": "Pixel",
            "brand": "Google",
            "appversion": "3.1.0",
            "loginchannel": "3005",
            "x-tenant-app": tenant
        ]
        if let t = token, !t.isEmpty { h["token"] = t }
        return h
    }

    /// 用固定尾巴 aaa 发一个加密请求，返回 "code=... msg=... data=<明文>" 或原始文本。
    static func requestWithFixedTail(path: String, json: String, token: String? = nil) async -> String {
        let ts = nowMs()
        let key = ts + "aaa"
        guard let enc = Crypto.aesEncryptToBase64(json, key: key) else { return "ERR:AES" }
        let body = "{\"paramEncr\":\"" + enc + "\"}"
        let headers = buildHeaders(key: transformation(key), token: token, signBody: body, ts: ts)
        guard let r = await HTTP.send(url: host + path, method: "POST", headers: headers,
                                      body: Data(body.utf8)) else { return "ERR:NET" }
        let text = r.text
        guard let root = jsonObject(text) else { return text }
        let code = (root["code"] as? NSNumber)?.intValue ?? -1
        let msg = root["msg"] as? String ?? ""
        if let data = root["data"] as? String, !data.isEmpty, (root["encr"] as? Bool) == true {
            let dec = Crypto.aesDecryptFromBase64(data, key: key) ?? ("解密失败 raw=" + text.prefix(200))
            return "code=\(code) msg=\(msg) data=\(dec)"
        }
        return "code=\(code) msg=\(msg) raw=\(text.prefix(300))"
    }

    /// 加密请求并直接返回解密后的业务 JSON 文本。
    static func postEncrypted(path: String, json: String, token: String? = nil) async -> String {
        let ts = nowMs()
        let key = ts + "aaa"
        guard let enc = Crypto.aesEncryptToBase64(json, key: key) else { return "ERR:AES" }
        let body = "{\"paramEncr\":\"" + enc + "\"}"
        let headers = buildHeaders(key: transformation(key), token: token, signBody: body, ts: ts)
        guard let r = await HTTP.send(url: host + path, method: "POST", headers: headers,
                                      body: Data(body.utf8)) else { return "ERR:NET" }
        let text = r.text
        guard let root = jsonObject(text) else { return text }
        if let data = root["data"] as? String, !data.isEmpty, (root["encr"] as? Bool) == true {
            return Crypto.aesDecryptFromBase64(data, key: key) ?? ("解密失败 raw=" + text.prefix(200))
        }
        return text
    }

    static func fetchGraphics(phone: String) async -> UniGraphics? {
        let r = await requestWithFixedTail(path: "/login/getGraphics", json: "{\"phone\":\"\(phone)\"}")
        guard let range = r.range(of: "data=") else { return nil }
        let tail = String(r[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let jo = jsonObject(tail) else { return nil }
        let img = jo["graphicsValue"] as? String ?? ""
        let key = jo["graphicsKey"] as? String ?? ""
        if img.isEmpty || key.isEmpty { return nil }
        return UniGraphics(key: key, imageB64: img)
    }

    static func sendSmsCodeWithCaptcha(phone: String, graphicsKey: String, graphicsCode: String) async -> String {
        await requestWithFixedTail(path: "/login/getSmsCodeNew",
            json: "{\"phone\":\"\(phone)\",\"graphicsKey\":\"\(graphicsKey)\",\"graphicsCode\":\"\(graphicsCode)\"}")
    }

    static func loginBySmsCode(phone: String, smsCode: String) async -> String {
        await requestWithFixedTail(path: "/login/loginBySmsCode",
            json: "{\"phone\":\"\(phone)\",\"smsCode\":\"\(smsCode)\"}")
    }

    static func getCacToken(uniToken: String) async -> [String: Any]? {
        let r = await postEncrypted(path: "/login/getCacToken", json: "{}", token: uniToken)
        return jsonObject(r)
    }

    static func fetchProfile(uniToken: String) async -> [String: Any]? {
        for _ in 0..<2 {
            let r = await postEncrypted(path: "/user/myInfo", json: "{}", token: uniToken)
            if let jo = jsonObject(r), !jo.isEmpty { return jo }
            try? await Task.sleep(nanoseconds: 350_000_000)
        }
        return nil
    }

    static func fetchUserInfo(cacToken: String) async -> [String: Any]? {
        let url = "https://m.iov.changan.com.cn/app2/api/user/info?token=" + Crypto.urlEncode(cacToken)
        guard let r = await HTTP.send(url: url) else { return nil }
        guard let root = jsonObject(r.text), (root["code"] as? NSNumber)?.intValue == 0 else { return nil }
        return root["data"] as? [String: Any]
    }

    static func avatarURL(_ rel: String) -> String {
        let v = rel.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.isEmpty { return "" }
        if v.hasPrefix("http") { return v }
        return "https://img.uni.changan.com.cn/" + (v.hasPrefix("/") ? String(v.dropFirst()) : v)
    }
}
