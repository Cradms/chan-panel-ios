//
//  DigitalKeyModels.swift
//  ChanPanel · DigitalKey
//
//  CHANVK1 数字钥匙材料：解析 / 归一化 / 导出 / Keychain 存储。
//
//  来源（安卓 B 线）：
//    - VKeyConfig.kt   pack() / unpack() / fromLines()
//    - VKeySeal.kt     Android Keystore 密封（iOS 侧改为 Keychain 直接保存）
//
//  CHANVK1 封装与安卓逐字节兼容：
//      "CHANVK1:" + Base64( "wrapkey|privkey|kcom|krindex|discval|sn|personid|cywallid|cert[|shared]" )
//  1.1.5 起末尾 shared 为布尔；旧 8/9 段输入缺省 shared=false（车主钥匙）。
//  另外兼容：
//    - JSON：扁平对象，或 {"vkey": {...}} / {"material": {...}} / {"data": {...}}
//            字段名大小写、下划线、点号不敏感；接受常见别名（keyComDeriveData->discval 等）
//    - key=value 多行：可带 "vkey." 前缀、# 或 // 注释、单/双引号
//    - 十六进制字段允许空格、冒号、连字符、下划线、0x 前缀
//
//  仅依赖 Foundation + Security，面向 iOS 16+，无第三方依赖。
//

import Foundation
import Security

// MARK: - Errors

public enum DigitalKeyMaterialError: Error, LocalizedError, Equatable {
    case emptyInput
    case unsupportedFormat
    case invalidBase64
    case invalidUTF8
    case tooFewFields(Int)
    case missingField(String)
    case invalidHex(String)
    case invalidIndex(String)
    case invalidJSON(String)

    public var errorDescription: String? {
        switch self {
        case .emptyInput: return "材料文本为空"
        case .unsupportedFormat: return "无法识别的材料格式（需要 CHANVK1:… / JSON / vkey.* 多行）"
        case .invalidBase64: return "CHANVK1 的 Base64 内容无法解码"
        case .invalidUTF8: return "CHANVK1 解码后的内容不是 UTF-8"
        case .tooFewFields(let n): return "CHANVK1 字段数不足（至少 8 段，实际 \(n) 段）"
        case .missingField(let f): return "缺少必填字段：\(f)"
        case .invalidHex(let f): return "字段不是合法的十六进制：\(f)"
        case .invalidIndex(let s): return "krindex 不是合法整数：\(s)"
        case .invalidJSON(let s): return "JSON 解析失败：\(s)"
        }
    }
}

public enum DigitalKeyStoreError: Error, LocalizedError, Equatable {
    case unexpectedStatus(Int32)
    case encodingFailed
    case invalidStoredMaterial(String)

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let s): return String(format: "Keychain 返回错误 OSStatus=%d", s)
        case .encodingFailed: return "材料编码失败"
        case .invalidStoredMaterial(let s): return "Keychain 中的材料无法解析：\(s)"
        }
    }
}

public enum DigitalKeyMaterialFormat: String, Equatable {
    case chanvk1
    case json
    case keyValue
}

// MARK: - Hex helpers

public enum DigitalKeyHex {
    /// 返回小写、无分隔符的十六进制串；非法字符或奇数长度返回 nil。
    public static func normalized(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count >= 2, s.prefix(2).lowercased() == "0x" { s = String(s.dropFirst(2)) }
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s {
            if ch == " " || ch == "\t" || ch == "\n" || ch == "\r"
                || ch == ":" || ch == "-" || ch == "_" { continue }
            guard ch.isASCII, ch.isHexDigit else { return nil }
            out.append(contentsOf: ch.lowercased())
        }
        guard !out.isEmpty, out.count % 2 == 0 else { return nil }
        return out
    }

    public static func data(_ hex: String) -> Data? {
        guard let n = normalized(hex) else { return nil }
        let chars = Array(n)
        var out = Data(capacity: chars.count / 2)
        var i = 0
        while i + 1 < chars.count {
            guard let hi = chars[i].hexDigitValue, let lo = chars[i + 1].hexDigitValue else { return nil }
            out.append(UInt8((hi << 4) | lo))
            i += 2
        }
        return out
    }

