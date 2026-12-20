//
//  DigitalKeyBLE.swift
//  ChanPanel · DigitalKey
//
//  车端 BLE 通道（CoreBluetooth）：扫描 / 连接 / 服务发现 / 订阅 INDICATE /
//  写特征 / 通知重组帧 / 超时与日志。
//
//  真实 GATT（来源 re/ALGORITHM_0082.md §20.2、docs/digital-key.md）：
//    服务  160edd70-4d08-401d-b994-7c905c171728
//    写入  5db803c8-3db3-49c8-983f-af3ed48ce849   properties=0x08 WRITE
//    通知  5701cebb-6dac-44e5-80a3-42ca901c06ad   properties=0x20 INDICATE
//    CCCD  00002902-0000-1000-8000-00805f9b34fb（iOS 的 setNotifyValue 自动写）
//
//  与安卓端的差异（iOS 没有对应公开 API）：
//    - 没有 MAC 地址：用 CBPeripheral.identifier（UUID）标识设备并持久化。
//    - 没有 requestMtu：iOS 自动协商 ATT MTU；这里用
//      maximumWriteValueLength(for: .withResponse) 得到单次可写字节数，超长就报
//      .frameTooLong，绝不把一整帧偷偷拆成多次写（车端不认 Long Write）。
//    - 不能设置 legacy/PHY 扫描参数；扫描用 nil services（车广播可能是 iBeacon 形态）。
//    - VIN 从 ManufacturerData（CB 已剥掉公司 ID）里按 ASCII 子串匹配，允许去掉首字符。
//
//  所有回调与 completion 都在主队列；公开方法可从任意线程调用（内部 dispatch 到主队列）。
//

import Foundation
import CoreBluetooth

// MARK: - Public types

public enum DigitalKeyBLEState: String {
    case unknown
    case resetting
    case unsupported
    case unauthorized
    case poweredOff
    case poweredOn
}

public enum DigitalKeyBLEError: Error, LocalizedError, Equatable {
    case bluetoothUnavailable(String)
    case poweredOff
    case unauthorized
    case unsupported
    case busy(String)
    case timeout(String)
    case peripheralNotFound
    case notConnected
    case serviceNotFound
    case writeCharacteristicMissing
    case indicateCharacteristicMissing
    case characteristicSubscriptionFailed(String)
    case connectFailed(String?)
    case disconnected(String?)
    case writeFailed(String?)
    case frameTooLong(Int, Int)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .bluetoothUnavailable(let s): return "蓝牙不可用：\(s)"
        case .poweredOff: return "蓝牙未开启"
        case .unauthorized: return "没有蓝牙使用权限"
        case .unsupported: return "设备不支持 BLE"
        case .busy(let s): return "蓝牙操作忙：\(s)"
        case .timeout(let s): return "超时：\(s)"
        case .peripheralNotFound: return "找不到该外设（需要先扫描，或系统不认识这个 identifier）"
        case .notConnected: return "尚未连接车端"
        case .serviceNotFound: return "未发现数字钥匙服务 160edd70-…"
        case .writeCharacteristicMissing: return "未找到写特征 5db803c8-…"
        case .indicateCharacteristicMissing: return "未找到通知特征 5701cebb-…"
        case .characteristicSubscriptionFailed(let s): return "订阅通知失败：\(s)"
        case .connectFailed(let s): return "连接失败：\(s ?? "未知错误")"
        case .disconnected(let s): return "连接已断开：\(s ?? "对端主动断开")"
        case .writeFailed(let s): return "写特征失败：\(s ?? "未知错误")"
        case .frameTooLong(let n, let maxValue): return "帧长度 \(n)B 超过单次写上限 \(maxValue)B"
        case .cancelled: return "操作已取消"
        }
    }
}

public struct DigitalKeyDiscoveredDevice: Equatable {
    public let identifier: UUID
    public let name: String
    public let rssi: Int
    public let isConnectable: Bool
    /// 广播里是否含当前 VIN（iBeacon 厂商数据里是去掉首字符的 16 位 VIN）。
    public let hasVIN: Bool

    public init(identifier: UUID, name: String, rssi: Int, isConnectable: Bool, hasVIN: Bool) {
        self.identifier = identifier
        self.name = name
        self.rssi = rssi
        self.isConnectable = isConnectable
        self.hasVIN = hasVIN
    }
}

public struct DigitalKeyGATTProfile: Equatable {
    public let serviceUUID: String
    public let writeCharacteristicUUID: String
    public let indicateCharacteristicUUID: String
    /// ATT 单次写上限（= MTU - 3），由 iOS 协商后给出，不是客户端可设置的。
    public let maximumWriteLength: Int

