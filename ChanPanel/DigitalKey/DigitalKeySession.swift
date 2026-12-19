//
//  DigitalKeySession.swift
//  ChanPanel · DigitalKey
//
//  握手 / 控车的高层接口。
//
//  ⚠️ 密码学缺口（如实声明，务必读）
//  ─────────────────────────────────────────────────────────────────────────────
//  安卓端的 0082 握手与 8070 控车依赖四个 native 原语（libcywall_wrapper.so）：
//      nativeSessionKeyGenerateLogic(krIndex, rcOse, rcSga)   // 白盒 KDF，产出 S-ENC/S-MAC/TDP
//      nativeSessionKeyCbcNoPadding_cipherInMemory(enc, keyId, mode, data, iv)
//      aesEncrypt(data, key, keyId)                         // IV=data，明文=key，keyId 选静态钥匙
//      saveWrappedKey / savePrivateKey / saveKcom
//  这些原语的核心是官方 .so 里的白盒 AES（wbk_core）：需要按 wrapkey/privkey/kcom 用 722B
//  密钥包 + 上一代 block 现场展开 0x46800 / 0x1C8000 级的查表（wbk_core.h），Swift 侧没有
//  等价的公开算法，也没有可以从材料直接推出密钥的闭式公式。**所以纯 Swift 没有实现它。**
//
//  因此：
//    - `DigitalKeySession.canPerformCrypto == false`（内置实现不存在）
//    - 默认（crypto == nil）时，probe() 可以完成 BLE + SELECT AID + 80E2(STORE DATA)，
//      然后 handshake() 在需要 KDF 的地方抛出 `.cryptoUnavailable`（明确错误，不伪装成功）。
//    - 只有注入实现了 `DigitalKeyCryptoProvider` 的桥（例如将来把官方 SDK 的四个原语
//      以某种方式接到 iOS）时，下面的 KDF→eTk→sig→0082→8070 全流程代码才会真正跑起来。
//      该协议就是给这条桥预留的接缝；本文件不包含任何假密码实现。
//
//  已按 re/ALGORITHM_0082.md §19/§23/§26 与 DigitalKey.kt 写好的流程（provider 可用时）：
//    1. SELECT AID 00A4 后从 FCI 的 85 08 取 rcSga
//    2. STORE DATA 80E2：88 00 07 5F 26 04 <unix32 BE>
//    3. GenerateLogic(krIndex, rcOse, rcSga)；rcOse = 8B 随机数
//    4. engineId = 0x10‖SHA1(personId ASCII)[0..<16]‖0x10‖cywallIdBytes[0..<16]
//       eTk = aesEncrypt(data: rcOse‖rcSga, key: pad(engineId), keyId)
//       sig = right16( aesEncrypt(data: 16×00, key: pad(sn‖discval‖eTk‖rcSga), keyId) )
//    5. 0082：83 <krIndex<<4> 73 ‖ TLV(93,sn) TLV(81,discval) TLV(82,eTk) TLV(85,rcOse) TLV(5F37,sig)
//       ← 5F37 <车端 16B> 9000（6A88 表示卡内无证书 → 先写证书再认证一次）
//    6. 控车：8070，明文 86 04 <op BE> 87 04 <usedCounts BE> 80 00 00 00
//       C-ENC = sessionCBC(enc, mode=.enc, pad 后明文, IV=12零‖counter)
//       C-MAC 输入 = pad(chain‖80 70 80 00 18‖C-ENC)，CBC-MAC(IV=0) 取末 16B 的 [0..<8]
//       chain 更新为 mac16，counter 会话内自增；usedCounts 持久化且只增不减。
//    注：docs/digital-key.md 的 §25「2A23 控车端到端完成」已被 ALGORITHM_0082.md §26 更正：
//        2A23 只是状态轮询，真正命令通道是 SCP03 8070。这里以 §26 为准。
//

import Foundation
import Security
import CryptoKit

// MARK: - Crypto provider seam

public enum DigitalKeyCipherMode: Int {
    case mac = 0
    case enc = 1
    case tdp = 2
}