    public static func string(_ data: Data) -> String {
        var s = ""
        s.reserveCapacity(data.count * 2)
        for b in data { s.append(String(format: "%02x", b)) }
        return s
    }
}

public extension Data {
    /// 小写十六进制串。
    var digitalKeyHexString: String { DigitalKeyHex.string(self) }

    /// 从十六进制文本构造 Data（容忍空格、冒号、连字符、0x 前缀）。
    init?(digitalKeyHexString: String) {
        guard let d = DigitalKeyHex.data(digitalKeyHexString) else { return nil }
        self = d
    }
}

// MARK: - Material

public struct DigitalKeyMaterial: Codable, Equatable {
    public var wrapkey: String
    public var privkey: String
    public var kcom: String
    public var krindex: Int
    public var discval: String
    public var sn: String
    public var personid: String
    public var cywallid: String
    /// 钥匙证书，`7f2182017e…`（可选；没有证书只能解锁/锁车/车窗，不能点火）。
    public var cert: String
    /// Android 1.1.5 引入的共享钥匙标记；车主钥匙为 false，共享钥匙通常没有 wrapkey。
    public var shared: Bool = false

    public init(wrapkey: String,
                privkey: String = "",
                kcom: String,
                krindex: Int,
                discval: String,
                sn: String,
                personid: String,
                cywallid: String,
                cert: String = "",
                shared: Bool = false) {
        self.wrapkey = wrapkey
        self.privkey = privkey
        self.kcom = kcom
        self.krindex = krindex
        self.discval = discval
        self.sn = sn
        self.personid = personid
        self.cywallid = cywallid
        self.cert = cert
        self.shared = shared
    }

    private enum CodingKeys: String, CodingKey {
        case wrapkey, privkey, kcom, krindex, discval, sn, personid, cywallid, cert, shared
    }

