//
//  DigitalKeyProtocol.swift
//  ChanPanel · DigitalKey
//
//  协议层（纯字节运算，不含密码学）：帧格式、CRC16-X25、TLV、APDU 拼装、
//  操作码、明文组装、IV / padding / engineId / FCI 解析。
//
//  全部逐行对照 CHAN-Panel-B-main 的 app/src/main/cpp/dkcore.c：
//    - build_frame / crc16_x25                              (dkcore.c:152-196)
//    - frameSelectAid / frameStoreData / frameAuth          (dkcore.c:575-640)
//    - plainOperate / scp03MacInput                         (dkcore.c:642-699)
//    - frameStoreChunk / u2f* / frameHeartbeat / frameOperate / frameControl
//    - heartbeat16 / plain48 / buildEngine / pad / controlIv / extractSga / opCode
//  实抓校验：SELECT AID 帧 = 55aa21001100a404000ad2760001185347410001af62（CRC 0x62af，LE 写入）。
//
//  帧格式：55 AA | seq | len(BE,2) | cmd(BE,2) | payload | CRC16-X25(LE)
//          len = 2 + payload.count + 2, CRC 覆盖 [2, 3+len)（从 seq 到 payload 末尾）。
//  初始 seq = 0x21，每发一帧 +1（&0xFF）。
//

import Foundation

// MARK: - Protocol constants & builders

public enum DigitalKeyProtocol {
    public static let frameHeader: [UInt8] = [0x55, 0xAA]
    public static let sequenceInitial: UInt8 = 0x21

    public static let cmdSelectAID: UInt16 = 0x00A4
    public static let cmdStoreData: UInt16 = 0x80E2
    public static let cmdAuth: UInt16 = 0x0082
    public static let cmdControl: UInt16 = 0x2A23
    public static let cmdOperate: UInt16 = 0x8070
    public static let cmdU2F: UInt16 = 0x8074

    public static let statusSuccess: UInt16 = 0x9000
    public static let statusConditionsNotSatisfied: UInt16 = 0x6985
    public static let statusSecurityStatusNotSatisfied: UInt16 = 0x6982
    public static let statusReferencedDataNotFound: UInt16 = 0x6A88

    /// SELECT AID 的数据段（13 字节）。
    public static let selectAIDData: [UInt8] = [
        0x04, 0x00, 0x0A, 0xD2, 0x76, 0x00, 0x01,
        0x18, 0x53, 0x47, 0x41, 0x00, 0x01
    ]

    /// 2A23 解锁明文里的实测生效参数（不是枚举值）。
    public static let controlParamUnlock: [UInt8] = [
        0x01, 0x50, 0x50, 0x01, 0x01, 0x00, 0x32, 0xF0
    ]

    /// 旧 2A23 通道的 opId 0…6 对应值。
    public static let operationCodes: [UInt32] = [
        0xA1000001, // 0 unlock     OPEN_DOOR
        0xA1000000, // 1 lock       CLOSE_DOOR
        0xA2000003, // 2 windowDown ONE_KEY_WINDOW_DOWN
        0xA2000002, // 3 windowUp   ONE_KEY_WINDOW_UP
        0xB2000002, // 4 search     SEARCHING_CAR
        0xA3000001, // 5 trunkOpen  OPEN_TRUNK
        0xA3000000  // 6 trunkClose CLOSE_TRUNK
    ]

    // MARK: CRC

    /// CRC16-X25：poly 0x1021（反射 0x8408）、init 0xFFFF、xorout 0xFFFF。
    /// `to` 为开区间上界；非法范围返回 0（安卓 JNI 返回 -1，调用方不会用这个分支）。
    public static func crc16X25(_ bytes: [UInt8], from: Int = 0, to: Int? = nil) -> UInt16 {
        let end = to ?? bytes.count
        guard from >= 0, end <= bytes.count, from < end else { return 0 }
        var crc: UInt16 = 0xFFFF
        for i in from..<end {
            crc ^= UInt16(bytes[i])
            for _ in 0..<8 {
                if (crc & 1) != 0 {
                    crc = (crc >> 1) ^ 0x8408
                } else {
                    crc >>= 1
                }
            }
        }
        return crc ^ 0xFFFF
    }

    public static func crc16X25(_ data: Data) -> UInt16 {
        crc16X25([UInt8](data))
    }