    public init(serviceUUID: String, writeCharacteristicUUID: String,
                indicateCharacteristicUUID: String, maximumWriteLength: Int) {
        self.serviceUUID = serviceUUID
        self.writeCharacteristicUUID = writeCharacteristicUUID
        self.indicateCharacteristicUUID = indicateCharacteristicUUID
        self.maximumWriteLength = maximumWriteLength
    }
}

public struct DigitalKeyResponse: Equatable {
    public let frame: DigitalKeyFrame

    public init(frame: DigitalKeyFrame) { self.frame = frame }

    public var command: UInt16 { frame.command }
    public var payload: Data { frame.payload }
    public var raw: Data { frame.raw }
    public var statusWord: UInt16? { frame.trailingStatusWord }
    public var isSuccess: Bool { frame.endsWithSuccess }
    public var payloadHex: String { frame.payloadHex }
    public var rawHex: String { frame.rawHex }
}

public struct DigitalKeyResponseOptions: Equatable {
    /// 只接受该 cmd 的帧；nil 表示任意。
    public var expectCommand: UInt16?
    /// 跳过该 cmd 的帧（上一命令重复投递的 9000 应答）。
    public var skipCommand: UInt16?
    /// 只接受末尾状态字为 9000 的帧。
    public var wantSuccess: Bool

    public init(expectCommand: UInt16? = nil, skipCommand: UInt16? = nil, wantSuccess: Bool = false) {
        self.expectCommand = expectCommand
        self.skipCommand = skipCommand
        self.wantSuccess = wantSuccess
    }
}

// MARK: - VIN matcher

public enum DigitalKeyVINMatcher {
    /// 在广播字节里找 VIN（原串或去掉首字符的 16 位），大小写不敏感。
    public static func matches(advertisement: Data, vin: String) -> Bool {
        let v = vin.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard v.count >= 8 else { return false }
        let hay = [UInt8](advertisement)
        if containsASCII(hay, v) { return true }
        let dropped = String(v.dropFirst())
        return dropped.count >= 8 && containsASCII(hay, dropped)
    }

    static func containsASCII(_ haystack: [UInt8], _ needle: String) -> Bool {
        let n = [UInt8](needle.utf8)
        guard !n.isEmpty, n.count <= haystack.count else { return false }
        var i = 0
        while i + n.count <= haystack.count {
            var j = 0
            var ok = true
            while j < n.count {
                if upper(haystack[i + j]) != n[j] { ok = false; break }
                j += 1
            }
            if ok { return true }
            i += 1
        }
        return false
    }

    private static func upper(_ b: UInt8) -> UInt8 {
        (b >= 0x61 && b <= 0x7A) ? (b - 0x20) : b
    }
}

// MARK: - Delegate contexts (main queue only)

private struct DKScanContext {
    let token: UUID
    let vin: String?
    let stopOnVINMatch: Bool
    let duration: TimeInterval
    let completion: (Result<[DigitalKeyDiscoveredDevice], DigitalKeyBLEError>) -> Void
    var candidates: [UUID: DigitalKeyDiscoveredDevice]
}

private struct DKConnectContext {
    let token: UUID
    let completion: (Result<Void, DigitalKeyBLEError>) -> Void
}

private struct DKSetupContext {
    let token: UUID
    let completion: (Result<DigitalKeyGATTProfile, DigitalKeyBLEError>) -> Void
    var service: CBService?
    var subscribedCharacteristic: CBCharacteristic?
    var remainingServices: Int = 0
    var fallbackWrite: CBCharacteristic?
    var fallbackIndicate: CBCharacteristic?
}

private struct DKWriteContext {
    let token: UUID
    let completion: (Result<Void, DigitalKeyBLEError>) -> Void
}

private struct DKPendingRequest {
    let token: UUID
    let options: DigitalKeyResponseOptions
    let completion: (Result<DigitalKeyResponse, DigitalKeyBLEError>) -> Void
}

// MARK: - Client

public final class DigitalKeyBLEClient: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {

    // 真实 UUID（不要改）。
    public static let serviceUUID = CBUUID(string: "160edd70-4d08-401d-b994-7c905c171728")
    public static let writeCharacteristicUUID = CBUUID(string: "5db803c8-3db3-49c8-983f-af3ed48ce849")
    public static let indicateCharacteristicUUID = CBUUID(string: "5701cebb-6dac-44e5-80a3-42ca901c06ad")
    public static let serviceUUIDString = "160edd70-4d08-401d-b994-7c905c171728"
    public static let writeCharacteristicUUIDString = "5db803c8-3db3-49c8-983f-af3ed48ce849"
    public static let indicateCharacteristicUUIDString = "5701cebb-6dac-44e5-80a3-42ca901c06ad"
    public static let deviceName = "CHANGAN"