    /// 兼容 1.1.5 之前不含 `shared` 的旧 JSON；缺省按车主钥匙处理。
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        wrapkey = try c.decode(String.self, forKey: .wrapkey)
        privkey = try c.decodeIfPresent(String.self, forKey: .privkey) ?? ""
        kcom = try c.decode(String.self, forKey: .kcom)
        krindex = try c.decode(Int.self, forKey: .krindex)
        discval = try c.decode(String.self, forKey: .discval)
        sn = try c.decode(String.self, forKey: .sn)
        personid = try c.decode(String.self, forKey: .personid)
        cywallid = try c.decode(String.self, forKey: .cywallid)
        cert = try c.decodeIfPresent(String.self, forKey: .cert) ?? ""
        shared = try c.decodeIfPresent(Bool.self, forKey: .shared) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(wrapkey, forKey: .wrapkey)
        try c.encode(privkey, forKey: .privkey)
        try c.encode(kcom, forKey: .kcom)
        try c.encode(krindex, forKey: .krindex)
        try c.encode(discval, forKey: .discval)
        try c.encode(sn, forKey: .sn)
        try c.encode(personid, forKey: .personid)
        try c.encode(cywallid, forKey: .cywallid)
        try c.encode(cert, forKey: .cert)
        try c.encode(shared, forKey: .shared)
    }

    /// 与 Android 1.1.5 的 `Lyf0.b()` 等价：
    /// 车主钥匙要求 wrapkey/kcom/sn/discval/cywallid/personid；
    /// 共享钥匙只要求 kcom/sn/discval/cywallid/personid，wrapkey 可以为空。
    public var isValid: Bool {
        let common = !kcom.isEmpty && !sn.isEmpty && !discval.isEmpty
            && !cywallid.isEmpty && !personid.isEmpty
        return shared ? common : (!wrapkey.isEmpty && common)
    }

    /// 比 isValid 更严：还要求 privkey 存在（本地登记 SDK 时需要）。
    /// 共享材料若没有 privkey 仍可通过 isValid 导入，但是否能接入具体 provider 由 provider 决定。
    public var isComplete: Bool { isValid && !privkey.isEmpty }

    public var missingFields: [String] {
        var out: [String] = []
        if !shared && wrapkey.isEmpty { out.append("wrapkey") }
        if kcom.isEmpty { out.append("kcom") }
        if sn.isEmpty { out.append("sn") }
        if discval.isEmpty { out.append("discval") }
        if cywallid.isEmpty { out.append("cywallid") }
        if personid.isEmpty { out.append("personid") }
        return out
    }

    // MARK: Decoded views

    public var wrapkeyData: Data? { DigitalKeyHex.data(wrapkey) }
    public var privkeyData: Data? { privkey.isEmpty ? nil : DigitalKeyHex.data(privkey) }
    public var kcomData: Data? { DigitalKeyHex.data(kcom) }
    public var discvalData: Data? { DigitalKeyHex.data(discval) }
    public var snData: Data? { DigitalKeyHex.data(sn) }
    public var personidData: Data? { DigitalKeyHex.data(personid) }
    public var certData: Data? { cert.isEmpty ? nil : DigitalKeyHex.data(cert) }

    /// cywallId 去掉连字符后的 16 字节（hex 32 字符）。
    public var cywallIdData: Data? {
        guard let hex = DigitalKeyHex.normalized(cywallid), hex.count == 32 else { return nil }
        return DigitalKeyHex.data(hex)
    }

    /// plain48（2A23 旧通道）需要把 sn 的 32 个十六进制 ASCII 字符原样写进 TLV。
    public var snASCII: Data? { sn.data(using: .ascii) }

    /// 与安卓 certMatchesSn() 等价：在 cert hex 里找 "9310"，后 32 个 hex 字符即证书内的 SN。
    public var certMatchesSN: Bool {
        guard !cert.isEmpty, !sn.isEmpty else { return false }
        guard let r = cert.range(of: "9310", options: .caseInsensitive) else { return false }
        let start = cert.index(r.lowerBound, offsetBy: 4)
        guard let end = cert.index(start, offsetBy: 32, limitedBy: cert.endIndex) else { return false }
        return String(cert[start..<end]).lowercased() == sn.lowercased()
    }

    /// 可写日志的摘要：**只含长度与 krindex，绝不打印密钥值**。
    public var logSummary: String {
        "krindex=\(krindex) wrapkey=\(wrapkey.count)hex privkey=\(privkey.count)hex "
            + "kcom=\(kcom.count)hex discval=\(discval.count)hex sn=\(sn.count)hex "
            + "personid=\(personid.count)hex cywallid=\(cywallid.count)ch cert=\(cert.count)hex shared=\(shared)"
    }

    /// 归一化（十六进制字段小写去分隔符；cywallid 保留连字符但小写）。
    /// 只做能做的归一化，不抛错；解析入口负责严格校验。
    public func normalized() -> DigitalKeyMaterial {
        var m = self
        if let v = DigitalKeyHex.normalized(wrapkey) { m.wrapkey = v }
        if !privkey.isEmpty, let v = DigitalKeyHex.normalized(privkey) { m.privkey = v }
        if let v = DigitalKeyHex.normalized(kcom) { m.kcom = v }
        if let v = DigitalKeyHex.normalized(discval) { m.discval = v }
        if let v = DigitalKeyHex.normalized(sn) { m.sn = v }
        if let v = DigitalKeyHex.normalized(personid) { m.personid = v }
        if !cert.isEmpty, let v = DigitalKeyHex.normalized(cert) { m.cert = v }
        m.cywallid = cywallid.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return m
    }
}

// MARK: - Export

public extension DigitalKeyMaterial {
    /// 与 Android 1.1.5 的 `hh.y(Lyf0)` 相同的 10 段 CHANVK1 封装：
    /// `wrapkey|privkey|kcom|krindex|discval|sn|personid|cywallid|cert|shared`。
    func exportCHANVK1() -> String {
        let raw = [wrapkey, privkey, kcom, String(krindex), discval, sn, personid, cywallid, cert,
                   shared ? "true" : "false"]
            .joined(separator: "|")
        return "CHANVK1:" + Data(raw.utf8).base64EncodedString()
    }

    func exportKeyValueLines() -> String {
        var lines = [
            "vkey.wrapkey=\(wrapkey)",
            "vkey.privkey=\(privkey)",
            "vkey.kcom=\(kcom)",
            "vkey.krindex=\(krindex)",
            "vkey.discval=\(discval)",
            "vkey.sn=\(sn)",
            "vkey.personid=\(personid)",
            "vkey.cywallid=\(cywallid)"
        ]
        if !cert.isEmpty { lines.append("vkey.cert=\(cert)") }
        if shared { lines.append("vkey.shared=true") }
        return lines.joined(separator: "\n")
    }