    // MARK: Common helpers

    /// 大端定长字节（value 的低 count 个字节）。
    static func bigEndianBytes(_ value: UInt64, count: Int) -> [UInt8] {
        guard count > 0 else { return [] }
        var out: [UInt8] = []
        out.reserveCapacity(count)
        for i in 0..<count {
            let shift = UInt64((count - 1 - i) * 8)
            out.append(UInt8((value >> shift) & 0xFF))
        }
        return out
    }

    /// tag(1~2B) + len(1B) + value。
    public static func tlv(tag: UInt16, value: Data) -> Data {
        var out = Data()
        if tag > 0xFF { out.append(UInt8((tag >> 8) & 0xFF)) }
        out.append(UInt8(tag & 0xFF))
        out.append(UInt8(value.count & 0xFF))
        out.append(value)
        return out
    }

    /// 通用组帧（seq 由调用方给）。payload 最长 400 字节（与 dkcore.frameCmd 的限制一致）。
    public static func frame(cmd: UInt16, payload: Data, seq: UInt8) -> Data? {
        guard !payload.isEmpty, payload.count <= 400 else { return nil }
        return buildFrame(cmd: cmd, payload: payload, seq: seq)
    }

    /// 内部组帧：不加 400 字节限制（校验证书块等由各自的构造器负责）。
    static func buildFrame(cmd: UInt16, payload: Data, seq: UInt8) -> Data? {
        let len = 2 + payload.count + 2
        guard len <= 0xFFFF else { return nil }
        var out = Data(capacity: 5 + len)
        out.append(0x55)
        out.append(0xAA)
        out.append(seq)
        out.append(UInt8((len >> 8) & 0xFF))
        out.append(UInt8(len & 0xFF))
        out.append(UInt8((Int(cmd) >> 8) & 0xFF))
        out.append(UInt8(Int(cmd) & 0xFF))
        out.append(payload)
        let bytes = [UInt8](out)
        let crc = crc16X25(bytes, from: 2, to: bytes.count)
        out.append(UInt8(crc & 0xFF))
        out.append(UInt8((crc >> 8) & 0xFF))
        return out
    }

    // MARK: Handshake frames

    public static func frameSelectAID(seq: UInt8) -> Data {
        // selectAIDData 非空，buildFrame 不会失败。
        buildFrame(cmd: cmdSelectAID, payload: Data(selectAIDData), seq: seq) ?? Data()
    }

    /// STORE DATA：`88 00 07 5F 26 04 <unix32 BE>`。
    public static func frameStoreData(unixSeconds: UInt64, seq: UInt8) -> Data {
        let sec = UInt32(truncatingIfNeeded: unixSeconds)
        var payload = Data([0x88, 0x00, 0x07, 0x5F, 0x26, 0x04])
        payload.append(contentsOf: [
            UInt8((sec >> 24) & 0xFF),
            UInt8((sec >> 16) & 0xFF),
            UInt8((sec >> 8) & 0xFF),
            UInt8(sec & 0xFF)
        ])
        return buildFrame(cmd: cmdStoreData, payload: payload, seq: seq) ?? Data()
    }

    /// STORE DATA 分块（写证书）：payload = P1 P2 Lc <data>，cmd 仍为 0x80E2。
    public static func frameStoreChunk(p1: UInt8, p2: UInt8, data: Data, seq: UInt8) -> Data? {
        guard !data.isEmpty, data.count <= 240 else { return nil }
        var payload = Data([p1, p2, UInt8(data.count)])
        payload.append(data)
        return buildFrame(cmd: cmdStoreData, payload: payload, seq: seq)
    }

    /// 0082 认证载荷：`83 <krIndex<<4> <off> ‖ TLV(93,sn) TLV(81,dd) TLV(82,eTk) TLV(85,ose) TLV(5F37,sig)`。
    public static func authPayload(krIndex: Int,
                                   sn: Data,
                                   discval: Data,
                                   eTk: Data,
                                   ose: Data,
                                   sig: Data) -> Data? {
        let items: [(UInt16, Data)] = [
            (0x93, sn), (0x81, discval), (0x82, eTk), (0x85, ose), (0x5F37, sig)
        ]
        var body = Data()
        for (tag, value) in items {
            guard !value.isEmpty, value.count <= 200 else { return nil }
            body.append(tlv(tag: tag, value: value))
        }
        guard body.count <= 255 else { return nil }
        var payload = Data([
            0x83,
            UInt8(truncatingIfNeeded: krIndex << 4),
            UInt8(body.count)
        ])
        payload.append(body)
        return payload
    }