/// 官方 SDK 四个密码原语的抽象。内置实现不存在（见文件头）；调用方可以注入桥接实现。
/// 语义与 CYWALLController.java 的 native 方法一一对应，**不要修改参数含义**：
///   - `aesEncrypt(data:key:keyId:)` 的 `data` 是 IV（16B），`key` 是明文（16 的倍数）；
///     真正的 AES 密钥由 keyId 指向的静态钥匙提供。
///   - `sessionCbcNoPadding` 的 data 必须已是 16 的倍数；无 padding；`iv` 16B。
public protocol DigitalKeyCryptoProvider: AnyObject {
    /// 必须为 true 才会进入任何密码步骤。
    var isAvailable: Bool { get }
    var providerName: String { get }

    /// 等价于 saveWrappedKey + savePrivateKey + saveKcom(kcom, len, krIndex)。
    func registerMaterial(_ material: DigitalKeyMaterial) throws

    /// 官方 nativeSessionKeyGenerateLogic(keyId, rcOse, rcSga)。
    func sessionKeyGenerateLogic(keyId: Int, rcOse: Data, rcSga: Data) -> Bool

    /// 官方 aesEncrypt(data, dataLen, key, keyLen, keyId)（IV=param1，明文=param2）。
    func aesEncrypt(data: Data, key: Data, keyId: Int) -> Data?

    /// 官方 nativeSessionKeyCbcNoPadding_cipherInMemory(enc, keyId, mode, data, dataLen, iv, ivLen)。
    func sessionCbcNoPadding(encrypt: Bool, keyId: Int, mode: DigitalKeyCipherMode,
                             data: Data, iv: Data) -> Data?
}

public enum DigitalKeyCapabilities {
    public static let materialImportExport = true
    public static let bleScanConnectProbe = true
    public static let preAuthentication = true      // SELECT AID + STORE DATA
    public static let handshake = false              // 0082，需要白盒 KDF
    public static let control = false                // 8070
    public static let whiteBoxKDF = false

    public static let summary =
        "iOS 版支持 CHANVK1 导入/导出、BLE 扫描/连接/服务发现、SELECT AID/STORE DATA 预认证；"
        + "0082 握手与 8070 控车需要注入 DigitalKeyCryptoProvider（官方白盒 KDF 未移植）。"
}

// MARK: - Model types

public struct DigitalKeyAuthenticatedSession {
    public let krIndex: Int
    public let rcSga: Data
    public let rcOse: Data
    /// 0082 应答里的车端 16 字节签名（5F37 10 后面的值）；仅保存，不参与后续计算。
    public let cardSignature: Data?
    /// 控车帧 IV 计数器（12 零 ‖ counter BE），会话内自增，初值 1。
    public var counter: UInt32
    /// SCP03 的 MAC 链（初值 16 个 0）——每条 8070 之后更新，**不能每次清零**。
    public var chain: Data
    public let createdAt: Date

    public init(krIndex: Int, rcSga: Data, rcOse: Data, cardSignature: Data?,
                counter: UInt32 = 1, chain: Data = Data(repeating: 0, count: 16),
                createdAt: Date = Date()) {
        self.krIndex = krIndex
        self.rcSga = rcSga
        self.rcOse = rcOse
        self.cardSignature = cardSignature
        self.counter = counter
        self.chain = chain
        self.createdAt = createdAt
    }

    /// 返回当前 counter 并 +1（与 DigitalKey.Session.nextCounter 一致）。
    public mutating func nextCounter() -> UInt32 {
        let c = counter
        counter = counter &+ 1
        return c
    }
}

public struct DigitalKeyProbeResult: Equatable {
    public let deviceIdentifier: UUID
    public let deviceName: String
    public let profile: DigitalKeyGATTProfile
    public let rcSga: Data
    public let storeDataOK: Bool
    public let cryptoAvailable: Bool
    public let note: String
}

public struct DigitalKeyHandshakeResult {
    public let session: DigitalKeyAuthenticatedSession
    public let probe: DigitalKeyProbeResult
}

public struct DigitalKeyOperateResult: Equatable {
    public let success: Bool
    public let statusWord: UInt16?
    public let command: DigitalKeyCommand
    public let usedCounts: UInt32
    public let counter: UInt32
    public let response: DigitalKeyResponse
}