    func exportJSON() -> String {
        let dict: [String: Any] = [
            "wrapkey": wrapkey,
            "privkey": privkey,
            "kcom": kcom,
            "krindex": krindex,
            "discval": discval,
            "sn": sn,
            "personid": personid,
            "cywallid": cywallid,
            "cert": cert,
            "shared": shared
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }
}

// MARK: - Parser

public enum DigitalKeyMaterialParser {

    // 全部已 lowercased + 仅保留字母数字（与 normalizeKey 的输出一致）。
    private static let fieldAliases: [String: [String]] = [
        "wrapkey": ["wrapkey", "wrappedkey", "wrapkeyhex", "vkeywrapkey"],
        "privkey": ["privkey", "privatekey", "privatekeyhex", "privkeyhex", "vkeyprivkey"],
        "kcom": ["kcom", "kcomhex", "keycom", "vkeykcom"],
        "krindex": ["krindex", "keyindex", "rkindex", "keyid", "keyidx", "kr"],
        "discval": ["discval", "keycomderivedata", "derivedata", "vkeydiscval"],
        "sn": ["sn", "serialnumber", "serial", "certserial", "certserialnumber",
               "certificateserial", "certificateserialnumber", "vkeysn"],
        "personid": ["personid", "person", "useridhashdata", "userhash", "vkeypersonid"],
        "cywallid": ["cywallid", "cywall", "vkeycywallid"],
        "cert": ["cert", "certificate", "certhex", "vkeycert"],
        "shared": ["shared", "isshared", "sharekey", "sharedkey", "vkeyshared"]
    ]

    public static func detectFormat(_ text: String) -> DigitalKeyMaterialFormat? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        if t.lowercased().hasPrefix("chanvk1:") { return .chanvk1 }
        if t.hasPrefix("{") { return .json }
        return .keyValue
    }