    public static func frameAuth(krIndex: Int,
                                 sn: Data,
                                 discval: Data,
                                 eTk: Data,
                                 ose: Data,
                                 sig: Data,
                                 seq: UInt8) -> Data? {
        guard let payload = authPayload(krIndex: krIndex, sn: sn, discval: discval,
                                        eTk: eTk, ose: ose, sig: sig) else { return nil }
        return buildFrame(cmd: cmdAuth, payload: payload, seq: seq)
    }

    // MARK: Status-poll channel (2A23, legacy — NOT a control command)

    /// 2A23 状态轮询/心跳帧：`01 35 80 12 80 00 30 <ct> 23`。
    public static func frameControl(ct: Data, seq: UInt8) -> Data? {
        guard !ct.isEmpty, ct.count <= 400 else { return nil }
        var payload = Data([0x01, 0x35, 0x80, 0x12, 0x80, 0x00, 0x30])
        payload.append(ct)
        payload.append(0x23)
        return buildFrame(cmd: cmdControl, payload: payload, seq: seq)
    }

    /// 2A23 心跳 / MCU 自定义指令帧：`01 15 80 12 80 00 10 <ct16> 23`。
    public static func frameHeartbeat(ct: Data, seq: UInt8) -> Data? {
        guard ct.count == 16 else { return nil }
        var payload = Data([0x01, 0x15, 0x80, 0x12, 0x80, 0x00, 0x10])
        payload.append(ct)
        payload.append(0x23)
        return buildFrame(cmd: cmdControl, payload: payload, seq: seq)
    }

    // MARK: SCP03 control channel (0x8070)

    /// 8070 控车帧：payload = `80 00 18 <C-ENC 16> <C-MAC 8>`。
    public static func frameOperate(enc: Data, mac: Data, seq: UInt8) -> Data? {
        guard !enc.isEmpty, enc.count <= 256, mac.count == 8 else { return nil }
        var payload = Data([0x80, 0x00, 0x18])
        payload.append(enc)
        payload.append(mac)
        return buildFrame(cmd: cmdOperate, payload: payload, seq: seq)
    }

    /// OPERATE 明文（16 字节）：`86 04 <op:4B BE> 87 04 <usedCounts:4B BE> 80 00 00 00`。
    public static func plainOperate(op: UInt32, usedCounts: UInt32) -> Data {
        var out = Data(count: 16)
        out[0] = 0x86
        out[1] = 0x04
        out[2] = UInt8((op >> 24) & 0xFF)
        out[3] = UInt8((op >> 16) & 0xFF)
        out[4] = UInt8((op >> 8) & 0xFF)
        out[5] = UInt8(op & 0xFF)
        out[6] = 0x87
        out[7] = 0x04
        out[8] = UInt8((usedCounts >> 24) & 0xFF)
        out[9] = UInt8((usedCounts >> 16) & 0xFF)
        out[10] = UInt8((usedCounts >> 8) & 0xFF)
        out[11] = UInt8(usedCounts & 0xFF)
        out[12] = 0x80 // ISO9797-2 填充
        return out
    }

    /// SCP03 C-MAC 输入：PAD(chain ‖ 80 70 80 00 18 ‖ C-ENC)。
    public static func scp03MacInput(chain: Data, enc: Data) -> Data? {
        guard chain.count == 16, !enc.isEmpty, enc.count <= 256 else { return nil }
        var raw = chain
        raw.append(contentsOf: [0x80, 0x70, 0x80, 0x00, 0x18])
        raw.append(enc)
        return pad(raw)
    }

    // MARK: U2F (diagnostic only)

    public static func u2fTriggerTlv(sn: Data) -> Data? {
        guard !sn.isEmpty, sn.count <= 64 else { return nil }
        var out = Data([0x93, UInt8(sn.count)])
        out.append(sn)
        return out
    }