    // 长安车控 4.7.3（BleKeyClient$Config）使用的 16-bit 服务/特征：FFF0 / FFF1 / FFF2。
    public static let caServiceUUID = CBUUID(string: "FFF0")
    public static let caWriteCharacteristicUUID = CBUUID(string: "FFF1")
    public static let caIndicateCharacteristicUUID = CBUUID(string: "FFF2")
    public static let caServiceUUIDString = "FFF00000-0000-1000-8000-00805F9B34FB"
    public static let caWriteCharacteristicUUIDString = "FFF10000-0000-1000-8000-00805F9B34FB"
    public static let caIndicateCharacteristicUUIDString = "FFF20000-0000-1000-8000-00805F9B34FB"

    // MARK: Observable state (main queue)

    public private(set) var bleState: DigitalKeyBLEState = .unknown
    public private(set) var isConnected: Bool = false
    public private(set) var isPrepared: Bool = false
    public private(set) var maximumWriteLength: Int = 20
    public private(set) var connectedPeripheralName: String?
    public private(set) var lastResponse: DigitalKeyResponse?
    public private(set) var logHistory: [String] = []

    public var onStateChange: ((DigitalKeyBLEState) -> Void)?
    public var onConnectionChange: ((Bool) -> Void)?
    public var onUnsolicitedFrame: ((DigitalKeyResponse) -> Void)?

    // MARK: Private state

    private let logHandler: ((String) -> Void)?
    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var discoveredPeripherals: [UUID: CBPeripheral] = [:]
    private var writeCharacteristic: CBCharacteristic?
    private var indicateCharacteristic: CBCharacteristic?
    private var streamDecoder = DigitalKeyFrameStreamDecoder()

    private var scanContext: DKScanContext?
    private var activeScanToken: UUID?
    private var connectContext: DKConnectContext?
    private var setupContext: DKSetupContext?
    private var writeContext: DKWriteContext?
    private var pendingRequest: DKPendingRequest?

    // MARK: Init

    public init(log: ((String) -> Void)? = nil) {
        self.logHandler = log
        super.init()
        self.central = CBCentralManager(delegate: self, queue: .main,
                                        options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    // MARK: Derived

    /// 已连接、服务/特征已就绪才为 true。
    public var isReady: Bool {
        isConnected && isPrepared && writeCharacteristic != nil && indicateCharacteristic != nil
    }

    /// 当前连接下证书分块的大小上限（frame = 12 + data.count）。
    public var certificateChunkCapacity: Int {
        max(0, min(208, maximumWriteLength - 12))
    }

    // MARK: Logging

    private func logLine(_ message: String) {
        if logHistory.count >= 500 { logHistory.removeFirst(logHistory.count - 400) }
        logHistory.append(message)
        logHandler?(message)
    }

    // MARK: Scanning

    /// 扫一轮附近的 BLE 外设。结果按 VIN 命中 → 可连接 → RSSI 降序排序。
    /// - Parameters:
    ///   - vin: 本机 VIN；广播里出现（或去掉首字符）即标记 hasVIN 并（可选）提前结束扫描。
    ///   - duration: 扫描总时长。
    public func startScan(vin: String? = nil,
                          duration: TimeInterval = 8,
                          stopOnVINMatch: Bool = true,
                          completion: @escaping (Result<[DigitalKeyDiscoveredDevice], DigitalKeyBLEError>) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { completion(.failure(.cancelled)); return }
            self.beginScan(vin: vin, duration: duration,
                           stopOnVINMatch: stopOnVINMatch, completion: completion)
        }
    }

    private func beginScan(vin: String?, duration: TimeInterval, stopOnVINMatch: Bool,
                           completion: @escaping (Result<[DigitalKeyDiscoveredDevice], DigitalKeyBLEError>) -> Void) {
        if scanContext != nil { completion(.failure(.busy("正在扫描"))); return }
        let state = central.state
        // CBCentralManager 刚创建时是 .unknown，稍后才回调 poweredOn；此时排队等状态回调，不能直接判失败。
        guard state == .poweredOn || state == .unknown || state == .resetting else {
            completion(.failure(stateError()))
            return
        }

        let token = UUID()
        let v = (vin ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        scanContext = DKScanContext(token: token, vin: v, stopOnVINMatch: stopOnVINMatch,
                                    duration: duration, completion: completion, candidates: [:])
        if state == .poweredOn {
            launchScan(token: token, duration: duration, vin: v)
        } else {
            logLine("[scan] waiting for bluetooth state (current=\(state.rawValue)) ...")
        }
    }

    private func launchScan(token: UUID, duration: TimeInterval, vin: String) {
        guard let ctx = scanContext, ctx.token == token, activeScanToken != token else { return }
        guard central.state == .poweredOn else { return }
        activeScanToken = token
        logLine("[scan] start duration=\(duration)s vin=\(vin.isEmpty ? "-" : vin)")
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, duration)) { [weak self] in
            self?.finishScan(token: token, failure: nil)
        }
    }