    /// 自动识别格式并解析。抛出的错误带明确字段名，便于 UI 提示。
    public static func parse(_ text: String) throws -> DigitalKeyMaterial {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw DigitalKeyMaterialError.emptyInput }
        if trimmed.lowercased().hasPrefix("chanvk1:") { return try parseChanVK1(trimmed) }
        if trimmed.hasPrefix("{") { return try parseJSON(trimmed) }
        return try parseKeyValue(trimmed)
    }

    /// CHANVK1:…（去掉所有空白后 Base64 解码，`|` 分隔）。
    public static func parseChanVK1(_ text: String) throws -> DigitalKeyMaterial {
        let compact = text.components(separatedBy: .whitespacesAndNewlines).joined()
        guard compact.lowercased().hasPrefix("chanvk1:") else {
            throw DigitalKeyMaterialError.unsupportedFormat
        }
        let body = String(compact.dropFirst("CHANVK1:".count))
        guard let raw = decodeBase64(body) else { throw DigitalKeyMaterialError.invalidBase64 }
        guard let joined = String(data: raw, encoding: .utf8) else {
            throw DigitalKeyMaterialError.invalidUTF8
        }
        let parts = joined.components(separatedBy: "|")
        guard parts.count >= 8 else { throw DigitalKeyMaterialError.tooFewFields(parts.count) }

        let idxText = parts[3].trimmingCharacters(in: .whitespacesAndNewlines)
        let idx: Int
        if idxText.isEmpty {
            idx = 0
        } else {
            guard let n = Int(idxText) else { throw DigitalKeyMaterialError.invalidIndex(idxText) }
            idx = n
        }

        let m = DigitalKeyMaterial(
            wrapkey: parts[0],
            privkey: parts[1],
            kcom: parts[2],
            krindex: idx,
            discval: parts[4],
            sn: parts[5],
            personid: parts[6],
            cywallid: parts[7],
            cert: parts.count > 8 ? parts[8] : "",
            shared: parts.count > 9
                && parts[9].trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "true"
        )
        return try canonicalized(m)
    }

    /// JSON：扁平对象或一层常见容器；值可为字符串/数字/[byte…]。
    public static func parseJSON(_ text: String) throws -> DigitalKeyMaterial {
        guard let data = text.data(using: .utf8) else {
            throw DigitalKeyMaterialError.invalidJSON("UTF-8 编码失败")
        }
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            throw DigitalKeyMaterialError.invalidJSON(error.localizedDescription)
        }
        guard let root = object as? [String: Any] else {
            throw DigitalKeyMaterialError.invalidJSON("根节点不是对象")
        }

        // 允许一层容器。
        var merged = root
        let containerNames = ["vkey", "material", "data", "digitalkey", "key", "materialinfo", "result"]
        for needle in containerNames {
            if let entry = root.first(where: { normalizeKey($0.key) == needle }),
               let sub = entry.value as? [String: Any] {
                for (k, v) in sub where merged[k] == nil { merged[k] = v }
            }
        }

        var map: [String: String] = [:]
        for (k, v) in merged {
            let nk = normalizeKey(k)
            if nk.isEmpty { continue }
            if let s = jsonStringValue(v) { map[nk] = s }
        }
        return try material(from: map)
    }

    /// key=value 多行（local.properties 的 vkey.* 形式也能直接贴）。
    public static func parseKeyValue(_ text: String) throws -> DigitalKeyMaterial {
        var map: [String: String] = [:]
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("//") { continue }
            guard let sep = line.firstIndex(where: { $0 == "=" || $0 == ":" }) else { continue }
            var key = String(line[line.startIndex..<sep]).trimmingCharacters(in: .whitespacesAndNewlines)
            var value = String(line[line.index(after: sep)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if key.lowercased().hasPrefix("vkey.") { key = String(key.dropFirst(5)) }
            if value.count >= 2 {
                let quoted = (value.hasPrefix("\"") && value.hasSuffix("\""))
                    || (value.hasPrefix("'") && value.hasSuffix("'"))
                if quoted { value = String(value.dropFirst().dropLast()) }
            }
            let nk = normalizeKey(key)
            if !nk.isEmpty, !value.isEmpty { map[nk] = value }
        }
        return try material(from: map)
    }

    // MARK: Internals

    private static func normalizeKey(_ raw: String) -> String {
        raw.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    private static func decodeBase64(_ s: String) -> Data? {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.count % 4 != 0 { t.append("=") }
        return Data(base64Encoded: t, options: [.ignoreUnknownCharacters])
    }

    private static func jsonStringValue(_ any: Any) -> String? {
        if let s = any as? String { return s }
        if let n = any as? NSNumber { return n.stringValue }
        if let arr = any as? [Any] {
            // Java 风格字节数组：[18, 171, …] -> hex
            var bytes: [UInt8] = []
            for item in arr {
                guard let n = item as? NSNumber else { return nil }
                let v = n.intValue
                guard v >= 0, v <= 255 else { return nil }
                bytes.append(UInt8(v))
            }
            return bytes.isEmpty ? nil : DigitalKeyHex.string(Data(bytes))
        }
        return nil
    }

    private static func material(from map: [String: String]) throws -> DigitalKeyMaterial {
        func value(_ field: String) -> String? {
            guard let names = fieldAliases[field] else { return nil }
            for n in names {
                if let v = map[n] {
                    let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { return t }
                }
            }
            return nil
        }

        let idx: Int
        if let idxText = value("krindex") {
            guard let n = Int(idxText) else { throw DigitalKeyMaterialError.invalidIndex(idxText) }
            idx = n
        } else {
            idx = 0
        }

        func boolValue(_ field: String) -> Bool {
            guard let raw = value(field)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
                return false
            }
            return raw == "true" || raw == "1" || raw == "yes"
        }

        let m = DigitalKeyMaterial(
            wrapkey: value("wrapkey") ?? "",
            privkey: value("privkey") ?? "",
            kcom: value("kcom") ?? "",
            krindex: idx,
            discval: value("discval") ?? "",
            sn: value("sn") ?? "",
            personid: value("personid") ?? "",
            cywallid: value("cywallid") ?? "",
            cert: value("cert") ?? "",
            shared: boolValue("shared")
        )
        return try canonicalized(m)
    }

    /// 必填检查 + 十六进制归一化。规则对齐 Android 1.1.5 的 `Lyf0.b()`：
    /// 公共必填 kcom/sn/discval/cywallid/personid；车主钥匙（shared=false）另需 wrapkey；
    /// 共享钥匙（shared=true）允许 wrapkey 为空；privkey、cert 可缺省。
    private static func canonicalized(_ raw: DigitalKeyMaterial) throws -> DigitalKeyMaterial {
        var required: [(String, String)] = [
            ("kcom", raw.kcom),
            ("discval", raw.discval),
            ("sn", raw.sn),
            ("personid", raw.personid),
            ("cywallid", raw.cywallid)
        ]
        if !raw.shared { required.append(("wrapkey", raw.wrapkey)) }
        for (name, v) in required where v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw DigitalKeyMaterialError.missingField(name)
        }

        var m = raw
        if raw.wrapkey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            m.wrapkey = ""
        } else {
            guard let wrap = DigitalKeyHex.normalized(raw.wrapkey) else {
                throw DigitalKeyMaterialError.invalidHex("wrapkey")
            }
            m.wrapkey = wrap
        }

        if !raw.privkey.isEmpty {
            guard let p = DigitalKeyHex.normalized(raw.privkey) else {
                throw DigitalKeyMaterialError.invalidHex("privkey")
            }
            m.privkey = p
        } else {
            m.privkey = ""
        }

        guard let kcom = DigitalKeyHex.normalized(raw.kcom) else {
            throw DigitalKeyMaterialError.invalidHex("kcom")
        }
        m.kcom = kcom

        guard let dd = DigitalKeyHex.normalized(raw.discval) else {
            throw DigitalKeyMaterialError.invalidHex("discval")
        }
        m.discval = dd

        guard let sn = DigitalKeyHex.normalized(raw.sn) else {
            throw DigitalKeyMaterialError.invalidHex("sn")
        }
        m.sn = sn

        guard let pid = DigitalKeyHex.normalized(raw.personid) else {
            throw DigitalKeyMaterialError.invalidHex("personid")
        }
        m.personid = pid

        if !raw.cert.isEmpty {
            guard let c = DigitalKeyHex.normalized(raw.cert) else {
                throw DigitalKeyMaterialError.invalidHex("cert")
            }
            m.cert = c
        } else {
            m.cert = ""
        }

        let cid = raw.cywallid.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let cidHex = DigitalKeyHex.normalized(cid), cidHex.count == 32 else {
            throw DigitalKeyMaterialError.invalidHex("cywallid")
        }
        m.cywallid = cid

        // DkCore.frameAuth 的 P2 是 (krIndex << 4) & 0xFF，因此只接受 0…15。
        guard raw.krindex >= 0, raw.krindex <= 15 else {
            throw DigitalKeyMaterialError.invalidIndex(String(raw.krindex))
        }
        return m
    }
}