    public static func u2fMacInput(chain: Data, enc: Data) -> Data? {
        guard chain.count == 16, !enc.isEmpty, enc.count <= 256 else { return nil }
        let lc = UInt8(truncatingIfNeeded: enc.count + 8)
        var raw = chain
        raw.append(contentsOf: [0x80, 0x74, 0x00, 0x00, lc])
        raw.append(enc)
        return pad(raw)
    }

    /// 8074 U2F 帧：payload = `00 00 <Lc> <C-ENC> <C-MAC 8>`。
    public static func frameU2F(enc: Data, mac: Data, seq: UInt8) -> Data? {
        guard !enc.isEmpty, enc.count <= 256, mac.count == 8 else { return nil }
        var payload = Data([0x00, 0x00, UInt8(truncatingIfNeeded: enc.count + 8)])
        payload.append(enc)
        payload.append(mac)
        return buildFrame(cmd: cmdU2F, payload: payload, seq: seq)
    }

    // MARK: Plaintext builders

    /// 16 字节心跳明文：`01 0E <毫秒8B BE> 01 01 <rssi> <offline> <apa> 00`。
    public static func heartbeat16(rssi: Int = -55,
                                   offline: Int = 0,
                                   apa: Int = 0,
                                   now: Date = Date()) -> Data {
        let ms = UInt64(max(0, now.timeIntervalSince1970 * 1000.0))
        var out = Data([0x01, 0x0E])
        out.append(contentsOf: bigEndianBytes(ms, count: 8))
        out.append(contentsOf: [
            0x01, 0x01,
            UInt8(truncatingIfNeeded: rssi),
            UInt8(truncatingIfNeeded: offline),
            UInt8(truncatingIfNeeded: apa),
            0x00
        ])
        return out
    }

    /// MCU「激活蓝牙钥匙」明文：`05 0E <毫秒8B BE> 61 62 63 69 00 00`。
    public static func mcuActivate16(now: Date = Date()) -> Data {
        let ms = UInt64(max(0, now.timeIntervalSince1970 * 1000.0))
        var out = Data([0x05, 0x0E])
        out.append(contentsOf: bigEndianBytes(ms, count: 8))
        out.append(contentsOf: [0x61, 0x62, 0x63, 0x69, 0x00, 0x00])
        return out
    }

    /// 旧 2A23 通道的 48 字节明文。只有 opId 0..6 有定义；opId==0 用实测解锁参数。
    public static func plain48(sn: Data, opId: Int) -> Data? {
        guard sn.count == 32, opId >= 0, opId < operationCodes.count else { return nil }
        var out = Data(count: 48)
        out[0] = 0x02
        out[1] = 0x2E
        out[2] = 0x03
        out[3] = 0x08
        if opId == 0 {
            out.replaceSubrange(4..<12, with: controlParamUnlock)
        } else {
            let op = operationCodes[opId]
            out[4] = UInt8((op >> 24) & 0xFF)
            out[5] = UInt8((op >> 16) & 0xFF)
            out[6] = UInt8((op >> 8) & 0xFF)
            out[7] = UInt8(op & 0xFF)
            out[8] = 0
            out[9] = 0
            out[10] = 0
            out[11] = 0
        }
        out[12] = 0x04
        out[13] = 0x20
        out.replaceSubrange(14..<46, with: sn)
        out[46] = 0x00
        out[47] = 0x00
        return out
    }

    /// 自定义 8 字节参数版（抓包对照用）。
    public static func plain48Raw(sn: Data, param: Data) -> Data? {
        guard sn.count == 32, param.count == 8 else { return nil }
        var out = Data(count: 48)
        out[0] = 0x02
        out[1] = 0x2E
        out[2] = 0x03
        out[3] = 0x08
        out.replaceSubrange(4..<12, with: param)
        out[12] = 0x04
        out[13] = 0x20
        out.replaceSubrange(14..<46, with: sn)
        out[46] = 0x00
        out[47] = 0x00
        return out
    }

    // MARK: Crypto-input layout helpers

    public static func controlIV(counter: UInt32) -> Data {
        var out = Data(repeating: 0, count: 12)
        out.append(contentsOf: [
            UInt8((counter >> 24) & 0xFF),
            UInt8((counter >> 16) & 0xFF),
            UInt8((counter >> 8) & 0xFF),
            UInt8(counter & 0xFF)
        ])
        return out
    }