public enum DigitalKeySessionError: Error, LocalizedError, Equatable {
    case cryptoUnavailable(String)
    case invalidMaterial(String)
    case bluetooth(DigitalKeyBLEError)
    case vehicleNotFound
    case fciChallengeMissing
    case storeDataRejected
    case authenticationRejected(Int)
    case certificateRequiredButMissing
    case kdfFailed
    case cryptoOperationFailed(String)
    case invalidSerialNumber

    public var errorDescription: String? {
        switch self {
        case .cryptoUnavailable(let s): return "密码学不可用：\(s)"
        case .invalidMaterial(let s): return "数字钥匙材料不完整：\(s)"
        case .bluetooth(let e): return "蓝牙错误：\(e.localizedDescription)"
        case .vehicleNotFound: return "未发现车端（可在车旁唤醒车辆后重试，或直接指定已扫描到的 identifier）"
        case .fciChallengeMissing: return "SELECT AID 的 FCI 里没有 85 08 挑战（rcSga）"
        case .storeDataRejected: return "80E2 STORE DATA 未返回预期的 9000"
        case .authenticationRejected(let c): return String(format: "认证被拒（状态字 0x%04X）", c)
        case .certificateRequiredButMissing: return "车端要求先写证书（6A88），但材料里没有 cert"
        case .kdfFailed: return "nativeSessionKeyGenerateLogic 返回 false（会话密钥派生失败）"
        case .cryptoOperationFailed(let s): return "密码学操作失败：\(s)"
        case .invalidSerialNumber: return "sn 不是 32 字节 ASCII，无法构造旧 2A23 明文"
        }
    }
}

// MARK: - Session

public final class DigitalKeySession {

    /// 纯 Swift 内置密码实现是否存在。恒为 false（白盒 KDF 未移植）。
    public static let canPerformCrypto = false
    /// 便于 UI / 日志直接展示的缺口说明。
    public static let cryptoGapDescription =
        "iOS 版未移植白盒 KDF（nativeSessionKeyGenerateLogic / aesEncrypt / "
        + "nativeSessionKeyCbcNoPadding_cipherInMemory 依赖官方 libcywall_wrapper.so 的查表与 722B 密钥包）。"
        + "未注入 DigitalKeyCryptoProvider 时仅支持材料导入导出、BLE 探测与 SELECT AID/STORE DATA 预认证；"
        + "0082 握手与 8070 控车会返回 .cryptoUnavailable。"
    public static let whiteBoxKDFPorted = false

    public let material: DigitalKeyMaterial
    public let ble: DigitalKeyBLEClient
    public let crypto: DigitalKeyCryptoProvider?
    public private(set) var lastProbe: DigitalKeyProbeResult?

    private let logHandler: ((String) -> Void)?
    private var frameBuilder = DigitalKeyFrameBuilder()
    private var lastOse: Data = Data()
    private var materialRegistered = false

    /// 当前实例是否能执行密码步骤（只有注入了可用 provider 才为 true）。
    public var isCryptoReady: Bool { crypto?.isAvailable == true }

    public init(material: DigitalKeyMaterial,
                ble: DigitalKeyBLEClient? = nil,
                crypto: DigitalKeyCryptoProvider? = nil,
                log: ((String) -> Void)? = nil) {
        self.material = material
        self.ble = ble ?? DigitalKeyBLEClient(log: log)
        self.crypto = crypto
        self.logHandler = log
    }

    // MARK: Logging

    private func log(_ message: String) {
        logHandler?(message)
    }

    // MARK: Public – scan