    /// 提前停止扫描并把已看到的候选返回给 scan 的 completion（不影响连接）。
    public func stopScan() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let ctx = self.scanContext else { return }
            self.finishScan(token: ctx.token, failure: nil)
        }
    }

    private func finishScan(token: UUID, failure: DigitalKeyBLEError?) {
        guard let ctx = scanContext, ctx.token == token else { return }
        scanContext = nil
        activeScanToken = nil
        central.stopScan()
        if let failure = failure {
            logLine("[scan] failed: \(failure.localizedDescription)")
            ctx.completion(.failure(failure))
            return
        }
        let devices = ctx.candidates.values.sorted { a, b in
            if a.hasVIN != b.hasVIN { return a.hasVIN }
            if a.isConnectable != b.isConnectable { return a.isConnectable }
            return a.rssi > b.rssi
        }
        logLine("[scan] finished: \(devices.count) device(s)")
        ctx.completion(.success(devices))
    }

    private func stateError() -> DigitalKeyBLEError {
        switch central.state {
        case .poweredOff: return .poweredOff
        case .unauthorized: return .unauthorized
        case .unsupported: return .unsupported
        default: return .bluetoothUnavailable("state=\(bleState.rawValue)")
        }
    }

    private func mapState(_ state: CBManagerState) -> DigitalKeyBLEState {
        switch state {
        case .poweredOn: return .poweredOn
        case .poweredOff: return .poweredOff
        case .unauthorized: return .unauthorized
        case .unsupported: return .unsupported
        case .resetting: return .resetting
        case .unknown: return .unknown
        @unknown default: return .unknown
        }
    }

    // MARK: Connecting

    /// 连接已扫描到的外设（或用 centralized retrieve 得到的 UUID）。
    public func connect(identifier: UUID,
                        timeout: TimeInterval = 20,
                        completion: @escaping (Result<Void, DigitalKeyBLEError>) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { completion(.failure(.cancelled)); return }
            self.beginConnect(identifier: identifier, timeout: timeout, completion: completion)
        }
    }

    private func beginConnect(identifier: UUID, timeout: TimeInterval,
                              completion: @escaping (Result<Void, DigitalKeyBLEError>) -> Void) {
        if connectContext != nil || setupContext != nil {
            completion(.failure(.busy("正在连接/发现服务")))
            return
        }
        guard central.state == .poweredOn else { completion(.failure(stateError())); return }
        guard let target = discoveredPeripherals[identifier]
                ?? central.retrievePeripherals(withIdentifiers: [identifier]).first else {
            completion(.failure(.peripheralNotFound))
            return
        }

        if let scanCtx = scanContext { finishScan(token: scanCtx.token, failure: nil) }
        if let current = peripheral, current !== target, current.state == .connected {
            central.cancelPeripheralConnection(current)
        }

        peripheral = target
        target.delegate = self
        writeCharacteristic = nil
        indicateCharacteristic = nil
        isPrepared = false
        maximumWriteLength = 20
        streamDecoder.reset()
        lastResponse = nil
        connectedPeripheralName = target.name

        if target.state == .connected {
            isConnected = true
            logLine("[ble] already connected \(identifier.uuidString)")
            completion(.success(Void()))
            return
        }

        let token = UUID()
        connectContext = DKConnectContext(token: token, completion: completion)
        logLine("[ble] connecting \(identifier.uuidString) ...")
        central.connect(target, options: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.1, timeout)) { [weak self] in
            self?.failConnect(token: token, error: .timeout("连接超时"))
        }
    }

    private func failConnect(token: UUID, error: DigitalKeyBLEError) {
        guard let ctx = connectContext, ctx.token == token else { return }
        connectContext = nil
        logLine("[ble] connect failed: \(error.localizedDescription)")
        ctx.completion(.failure(error))
    }

    // MARK: Service discovery / subscribe

    /// 发现服务 + 特征，订阅 INDICATE，读出单次写上限。
    public func prepareDigitalKeyService(timeout: TimeInterval = 12,
                                         completion: @escaping (Result<DigitalKeyGATTProfile, DigitalKeyBLEError>) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { completion(.failure(.cancelled)); return }
            self.beginPrepare(timeout: timeout, completion: completion)
        }
    }

    private func beginPrepare(timeout: TimeInterval,
                              completion: @escaping (Result<DigitalKeyGATTProfile, DigitalKeyBLEError>) -> Void) {
        if setupContext != nil || connectContext != nil {
            completion(.failure(.busy("正在发现服务")))
            return
        }
        guard isConnected, let p = peripheral else { completion(.failure(.notConnected)); return }

        if isPrepared, let w = writeCharacteristic, let i = indicateCharacteristic {
            let profile = DigitalKeyGATTProfile(serviceUUID: w.service?.uuid.uuidString ?? DigitalKeyBLEClient.serviceUUIDString,
                                                writeCharacteristicUUID: w.uuid.uuidString,
                                                indicateCharacteristicUUID: i.uuid.uuidString,
                                                maximumWriteLength: maximumWriteLength)
            completion(.success(profile))
            return
        }

        let token = UUID()
        setupContext = DKSetupContext(token: token, completion: completion, service: nil, subscribedCharacteristic: nil)
        logLine("[ble] discovering services ...")
        p.discoverServices(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.1, timeout)) { [weak self] in
            self?.failSetup(token: token, error: .timeout("服务发现/订阅超时"))
        }
    }

    private func failSetup(token: UUID, error: DigitalKeyBLEError) {
        guard let ctx = setupContext, ctx.token == token else { return }
        setupContext = nil
        logLine("[ble] setup failed: \(error.localizedDescription)")
        ctx.completion(.failure(error))
    }

    // MARK: Write

    /// 写一帧到写特征（withResponse），等 didWriteValueFor。
    /// 长度超过单次写上限直接 .frameTooLong，不做隐式分片。
    public func write(_ data: Data, timeout: TimeInterval = 5,
                      completion: @escaping (Result<Void, DigitalKeyBLEError>) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { completion(.failure(.cancelled)); return }
            self.beginWrite(data, timeout: timeout, completion: completion)
        }
    }

    private func beginWrite(_ data: Data, timeout: TimeInterval,
                            completion: @escaping (Result<Void, DigitalKeyBLEError>) -> Void) {
        if writeContext != nil || pendingRequest != nil {
            completion(.failure(.busy("正在写入")))
            return
        }
        guard isConnected, let p = peripheral, let ch = writeCharacteristic else {
            completion(.failure(.notConnected))
            return
        }
        guard data.count <= maximumWriteLength else {
            completion(.failure(.frameTooLong(data.count, maximumWriteLength)))
            return
        }
        let token = UUID()
        writeContext = DKWriteContext(token: token, completion: completion)
        logLine("[ble] write \(data.count)B")
        p.writeValue(data, for: ch, type: .withResponse)
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.1, timeout)) { [weak self] in
            self?.failWrite(token: token, error: .timeout("写特征超时"))
        }
    }

    private func failWrite(token: UUID, error: DigitalKeyBLEError) {
        guard let ctx = writeContext, ctx.token == token else { return }
        writeContext = nil
        logLine("[ble] write failed: \(error.localizedDescription)")
        ctx.completion(.failure(error))
    }

    // MARK: Request / response

    /// 写一帧并等匹配的应答帧（通知流按帧重组）。
    public func request(_ frame: Data,
                        options: DigitalKeyResponseOptions = DigitalKeyResponseOptions(),
                        timeout: TimeInterval = 10,
                        completion: @escaping (Result<DigitalKeyResponse, DigitalKeyBLEError>) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { completion(.failure(.cancelled)); return }
            self.beginRequest(frame, options: options, timeout: timeout, completion: completion)
        }
    }

    private func beginRequest(_ frame: Data, options: DigitalKeyResponseOptions, timeout: TimeInterval,
                              completion: @escaping (Result<DigitalKeyResponse, DigitalKeyBLEError>) -> Void) {
        if pendingRequest != nil || writeContext != nil {
            completion(.failure(.busy("上一条请求未结束")))
            return
        }
        guard isConnected, let p = peripheral, let ch = writeCharacteristic else {
            completion(.failure(.notConnected))
            return
        }
        guard frame.count <= maximumWriteLength else {
            completion(.failure(.frameTooLong(frame.count, maximumWriteLength)))
            return
        }

        let token = UUID()
        pendingRequest = DKPendingRequest(token: token, options: options, completion: completion)
        streamDecoder.reset()
        logLine("[ble] → \(frame.digitalKeyHexString)")
        p.writeValue(frame, for: ch, type: .withResponse)
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.1, timeout)) { [weak self] in
            self?.failRequest(token: token, error: .timeout("等待应答超时"))
        }
    }

    private func failRequest(token: UUID, error: DigitalKeyBLEError) {
        guard let req = pendingRequest, req.token == token else { return }
        pendingRequest = nil
        logLine("[ble] request failed: \(error.localizedDescription)")
        req.completion(.failure(error))
    }

    /// 主动断开并取消进行中的操作（当前扫描会以已看到的结果结束）。
    public func disconnect() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if let ctx = self.scanContext { self.finishScan(token: ctx.token, failure: nil) }
            if let p = self.peripheral {
                self.central.cancelPeripheralConnection(p)
            } else {
                self.isConnected = false
                self.isPrepared = false
            }
        }
    }

    /// 失败所有进行中的等待（断链/蓝牙关闭时）。
    private func failActiveIO(_ error: DigitalKeyBLEError) {
        if let ctx = connectContext { connectContext = nil; ctx.completion(.failure(error)) }
        if let ctx = setupContext { setupContext = nil; ctx.completion(.failure(error)) }
        if let ctx = writeContext { writeContext = nil; ctx.completion(.failure(error)) }
        if let req = pendingRequest { pendingRequest = nil; req.completion(.failure(error)) }
    }

    // MARK: CBCentralManagerDelegate

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let mapped = mapState(central.state)
        bleState = mapped
        logLine("[ble] state=\(mapped.rawValue)")
        onStateChange?(mapped)

        if mapped != .poweredOn {
            let err = stateError()
            if let ctx = scanContext { finishScan(token: ctx.token, failure: err) }
            failActiveIO(err)
        } else if let ctx = scanContext, activeScanToken == nil {
            // 初始化完成：自动开始此前因 unknown/resetting 排队的扫描。
            launchScan(token: ctx.token, duration: ctx.duration, vin: ctx.vin ?? "")
        }
    }

    public func centralManager(_ central: CBCentralManager,
                               didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any],
                               rssi RSSI: NSNumber) {
        guard let ctx = scanContext else { return }

        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            ?? peripheral.name ?? ""
        let manufacturer = (advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data) ?? Data()
        let connectable = (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue ?? true
        let vin = ctx.vin ?? ""

        var payloads: [Data] = [manufacturer]
        if let serviceData = advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data] {
            for (_, d) in serviceData { payloads.append(d) }
        }
        var hasVIN = false
        if !vin.isEmpty {
            hasVIN = payloads.contains { DigitalKeyVINMatcher.matches(advertisement: $0, vin: vin) }
                || DigitalKeyVINMatcher.matches(advertisement: Data(name.utf8), vin: vin)
        }

        let device = DigitalKeyDiscoveredDevice(identifier: peripheral.identifier,
                                                name: name,
                                                rssi: RSSI.intValue,
                                                isConnectable: connectable,
                                                hasVIN: hasVIN)
        discoveredPeripherals[peripheral.identifier] = peripheral

        if let old = scanContext?.candidates[peripheral.identifier] {
            if device.rssi >= old.rssi || (device.hasVIN && !old.hasVIN) {
                scanContext?.candidates[peripheral.identifier] = device
            }
        } else {
            scanContext?.candidates[peripheral.identifier] = device
        }

        let serviceNames = ((advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? [])
            .map { $0.uuidString }.joined(separator: ",")
        logLine("[scan] \(peripheral.identifier.uuidString) name=\(name.isEmpty ? "-" : name) "
            + "rssi=\(RSSI.intValue) connectable=\(connectable) vin=\(hasVIN) "
            + "svc=\(serviceNames.isEmpty ? "-" : serviceNames)")

        if hasVIN && ctx.stopOnVINMatch {
            finishScan(token: ctx.token, failure: nil)
        }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard let ctx = connectContext, peripheral === self.peripheral else { return }
        connectContext = nil
        isConnected = true
        connectedPeripheralName = peripheral.name
        logLine("[ble] connected \(peripheral.identifier.uuidString)")
        onConnectionChange?(true)
        ctx.completion(.success(Void()))
    }

    public func centralManager(_ central: CBCentralManager,
                               didFailToConnect peripheral: CBPeripheral,
                               error: Error?) {
        guard let ctx = connectContext, peripheral === self.peripheral else { return }
        connectContext = nil
        let message = error?.localizedDescription
        logLine("[ble] didFailToConnect \(message ?? "—")")
        ctx.completion(.failure(.connectFailed(message)))
    }

    public func centralManager(_ central: CBCentralManager,
                               didDisconnectPeripheral peripheral: CBPeripheral,
                               error: Error?) {
        guard peripheral === self.peripheral else { return }
        let message = error?.localizedDescription
        logLine("[ble] disconnected \(message ?? "ok")")
        isConnected = false
        isPrepared = false
        writeCharacteristic = nil
        indicateCharacteristic = nil
        if peripheral === self.peripheral { self.peripheral = nil }
        onConnectionChange?(false)
        failActiveIO(.disconnected(message))
    }

    // MARK: CBPeripheralDelegate

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let ctx = setupContext, peripheral === self.peripheral else { return }
        if let error = error {
            failSetup(token: ctx.token, error: .connectFailed(error.localizedDescription))
            return
        }
        let services = peripheral.services ?? []
        logLine("[ble] services: \(services.map { $0.uuid.uuidString }.joined(separator: ", "))")
        // 4.7.3 BleKeyClient 顺序：优先配置的 160edd70…/FFF0；服务不存在时遍历全部服务，按可写/可通知特征兜底。
        if let preferred = services.first(where: { $0.uuid == DigitalKeyBLEClient.serviceUUID })
            ?? services.first(where: { $0.uuid == DigitalKeyBLEClient.caServiceUUID }) {
            setupContext?.service = preferred
            setupContext?.remainingServices = 1
            logLine("[ble] preferred service \(preferred.uuid.uuidString), discovering characteristics ...")
            peripheral.discoverCharacteristics(nil, for: preferred)
        } else if !services.isEmpty {
            setupContext?.service = nil
            setupContext?.remainingServices = services.count
            setupContext?.fallbackWrite = nil
            setupContext?.fallbackIndicate = nil
            logLine("[ble] no preferred service; generic fallback across \(services.count) services ...")
            for service in services { peripheral.discoverCharacteristics(nil, for: service) }
        } else {
            failSetup(token: ctx.token, error: .serviceNotFound)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didDiscoverCharacteristicsFor service: CBService,
                           error: Error?) {
        guard let ctx = setupContext, peripheral === self.peripheral else { return }

        if let selected = ctx.service {
            guard service === selected else { return }
            if let error = error {
                failSetup(token: ctx.token, error: .connectFailed(error.localizedDescription))
                return
            }
            let chars = service.characteristics ?? []
            logChars(chars, service: service)
            let isCAProfile = service.uuid == DigitalKeyBLEClient.caServiceUUID
            let expectedWrite = isCAProfile ? DigitalKeyBLEClient.caWriteCharacteristicUUID : DigitalKeyBLEClient.writeCharacteristicUUID
            let expectedIndicate = isCAProfile ? DigitalKeyBLEClient.caIndicateCharacteristicUUID : DigitalKeyBLEClient.indicateCharacteristicUUID
            let write = chars.first(where: { $0.uuid == expectedWrite })
                ?? chars.first(where: { $0.properties.contains(.write) || $0.properties.contains(.writeWithoutResponse) })
            let indicate = chars.first(where: { $0.uuid == expectedIndicate })
                ?? chars.first(where: { $0.properties.contains(.indicate) || $0.properties.contains(.notify) })
            guard let writeChar = write else {
                failSetup(token: ctx.token, error: .writeCharacteristicMissing)
                return
            }
            guard let indicateChar = indicate else {
                failSetup(token: ctx.token, error: .indicateCharacteristicMissing)
                return
            }
            activateCharacteristics(write: writeChar, indicate: indicateChar, peripheral: peripheral)
            return
        }

        // Generic fallback：每个 service 回调一次，挑第一个可写和第一个可通知特征。
        if let error = error {
            logLine("[ble] fallback service \(service.uuid.uuidString) characteristics error: \(error.localizedDescription)")
        } else {
            let chars = service.characteristics ?? []
            logChars(chars, service: service)
            if setupContext?.fallbackWrite == nil {
                setupContext?.fallbackWrite = chars.first(where: { $0.properties.contains(.write) || $0.properties.contains(.writeWithoutResponse) })
            }
            if setupContext?.fallbackIndicate == nil {
                setupContext?.fallbackIndicate = chars.first(where: { $0.properties.contains(.indicate) || $0.properties.contains(.notify) })
            }
        }
        guard var mutableCtx = setupContext, mutableCtx.token == ctx.token else { return }
        mutableCtx.remainingServices = max(0, mutableCtx.remainingServices - 1)
        setupContext = mutableCtx
        guard mutableCtx.remainingServices == 0 else { return }
        guard let writeChar = mutableCtx.fallbackWrite else {
            failSetup(token: ctx.token, error: .writeCharacteristicMissing)
            return
        }
        guard let indicateChar = mutableCtx.fallbackIndicate else {
            failSetup(token: ctx.token, error: .indicateCharacteristicMissing)
            return
        }
        logLine("[ble] generic fallback selected write=\(writeChar.uuid.uuidString) notify=\(indicateChar.uuid.uuidString)")
        activateCharacteristics(write: writeChar, indicate: indicateChar, peripheral: peripheral)
    }

    private func logChars(_ chars: [CBCharacteristic], service: CBService) {
        let summary = chars.map { "\($0.uuid.uuidString)(0x\(String($0.properties.rawValue, radix: 16)))" }
            .joined(separator: ", ")
        logLine("[ble] characteristics \(service.uuid.uuidString): \(summary)")
    }

    private func activateCharacteristics(write: CBCharacteristic, indicate: CBCharacteristic, peripheral: CBPeripheral) {
        writeCharacteristic = write
        indicateCharacteristic = indicate
        setupContext?.subscribedCharacteristic = indicate
        logLine("[ble] write=\(write.uuid.uuidString) indicate=\(indicate.uuid.uuidString), subscribing ...")
        peripheral.setNotifyValue(true, for: indicate)
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didUpdateNotificationStateFor characteristic: CBCharacteristic,
                           error: Error?) {
        guard let ctx = setupContext, peripheral === self.peripheral else { return }
        guard characteristic === ctx.subscribedCharacteristic || characteristic === indicateCharacteristic else { return }
        if let error = error {
            failSetup(token: ctx.token, error: .characteristicSubscriptionFailed(error.localizedDescription))
            return
        }
        guard characteristic.isNotifying else {
            failSetup(token: ctx.token, error: .characteristicSubscriptionFailed("isNotifying=false"))
            return
        }

        maximumWriteLength = peripheral.maximumWriteValueLength(for: .withResponse)
        isPrepared = true
        setupContext = nil
        let profile = DigitalKeyGATTProfile(serviceUUID: characteristic.service?.uuid.uuidString ?? DigitalKeyBLEClient.serviceUUIDString,
                                            writeCharacteristicUUID: writeCharacteristic?.uuid.uuidString
                                                ?? DigitalKeyBLEClient.writeCharacteristicUUIDString,
                                            indicateCharacteristicUUID: characteristic.uuid.uuidString,
                                            maximumWriteLength: maximumWriteLength)
        logLine("[ble] ready subscribed=\(characteristic.uuid.uuidString) maximumWriteLength=\(maximumWriteLength) "
            + "(ATT MTU≈\(maximumWriteLength + 3))")
        ctx.completion(.success(profile))
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didWriteValueFor characteristic: CBCharacteristic,
                           error: Error?) {
        guard peripheral === self.peripheral, characteristic === writeCharacteristic else { return }

        if let ctx = writeContext {
            writeContext = nil
            if let error = error {
                logLine("[ble] write failed: \(error.localizedDescription)")
                ctx.completion(.failure(.writeFailed(error.localizedDescription)))
            } else {
                ctx.completion(.success(Void()))
            }
            return
        }

        if let req = pendingRequest, let error = error {
            pendingRequest = nil
            logLine("[ble] write failed: \(error.localizedDescription)")
            req.completion(.failure(.writeFailed(error.localizedDescription)))
        }
        // 写成功：request 还要继续等通知（didUpdateValueFor）。
    }

    public func peripheral(_ peripheral: CBPeripheral,
                           didUpdateValueFor characteristic: CBCharacteristic,
                           error: Error?) {
        guard peripheral === self.peripheral else { return }
        if let error = error {
            logLine("[ble] notify error: \(error.localizedDescription)")
            return
        }
        guard characteristic === indicateCharacteristic else { return }
        guard let value = characteristic.value else { return }

        let frames = streamDecoder.append(value)
        if frames.isEmpty {
            if streamDecoder.bufferedByteCount > 0 {
                logLine("[ble] rx chunk \(value.count)B (buffered \(streamDecoder.bufferedByteCount)B)")
            }
            return
        }

        for frame in frames {
            let response = DigitalKeyResponse(frame: frame)
            logLine("[ble] ← \(frame.rawHex)")
            lastResponse = response

            if let req = pendingRequest {
                if let skip = req.options.skipCommand, frame.command == skip {
                    logLine("[ble]   跳过重复应答 0x\(String(skip, radix: 16))")
                    continue
                }
                if let expect = req.options.expectCommand, frame.command != expect { continue }
                if req.options.wantSuccess, !frame.endsWithSuccess {
                    logLine("[ble]   非 9000 应答，继续等")
                    continue
                }
                pendingRequest = nil
                req.completion(.success(response))
            } else {
                onUnsolicitedFrame?(response)
            }
        }
    }
}