    /// engineId = 0x10 ‖ sha1(personId)[0..<16] ‖ 0x10 ‖ cywallIdBytes[0..<16]，共 34 字节。
    public static func buildEngine(sha1: Data, cywallId: Data) -> Data? {
        guard sha1.count >= 16, cywallId.count >= 16 else { return nil }
        var out = Data([0x10])
        out.append(sha1.prefix(16))
        out.append(0x10)
        out.append(cywallId.prefix(16))
        return out
    }

    /// 与 dkcore.c 的 pad() 完全一致：先补 0x80，再补 `16 - (len % 16)` 个 0
    /// （结果已对齐时也会补满一整块 16 个 0；即至少一个 0x00）。
    public static func pad(_ input: Data) -> Data {
        var out = input
        out.append(0x80)
        let padLen = 16 - (out.count % 16)
        out.append(contentsOf: [UInt8](repeating: 0, count: padLen))
        return out
    }

    /// 从 SELECT AID 的 FCI 应答里取 `85 08 <8B rcSga>`。
    public static func extractSga(from fci: Data) -> Data? {
        let b = [UInt8](fci)
        guard b.count >= 10 else { return nil }
        for i in 0...(b.count - 10) {
            if b[i] == 0x85, b[i + 1] == 0x08 {
                return Data(b[(i + 2)..<(i + 10)])
            }
        }
        return nil
    }

    /// 证书分块（对应 DigitalKey.kt installCert）：
    /// 单块 → (0x88, 0, cert)；多块 → 首块 P1=0x08，末块 P1=0x88，P2 为 0 起的块序号。
    public static func storeDataChunks(cert: Data,
                                       maxChunk: Int = 208) -> [(p1: UInt8, p2: UInt8, data: Data)] {
        guard !cert.isEmpty else { return [] }
        let cap = max(1, min(208, maxChunk))
        let count = (cert.count + cap - 1) / cap
        guard count <= 256 else { return [] }
        if cert.count <= cap {
            return [(p1: 0x88, p2: 0, data: cert)]
        }
        var out: [(p1: UInt8, p2: UInt8, data: Data)] = []
        var offset = 0
        var index: UInt8 = 0
        while offset < cert.count {
            let end = min(offset + cap, cert.count)
            let p1: UInt8 = end >= cert.count ? 0x88 : 0x08
            out.append((p1: p1, p2: index, data: cert.subdata(in: offset..<end)))
            offset = end
            index = index &+ 1
        }
        return out
    }
}

// MARK: - Command table

/// OpMcuVkType 操作码（来源 docs/digital-key.md §25.3 与 re/ALGORITHM_0082.md §26）。
public enum DigitalKeyCommand: String, CaseIterable, Codable {
    case unlock
    case lock
    case windowDown
    case windowUp
    case search
    case trunkOpen
    case trunkClose
    case engineStart
    case engineStop

    public var title: String {
        switch self {
        case .unlock: return "解锁"
        case .lock: return "闭锁"
        case .windowDown: return "降窗"
        case .windowUp: return "升窗"
        case .search: return "寻车"
        case .trunkOpen: return "开后备箱"
        case .trunkClose: return "关后备箱"
        case .engineStart: return "远程启动"
        case .engineStop: return "熄火"
        }
    }

    public var opcode: UInt32 {
        switch self {
        case .unlock: return 0xA1000001
        case .lock: return 0xA1000000
        case .windowDown: return 0xA2000003
        case .windowUp: return 0xA2000002
        case .search: return 0xB2000002
        case .trunkOpen: return 0xA3000001
        case .trunkClose: return 0xA3000000
        case .engineStart: return 0xA4000002
        case .engineStop: return 0xA4000000
        }
    }

    /// 旧 2A23 `plain48` 通道的 opId（0…6）；该通道只定义 7 种。
    /// 注意：2A23 实际只是状态轮询，不能真正控车。
    public var legacyOpId: Int? {
        switch self {
        case .unlock: return 0
        case .lock: return 1
        case .windowDown: return 2
        case .windowUp: return 3
        case .search: return 4
        case .trunkOpen: return 5
        case .trunkClose: return 6
        case .engineStart, .engineStop: return nil
        }
    }
}

// MARK: - Frame model & streaming decoder