// MARK: - Keychain store

/// 材料存进 Keychain（不写 UserDefaults / 文件）。
/// 与安卓 VKeySeal 的目的一致：钥匙不编进 App，导入后只存在系统保护的容器里。
/// 注意：Keychain 条目默认随卸载清理；`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`
/// 允许锁屏后后台 BLE 读取且不随备份迁移。
public struct DigitalKeyMaterialStore {
    public let service: String
    public let account: String

    public init(service: String = "com.chanpanel.digitalkey",
                account: String = "material.v1") {
        self.service = service
        self.account = account
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    public func save(_ material: DigitalKeyMaterial) throws {
        let text = material.exportCHANVK1()
        guard let data = text.data(using: .utf8) else { throw DigitalKeyStoreError.encodingFailed }

        let query = baseQuery
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(add as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw DigitalKeyStoreError.unexpectedStatus(addStatus)
            }
        } else if updateStatus != errSecSuccess {
            throw DigitalKeyStoreError.unexpectedStatus(updateStatus)
        }
    }

    /// 未保存过返回 nil；已保存但解析失败抛 `.invalidStoredMaterial`。
    public func load() throws -> DigitalKeyMaterial? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw DigitalKeyStoreError.unexpectedStatus(status) }
        guard let data = item as? Data, let text = String(data: data, encoding: .utf8) else {
            throw DigitalKeyStoreError.invalidStoredMaterial("不是 UTF-8 文本")
        }
        do {
            return try DigitalKeyMaterialParser.parse(text)
        } catch {
            throw DigitalKeyStoreError.invalidStoredMaterial(error.localizedDescription)
        }
    }

    public func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw DigitalKeyStoreError.unexpectedStatus(status)
        }
    }
}