    /// 扫描附近 BLE 设备（按 VIN 命中 → 可连接 → RSSI 排序）。
    public func scan(vin: String? = nil, duration: TimeInterval = 8) async throws -> [DigitalKeyDiscoveredDevice] {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[DigitalKeyDiscoveredDevice], Error>) in
            ble.startScan(vin: vin, duration: duration) { result in
                switch result {
                case .success(let devices):
                    continuation.resume(returning: devices)
                case .failure(let error):
                    continuation.resume(throwing: DigitalKeySessionError.bluetooth(error))
                }
            }
        }
    }

    // MARK: Public – probe (BLE + SELECT AID + STORE DATA)

    /// 只做「扫描 → 连接 → 服务发现/订阅 → SELECT AID → STORE DATA(80E2)」。
    /// 不接触密码学，因此无需 provider 即可运行；结束时连接保持打开（调用方 close() 或继续 handshake）。
    /// - Parameters:
    ///   - vin: 用于 VIN 广播匹配；为空则按 RSSI/可连接排序取第一个。
    ///   - targetIdentifier: 已知 CBPeripheral.identifier 时跳过扫描直接连。
    public func probe(vin: String? = nil,
                      targetIdentifier: UUID? = nil,
                      scanDuration: TimeInterval = 8,
                      responseTimeout: TimeInterval = 8,
                      writeCurrentTime: Bool = true) async throws -> DigitalKeyProbeResult {
        frameBuilder.reset()

        var scanned: DigitalKeyDiscoveredDevice?
        if let identifier = targetIdentifier {
            try await connectOnly(identifier: identifier, timeout: 20)
        } else {
            let devices = try await scan(vin: vin, duration: scanDuration)
            guard let first = devices.first else { throw DigitalKeySessionError.vehicleNotFound }
            scanned = first
            log("目标 \(first.identifier.uuidString) name=\(first.name.isEmpty ? "-" : first.name) rssi=\(first.rssi) hasVIN=\(first.hasVIN)")
            try await connectOnly(identifier: first.identifier, timeout: 20)
        }

        let profile = try await prepareService(timeout: 12)

        // 1) SELECT AID
        let aidFrame = frameBuilder.selectAID()
        let fci = try await requestFrame(aidFrame, options: DigitalKeyResponseOptions(), timeout: responseTimeout)
        guard let sga = DigitalKeyProtocol.extractSga(from: fci.payload) else {
            throw DigitalKeySessionError.fciChallengeMissing
        }
        log("rcSga=\(sga.digitalKeyHexString)")

        // 2) STORE DATA（CURRENT_TIME）
        var storeOK = true
        if writeCurrentTime {
            let now = UInt64(Date().timeIntervalSince1970)
            let frame = frameBuilder.storeData(unixSeconds: now)
            let response = try await requestFrame(frame,
                                                  options: DigitalKeyResponseOptions(expectCommand: DigitalKeyProtocol.statusSuccess),
                                                  timeout: responseTimeout)
            storeOK = response.isSuccess || response.command == DigitalKeyProtocol.statusSuccess
            log("80E2 STORE DATA → cmd=0x\(String(response.command, radix: 16)) payload=\(response.payloadHex)")
            guard storeOK else { throw DigitalKeySessionError.storeDataRejected }
        }

        let identifier = targetIdentifier ?? scanned?.identifier ?? UUID()
        let result = DigitalKeyProbeResult(deviceIdentifier: identifier,
                                           deviceName: scanned?.name ?? ble.connectedPeripheralName ?? "",
                                           profile: profile,
                                           rcSga: sga,
                                           storeDataOK: storeOK,
                                           cryptoAvailable: isCryptoReady,
                                           note: Self.capabilityNote())
        lastProbe = result
        return result
    }

    private static func capabilityNote() -> String {
        if DigitalKeySession.canPerformCrypto {
            return "内置密码实现可用"
        }
        return "内置白盒 KDF 未移植（canPerformCrypto=false）；如需完整握手/控车，请注入 DigitalKeyCryptoProvider。"
    }

    // MARK: Public – handshake

    /// 完整握手：probe（SELECT AID → 80E2）→ 0082（KDF / eTk / sig）→ 成功后返回会话。
    ///
    /// 默认 crypto == nil 时：完成 SELECT AID 与 80E2 后**断开连接**并抛出
    /// `.cryptoUnavailable(...)`。错误信息会说明缺的是哪一段白盒原语。
    public func handshake(vin: String? = nil,
                          targetIdentifier: UUID? = nil,
                          scanDuration: TimeInterval = 8,
                          responseTimeout: TimeInterval = 10) async throws -> DigitalKeyHandshakeResult {
        guard material.isValid else {
            throw DigitalKeySessionError.invalidMaterial(material.missingFields.joined(separator: ", "))
        }

        let probeResult = try await probe(vin: vin, targetIdentifier: targetIdentifier,
                                          scanDuration: scanDuration,
                                          responseTimeout: responseTimeout,
                                          writeCurrentTime: true)

        guard let provider = crypto, provider.isAvailable else {
            ble.disconnect()
            throw DigitalKeySessionError.cryptoUnavailable(Self.cryptoGapDescription)
        }

        try registerMaterialIfNeeded(provider)
        let session = try await performAuthentication(rcSga: probeResult.rcSga)
        log("✅ 双向认证成功")
        return DigitalKeyHandshakeResult(session: session, probe: probeResult)
    }

    private func registerMaterialIfNeeded(_ provider: DigitalKeyCryptoProvider) throws {
        if materialRegistered { return }
        do {
            try provider.registerMaterial(material)
        } catch {
            throw DigitalKeySessionError.cryptoOperationFailed("registerMaterial: \(error.localizedDescription)")
        }
        materialRegistered = true
        log("材料已登记到 \(provider.providerName)（\(material.logSummary)）")
    }

    private func performAuthentication(rcSga: Data) async throws -> DigitalKeyAuthenticatedSession {
        let first = try await authSend(rcSga: rcSga)
        if first.isSuccess {
            log("卡内已有证书，跳过写入")
            return makeSession(rcSga: rcSga, response: first)
        }
        guard first.command == DigitalKeyProtocol.statusReferencedDataNotFound else {
            throw DigitalKeySessionError.authenticationRejected(Int(first.command))
        }

        log("卡内无证书（6A88），写入证书后重新认证")
        try await installCertificate()
        let second = try await authSend(rcSga: rcSga)
        guard second.isSuccess else {
            throw DigitalKeySessionError.authenticationRejected(Int(second.command))
        }
        return makeSession(rcSga: rcSga, response: second)
    }

    /// 组装并发送一次 0082。
    private func authSend(rcSga: Data) async throws -> DigitalKeyResponse {
        guard let provider = crypto, provider.isAvailable else {
            throw DigitalKeySessionError.cryptoUnavailable(Self.cryptoGapDescription)
        }
        guard let sn = material.snData, !sn.isEmpty else {
            throw DigitalKeySessionError.invalidMaterial("sn")
        }
        guard let discval = material.discvalData, !discval.isEmpty else {
            throw DigitalKeySessionError.invalidMaterial("discval")
        }
        guard let cywallId = material.cywallIdData, cywallId.count >= 16 else {
            throw DigitalKeySessionError.invalidMaterial("cywallid")
        }

        let rcOse = try Self.randomBytes(count: 8)
        let generated = provider.sessionKeyGenerateLogic(keyId: material.krindex, rcOse: rcOse, rcSga: rcSga)
        log("GenerateLogic(\(material.krindex)) = \(generated)")
        guard generated else { throw DigitalKeySessionError.kdfFailed }

        let sha1 = Data(Insecure.SHA1.hash(data: Data(material.personid.utf8)))
        guard let engine = DigitalKeyProtocol.buildEngine(sha1: sha1, cywallId: cywallId) else {
            throw DigitalKeySessionError.cryptoOperationFailed("engineId")
        }
        let paddedEngine = DigitalKeyProtocol.pad(engine)

        let context = rcOse + rcSga
        guard let eTk = provider.aesEncrypt(data: context, key: paddedEngine, keyId: material.krindex),
              eTk.count == 48 else {
            throw DigitalKeySessionError.cryptoOperationFailed("eTk")
        }
        let sigInput = DigitalKeyProtocol.pad(sn + discval + eTk + rcSga)
        guard let sigAll = provider.aesEncrypt(data: Data(repeating: 0, count: 16),
                                               key: sigInput,
                                               keyId: material.krindex),
              sigAll.count >= 16 else {
            throw DigitalKeySessionError.cryptoOperationFailed("sig")
        }
        let sig = Data(sigAll.suffix(16))

        log("rcOse=\(rcOse.digitalKeyHexString)")
        log("eTk=\(eTk.digitalKeyHexString)")
        log("sig=\(sig.digitalKeyHexString)")

        guard let frame = frameBuilder.auth(krIndex: material.krindex, sn: sn, discval: discval,
                                            eTk: eTk, ose: rcOse, sig: sig) else {
            throw DigitalKeySessionError.cryptoOperationFailed("0082 frame")
        }
        lastOse = rcOse

        // skipCommand: STORE DATA 的 9000 应答可能被重复投递。
        let response = try await requestFrame(frame,
                                              options: DigitalKeyResponseOptions(skipCommand: DigitalKeyProtocol.statusSuccess),
                                              timeout: 12)
        log("0082 应答 = \(response.rawHex) cmd=0x\(String(response.command, radix: 16))")
        return response
    }

    private func makeSession(rcSga: Data, response: DigitalKeyResponse) -> DigitalKeyAuthenticatedSession {
        let payload = [UInt8](response.payload)
        var cardCrypt: Data?
        if payload.count >= 19, payload[0] == 0x10 {
            cardCrypt = Data(payload[1..<17])
        } else if payload.count >= 19 {
            for i in 0..<(payload.count - 19) {
                if payload[i] == 0x5F, payload[i + 1] == 0x37, payload[i + 2] == 0x10 {
                    cardCrypt = Data(payload[(i + 3)..<(i + 19)])
                    break
                }
            }
        }
        if let cardCrypt = cardCrypt {
            log("cardCrypt=\(cardCrypt.digitalKeyHexString)")
        }
        return DigitalKeyAuthenticatedSession(krIndex: material.krindex,
                                              rcSga: rcSga,
                                              rcOse: lastOse,
                                              cardSignature: cardCrypt,
                                              counter: 1,
                                              chain: Data(repeating: 0, count: 16),
                                              createdAt: Date())
    }

    /// 写钥匙证书（6A88 时）。分块大小受 iOS 单次写上限约束：
    /// chunk = min(208, maximumWriteLength - 12)（frame = 12 + data.count）。
    private func installCertificate() async throws {
        guard let cert = material.certData, !cert.isEmpty else {
            throw DigitalKeySessionError.certificateRequiredButMissing
        }
        let cap = min(208, ble.maximumWriteLength - 12)
        guard cap >= 16 else {
            throw DigitalKeySessionError.cryptoOperationFailed("单次写上限过小（\(ble.maximumWriteLength)B），无法写证书块")
        }
        let chunks = DigitalKeyProtocol.storeDataChunks(cert: cert, maxChunk: cap)
        guard !chunks.isEmpty else {
            throw DigitalKeySessionError.cryptoOperationFailed("证书分块失败")
        }
        log("安装证书：\(cert.count)B / \(chunks.count) 块（单块 \(cap)B）")
        for (index, chunk) in chunks.enumerated() {
            guard let frame = frameBuilder.storeChunk(p1: chunk.p1, p2: chunk.p2, data: chunk.data) else {
                throw DigitalKeySessionError.cryptoOperationFailed("证书块组帧失败")
            }
            _ = try await requestFrame(frame,
                                       options: DigitalKeyResponseOptions(expectCommand: DigitalKeyProtocol.statusSuccess),
                                       timeout: 10)
            log("证书块 \(index + 1)/\(chunks.count) → OK")
        }
    }

    // MARK: Public – SCP03 control (0x8070)

    /// 发一条真正的控车命令（SCP03 8070）。需要可用 provider 与已认证会话。
    ///
    /// - `usedCounts`：车端防重放单调计数器。首次可给 100000；成功后应持久化 `usedCounts + 1`；
    ///   失败时（可能落后于车端）加 1000 并重新握手再试。
    /// - 成功后 session.chain / session.counter 已推进，可继续同一会话发下一条。
    public func operate(session: inout DigitalKeyAuthenticatedSession,
                        command: DigitalKeyCommand,
                        usedCounts: UInt32) async throws -> DigitalKeyOperateResult {
        guard let provider = crypto, provider.isAvailable else {
            throw DigitalKeySessionError.cryptoUnavailable(Self.cryptoGapDescription)
        }

        let plain = DigitalKeyProtocol.plainOperate(op: command.opcode, usedCounts: usedCounts)
        let counter = session.nextCounter()
        let iv = DigitalKeyProtocol.controlIV(counter: counter)

        guard let cEnc = provider.sessionCbcNoPadding(encrypt: true, keyId: session.krIndex,
                                                      mode: .enc, data: plain, iv: iv),
              cEnc.count == 16 else {
            throw DigitalKeySessionError.cryptoOperationFailed("C-ENC")
        }
        guard let macInput = DigitalKeyProtocol.scp03MacInput(chain: session.chain, enc: cEnc) else {
            throw DigitalKeySessionError.cryptoOperationFailed("C-MAC input")
        }
        guard let macFull = provider.sessionCbcNoPadding(encrypt: true, keyId: session.krIndex,
                                                          mode: .mac, data: macInput,
                                                          iv: Data(repeating: 0, count: 16)),
              macFull.count >= 16 else {
            throw DigitalKeySessionError.cryptoOperationFailed("C-MAC")
        }
        let mac16 = Data(macFull.suffix(16))
        session.chain = mac16
        let mac8 = Data(mac16.prefix(8))

        guard let frame = frameBuilder.operate(enc: cEnc, mac: mac8) else {
            throw DigitalKeySessionError.cryptoOperationFailed("8070 frame")
        }
        log("OPERATE op=0x\(String(command.opcode, radix: 16)) usedCounts=\(usedCounts) counter=\(counter)")
        log("OPERATE plain=\(plain.digitalKeyHexString)")

        let response = try await requestFrame(frame,
                                              options: DigitalKeyResponseOptions(wantSuccess: true),
                                              timeout: 10)
        return DigitalKeyOperateResult(success: response.isSuccess,
                                       statusWord: response.statusWord,
                                       command: command,
                                       usedCounts: usedCounts,
                                       counter: counter,
                                       response: response)
    }

    /// 旧 2A23 状态轮询（不是控车命令！仅用于抓包对照/调试）。
    /// 明文：02 2E | 03 08 <op 4+4> | 04 20 <sn ASCII 32> | 00 00；TDP 加密，IV=12零‖counter。
    @available(*, deprecated, message: "2A23 只是状态轮询，不能控车；真正控车请用 operate() / 8070")
    public func sendLegacyStatusPoll(session: inout DigitalKeyAuthenticatedSession,
                                     opId: Int = 0) async throws -> DigitalKeyResponse {
        guard let provider = crypto, provider.isAvailable else {
            throw DigitalKeySessionError.cryptoUnavailable(Self.cryptoGapDescription)
        }
        guard let sn = material.snASCII, sn.count == 32 else {
            throw DigitalKeySessionError.invalidSerialNumber
        }
        guard let plain = DigitalKeyProtocol.plain48(sn: sn, opId: opId) else {
            throw DigitalKeySessionError.cryptoOperationFailed("plain48")
        }
        let counter = session.nextCounter()
        let iv = DigitalKeyProtocol.controlIV(counter: counter)
        guard let ct = provider.sessionCbcNoPadding(encrypt: true, keyId: session.krIndex,
                                                     mode: .tdp, data: plain, iv: iv) else {
            throw DigitalKeySessionError.cryptoOperationFailed("TDP encryption")
        }
        guard let frame = frameBuilder.control(ct: ct) else {
            throw DigitalKeySessionError.cryptoOperationFailed("2A23 frame")
        }
        return try await requestFrame(frame,
                                      options: DigitalKeyResponseOptions(wantSuccess: true),
                                      timeout: 10)
    }

    /// 2A23 心跳（在场保持）。明文 16B，TDP 加密，IV=16 个 0（不占用 counter）。
    public func sendHeartbeat(session: inout DigitalKeyAuthenticatedSession,
                              rssi: Int = -55,
                              offline: Int = 0,
                              apa: Int = 0) async throws -> DigitalKeyResponse {
        guard let provider = crypto, provider.isAvailable else {
            throw DigitalKeySessionError.cryptoUnavailable(Self.cryptoGapDescription)
        }
        let plain = DigitalKeyProtocol.heartbeat16(rssi: rssi, offline: offline, apa: apa)
        guard let ct = provider.sessionCbcNoPadding(encrypt: true, keyId: session.krIndex,
                                                     mode: .tdp, data: plain,
                                                     iv: Data(repeating: 0, count: 16)) else {
            throw DigitalKeySessionError.cryptoOperationFailed("heartbeat encryption")
        }
        guard let frame = frameBuilder.heartbeat(ct: ct) else {
            throw DigitalKeySessionError.cryptoOperationFailed("heartbeat frame")
        }
        return try await requestFrame(frame,
                                      options: DigitalKeyResponseOptions(wantSuccess: true),
                                      timeout: 10)
    }

    /// 诊断特性：U2F 触发（8074，SCP03 封装）。官方对 U2F 常回 6985；默认流程不调用。
    public func sendU2FTrigger(session: inout DigitalKeyAuthenticatedSession) async throws -> DigitalKeyResponse {
        guard let provider = crypto, provider.isAvailable else {
            throw DigitalKeySessionError.cryptoUnavailable(Self.cryptoGapDescription)
        }
        guard let sn = material.snData, !sn.isEmpty else {
            throw DigitalKeySessionError.invalidMaterial("sn")
        }
        guard let tlv = DigitalKeyProtocol.u2fTriggerTlv(sn: sn) else {
            throw DigitalKeySessionError.cryptoOperationFailed("u2f TLV")
        }
        let padded = DigitalKeyProtocol.pad(tlv)
        let counter = session.nextCounter()
        let iv = DigitalKeyProtocol.controlIV(counter: counter)
        guard let cEnc = provider.sessionCbcNoPadding(encrypt: true, keyId: session.krIndex,
                                                       mode: .enc, data: padded, iv: iv) else {
            throw DigitalKeySessionError.cryptoOperationFailed("U2F C-ENC")
        }
        guard let macInput = DigitalKeyProtocol.u2fMacInput(chain: session.chain, enc: cEnc) else {
            throw DigitalKeySessionError.cryptoOperationFailed("U2F MAC input")
        }
        guard let macFull = provider.sessionCbcNoPadding(encrypt: true, keyId: session.krIndex,
                                                          mode: .mac, data: macInput,
                                                          iv: Data(repeating: 0, count: 16)),
              macFull.count >= 16 else {
            throw DigitalKeySessionError.cryptoOperationFailed("U2F C-MAC")
        }
        let mac16 = Data(macFull.suffix(16))
        session.chain = mac16
        guard let frame = frameBuilder.u2f(enc: cEnc, mac: Data(mac16.prefix(8))) else {
            throw DigitalKeySessionError.cryptoOperationFailed("8074 frame")
        }
        return try await requestFrame(frame,
                                      options: DigitalKeyResponseOptions(wantSuccess: true),
                                      timeout: 10)
    }

    // MARK: Public – lifecycle

    /// 断开 BLE。会话结构（chain/counter）留在调用方手里；重新认证后应换新 Session。
    public func close() {
        ble.disconnect()
    }

    // MARK: Async bridges

    private func connectOnly(identifier: UUID, timeout: TimeInterval) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            ble.connect(identifier: identifier, timeout: timeout) { result in
                switch result {
                case .success:
                    continuation.resume(returning: Void())
                case .failure(let error):
                    continuation.resume(throwing: DigitalKeySessionError.bluetooth(error))
                }
            }
        }
    }

    private func prepareService(timeout: TimeInterval) async throws -> DigitalKeyGATTProfile {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<DigitalKeyGATTProfile, Error>) in
            ble.prepareDigitalKeyService(timeout: timeout) { result in
                switch result {
                case .success(let profile):
                    continuation.resume(returning: profile)
                case .failure(let error):
                    continuation.resume(throwing: DigitalKeySessionError.bluetooth(error))
                }
            }
        }
    }

    private func requestFrame(_ frame: Data,
                              options: DigitalKeyResponseOptions,
                              timeout: TimeInterval) async throws -> DigitalKeyResponse {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<DigitalKeyResponse, Error>) in
            ble.request(frame, options: options, timeout: timeout) { result in
                switch result {
                case .success(let response):
                    continuation.resume(returning: response)
                case .failure(let error):
                    continuation.resume(throwing: DigitalKeySessionError.bluetooth(error))
                }
            }
        }
    }

    // MARK: Random

    private static func randomBytes(count: Int) throws -> Data {
        var data = Data(count: count)
        let status: OSStatus = data.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) -> OSStatus in
            guard let base = raw.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, count, base)
        }
        guard status == errSecSuccess else {
            throw DigitalKeySessionError.cryptoOperationFailed("SecRandomCopyBytes status=\(status)")
        }
        return data
    }
}