public struct DigitalKeyFrame: Equatable {
    public let sequence: UInt8
    public let command: UInt16
    public let payload: Data
    public let raw: Data

    /// 严格校验：头、长度、CRC、总长度全部吻合才成功。
    public init?(raw: Data) {
        let bytes = [UInt8](raw)
        guard bytes.count >= 7 else { return nil }
        guard bytes[0] == 0x55, bytes[1] == 0xAA else { return nil }
        let length = (Int(bytes[3]) << 8) | Int(bytes[4])
        guard length >= 2, bytes.count == 5 + length else { return nil }
        let stored = UInt16(bytes[bytes.count - 2]) | (UInt16(bytes[bytes.count - 1]) << 8)
        let calculated = DigitalKeyProtocol.crc16X25(bytes, from: 2, to: bytes.count - 2)
        guard stored == calculated else { return nil }
        self.sequence = bytes[2]
        self.command = (UInt16(bytes[5]) << 8) | UInt16(bytes[6])
        self.payload = Data(bytes[7..<(bytes.count - 2)])
        self.raw = raw
    }

    /// 末尾可选帧尾 0x23 剥掉后的状态字（例如 `90 00` / `90 00 23` 都得到 0x9000）。
    public var trailingStatusWord: UInt16? {
        var bytes = [UInt8](payload)
        if bytes.last == 0x23 { bytes.removeLast() }
        guard bytes.count >= 2 else { return nil }
        return (UInt16(bytes[bytes.count - 2]) << 8) | UInt16(bytes[bytes.count - 1])
    }

    public var endsWithSuccess: Bool { trailingStatusWord == DigitalKeyProtocol.statusSuccess }

    public var rawHex: String { raw.digitalKeyHexString }
    public var payloadHex: String { payload.digitalKeyHexString }
}

/// 把通知回调收到的字节流重组成完整帧（支持一包里多帧 / 一帧跨多包 / 垃圾前缀重同步）。
public struct DigitalKeyFrameStreamDecoder {
    private var buffer: [UInt8] = []
    public private(set) var invalidFrameCount: Int = 0

    public init() {}

    public var bufferedByteCount: Int { buffer.count }

    public mutating func reset() {
        buffer.removeAll(keepingCapacity: true)
    }

    public mutating func append(_ data: Data) -> [DigitalKeyFrame] {
        buffer.append(contentsOf: data)
        var frames: [DigitalKeyFrame] = []
        while true {
            guard buffer.count >= 2 else { break }
            if buffer[0] != 0x55 || buffer[1] != 0xAA {
                if let idx = nextHeaderIndex(startingAt: 1) {
                    buffer.removeFirst(idx)
                } else {
                    if buffer.last == 0x55 { buffer = [0x55] } else { buffer.removeAll(keepingCapacity: true) }
                    break
                }
                continue
            }
            guard buffer.count >= 5 else { break }
            let length = (Int(buffer[3]) << 8) | Int(buffer[4])
            if length < 2 {
                invalidFrameCount += 1
                buffer.removeFirst(1)
                continue
            }
            let total = 5 + length
            if buffer.count < total { break }
            let candidate = Data(buffer[0..<total])
            if let frame = DigitalKeyFrame(raw: candidate) {
                frames.append(frame)
                buffer.removeFirst(total)
            } else {
                invalidFrameCount += 1
                buffer.removeFirst(1)
            }
        }
        return frames
    }

    private func nextHeaderIndex(startingAt: Int) -> Int? {
        guard buffer.count >= 2, startingAt < buffer.count - 1 else { return nil }
        var i = startingAt
        while i + 1 < buffer.count {
            if buffer[i] == 0x55, buffer[i + 1] == 0xAA { return i }
            i += 1
        }
        return nil
    }
}

// MARK: - Sequence-aware frame builder

/// 一次连接内共享的帧序号（初值 0x21，每帧 +1 并 &0xFF，与 dkcore.c 的 g_seq 一致）。
public struct DigitalKeyFrameBuilder {
    public private(set) var sequence: UInt8

    public init(sequence: UInt8 = DigitalKeyProtocol.sequenceInitial) {
        self.sequence = sequence
    }

    public mutating func reset() {
        sequence = DigitalKeyProtocol.sequenceInitial
    }

    public mutating func nextSequence() -> UInt8 {
        let current = sequence
        sequence = sequence &+ 1
        return current
    }

    public mutating func selectAID() -> Data {
        DigitalKeyProtocol.frameSelectAID(seq: nextSequence())
    }

    public mutating func storeData(unixSeconds: UInt64) -> Data {
        DigitalKeyProtocol.frameStoreData(unixSeconds: unixSeconds, seq: nextSequence())
    }

    public mutating func storeChunk(p1: UInt8, p2: UInt8, data: Data) -> Data? {
        DigitalKeyProtocol.frameStoreChunk(p1: p1, p2: p2, data: data, seq: nextSequence())
    }

    public mutating func auth(krIndex: Int, sn: Data, discval: Data, eTk: Data,
                              ose: Data, sig: Data) -> Data? {
        DigitalKeyProtocol.frameAuth(krIndex: krIndex, sn: sn, discval: discval,
                                     eTk: eTk, ose: ose, sig: sig, seq: nextSequence())
    }

    /// 2A23 状态轮询通道（不是控车）。
    public mutating func control(ct: Data) -> Data? {
        DigitalKeyProtocol.frameControl(ct: ct, seq: nextSequence())
    }

    public mutating func heartbeat(ct: Data) -> Data? {
        DigitalKeyProtocol.frameHeartbeat(ct: ct, seq: nextSequence())
    }

    public mutating func operate(enc: Data, mac: Data) -> Data? {
        DigitalKeyProtocol.frameOperate(enc: enc, mac: mac, seq: nextSequence())
    }

    public mutating func u2f(enc: Data, mac: Data) -> Data? {
        DigitalKeyProtocol.frameU2F(enc: enc, mac: mac, seq: nextSequence())
    }
}

// MARK: - Known-answer self test

/// 纯字节层的已知答案自检（不依赖蓝牙/密码学），可与 UI「诊断」按钮或单元测试一起跑。
/// 期望值来自真机抓包与 re/ALGORITHM_0082.md §19/§24 的实际报文。
public enum DigitalKeyProtocolSelfTest {
    /// 返回失败项名称；空数组表示全部通过。
    public static func failures() -> [String] {
        var failed: [String] = []
        func check(_ name: String, _ ok: Bool) {
            if !ok { failed.append(name) }
        }

        // CRC-16/X-25 标准检查值 "123456789" -> 0x906E
        check("crc16-x25.check", DigitalKeyProtocol.crc16X25([UInt8]("123456789".utf8)) == 0x906E)

        // 真机 SELECT AID 帧（docs/digital-key.md §22.3）
        check("frame.selectAid",
              DigitalKeyProtocol.frameSelectAID(seq: 0x21).digitalKeyHexString
                == "55aa21001100a404000ad2760001185347410001af62")

        // 真机 STORE DATA 时刻（0x6b05bc82 = 2026-11-24 16:34:10 UTC），seq 接续 0x22
        check("frame.storeData",
              DigitalKeyProtocol.frameStoreData(unixSeconds: 0x6B05BC82, seq: 0x22).digitalKeyHexString
                == "55aa22000e80e28800075f26046b05bc8208b1")

        // §24.2 抓包解出的 48 字节明文（unlock，sn ASCII）
        let snText = Data("0a197879e6a647bd0003ab6953413868".utf8)
        check("plain48.unlock",
              DigitalKeyProtocol.plain48(sn: snText, opId: 0)?.digitalKeyHexString
                == "022e030801505001010032f0042030613139373837396536613634376264303030336162363935333431333836380000")

        // §26.3 OPERATE 明文
        check("plainOperate.unlock",
              DigitalKeyProtocol.plainOperate(op: 0xA1000001, usedCounts: 23).digitalKeyHexString
                == "8604a100000187040000001780000000")

        // §19.1 抓包同一会话的 eTk/sig -> 重新拼出的 0082 帧（seq=0x25）逐字节一致
        let sn = Data([0x0A, 0x19, 0x78, 0x79, 0xE6, 0xA6, 0x47, 0xBD,
                       0x00, 0x03, 0xAB, 0x69, 0x53, 0x41, 0x38, 0x68])
        let dd = Data([0xAE, 0x76, 0x01, 0x8E, 0xAB, 0x56, 0x5A, 0xDB,
                       0x39, 0x50, 0x67, 0x01, 0xBE, 0x60, 0x4F, 0x05])
        let etk = Data([0x4E, 0x45, 0x57, 0xCD, 0x3B, 0x4C, 0x9B, 0x58,
                        0x3B, 0xDA, 0x82, 0x06, 0xCA, 0xA3, 0xCD, 0xF0,
                        0x1D, 0x5E, 0xDE, 0xC6, 0x89, 0x4C, 0x97, 0xC6,
                        0x3E, 0xBF, 0xAF, 0x42, 0xA2, 0xCC, 0x42, 0xBE,
                        0xDA, 0xD5, 0xEC, 0xB9, 0xD3, 0xFF, 0x3B, 0xF3,
                        0xCF, 0xEF, 0xE1, 0x37, 0xE1, 0x2C, 0x63, 0x45])
        let ose = Data([0x7B, 0x24, 0x93, 0x54, 0xEE, 0x3D, 0xF9, 0x94])
        let sig = Data([0xFE, 0x7F, 0xCB, 0xC3, 0x70, 0x54, 0x4E, 0xA8,
                        0xD9, 0x61, 0xD2, 0x00, 0x7F, 0xA0, 0x29, 0xE8])
        let expectedAuth = "55aa25007a008283907393100a197879e6a647bd0003ab6953413868"
            + "8110ae76018eab565adb39506701be604f05"
            + "82304e4557cd3b4c9b583bda8206caa3cdf01d5edec6894c97c63ebfaf42a2cc42bedad5ecb9d3ff3bf3cfefe137e12c6345"
            + "85087b249354ee3df994"
            + "5f3710fe7fcbc370544ea8d961d2007fa029e8"
            + "9c6b"
        check("frame.auth.capture",
              DigitalKeyProtocol.frameAuth(krIndex: 9, sn: sn, discval: dd, eTk: etk,
                                           ose: ose, sig: sig, seq: 0x25)?.digitalKeyHexString
                == expectedAuth)

        // §23.1 真机 0082 成功应答帧（cmd=5F37，payload 以 9000 结尾，cardSig 在 5F37 10 之后）
        if let raw = Data(digitalKeyHexString: "55aa0800175f3710bf6ed4e4e40a0dd19a298b892b83a517900059e9"),
           let frame = DigitalKeyFrame(raw: raw) {
            check("response.cmd", frame.command == 0x5F37)
            check("response.success", frame.endsWithSuccess)
            check("response.cardSig",
                  frame.payload.dropFirst().prefix(16).digitalKeyHexString == "bf6ed4e4e40a0dd19a298b892b83a517")
            check("response.payload",
                  frame.payload.digitalKeyHexString == "10bf6ed4e4e40a0dd19a298b892b83a5179000")
        } else {
            failed.append("response.parse")
        }

        // FCI 85 08 挑战提取
        let fci = Data([0x5A, 0x10, 0x85, 0x08, 0x87, 0x56, 0xB1, 0x73,
                        0x0B, 0x3C, 0x2F, 0x85, 0x90, 0x00])
        check("extractSga",
              DigitalKeyProtocol.extractSga(from: fci)?.digitalKeyHexString == "8756b1730b3c2f85")

        // IV = 12 零 ‖ counter(BE)
        check("controlIv", DigitalKeyProtocol.controlIV(counter: 1).digitalKeyHexString
                == "00000000000000000000000000000001")

        // pad 与 dkcore.c 一致：至少补一个 0x00，已对齐时补满一整块
        check("pad.34", DigitalKeyProtocol.pad(Data(repeating: 0, count: 34)).count == 48)
        check("pad.15", DigitalKeyProtocol.pad(Data(repeating: 0, count: 15)).count == 32)

        // 证书分块：387B -> 208 + 179，首块 P1=0x08，末块 P1=0x88
        let chunks = DigitalKeyProtocol.storeDataChunks(cert: Data(repeating: 0xAB, count: 387))
        check("certChunks.count", chunks.count == 2)
        check("certChunks.first", chunks.first?.p1 == 0x08 && chunks.first?.p2 == 0 && chunks.first?.data.count == 208)
        check("certChunks.last", chunks.last?.p1 == 0x88 && chunks.last?.p2 == 1 && chunks.last?.data.count == 179)

        return failed
    }
}
