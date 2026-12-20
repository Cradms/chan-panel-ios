import Foundation
import SwiftUI
import CoreBluetooth
import UIKit

/// 长安车控 4.7.3 BtBindActivity + BtMonitorService 的 iOS 复刻。
///
/// 绑定一个 BLE 设备（iOS 没有 MAC，用 CBPeripheral.identifier + 名称），
/// 每轮扫描 6 秒、间隔 3 秒；RSSI >= 阈值视为本轮“看到”。
/// 连续 2 轮看到 → 判定靠近 → 云端 UnLockDoor；连续 3 轮看不到 → 判定离开 → 云端 LockDoor。
/// 指令后用 fetchStatus 最多 6 次确认真实车锁状态；只在状态跃迁时触发。
///
/// iOS 限制：后台没有 Android 那种常驻前台服务；无 Service UUID 的全量扫描退到后台后
/// 会被系统暂停。因此监听在 App 活跃期间可靠，在后台能否持续取决于系统调度。
@MainActor
final class BleAutoUnlockController: NSObject, ObservableObject, CBCentralManagerDelegate {
    static let shared = BleAutoUnlockController()

    private enum K {
        static let enabled = "ble_auto_unlock_enabled"
        static let identifier = "ble_auto_bound_identifier"
        static let name = "ble_auto_bound_name"
        static let rssi = "ble_auto_rssi_threshold"
    }

    private let d = UserDefaults.standard

    @Published private(set) var enabled: Bool
    @Published private(set) var boundIdentifier: String
    @Published private(set) var boundName: String
    @Published private(set) var rssiThreshold: Int
    @Published private(set) var discovered: [DigitalKeyDiscoveredDevice] = []
    @Published private(set) var scanning = false
    @Published private(set) var scannedOnce = false
    @Published private(set) var scanStatus = ""
    @Published private(set) var stateText = "自动解锁监听未开启"
    @Published private(set) var roundInfo = ""
    @Published private(set) var logs: [String] = []
    @Published private(set) var commandBusy = false
    @Published private(set) var near = false
    @Published private(set) var bleState: DigitalKeyBLEState = .unknown

    /// 自动解锁/关锁成功后把最新车况回传给主界面。
    var onVehicleStatus: ((VehicleStatus) -> Void)?

    private var central: CBCentralManager!
    private var bindingScanning = false
    private var cycleScanning = false
    private var pendingBindScan = false
    private var cycleWork: DispatchWorkItem?
    private var finishWork: DispatchWorkItem?

    private var bleSeenThisRound = false
    private var bleSeenRounds = 0
    private var bleMissedRounds = 0

    private override init() {
        enabled = d.bool(forKey: K.enabled)
        boundIdentifier = d.string(forKey: K.identifier) ?? ""
        boundName = d.string(forKey: K.name) ?? ""
        if let saved = d.object(forKey: K.rssi) as? Int {
            rssiThreshold = max(-100, min(0, saved))
        } else {
            rssiThreshold = -80
        }
        super.init()
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: false])
        if !boundIdentifier.isEmpty && enabled {
            stateText = "等待蓝牙就绪…"
        }
    }

    var isBound: Bool { !boundIdentifier.isEmpty }
    var isPoweredOn: Bool { bleState == .poweredOn }

    // MARK: Bind scan (15s)

    func scanForBinding() {
        guard !bindingScanning else { return }
        let s = central.state
        if s == .unknown || s == .resetting {
            pendingBindScan = true
            scanStatus = "等待蓝牙状态就绪…"
            stateText = "等待蓝牙就绪…"
            return
        }
        guard s == .poweredOn else {
            scanStatus = adapterMessage(s)
            stateText = adapterMessage(s)
            return
        }
        startBindingScanNow()
    }

    private func startBindingScanNow() {
        stopAllScan()
        bindingScanning = true
        scanning = true
        scannedOnce = false
        discovered = []
        scanStatus = "正在扫描 15 秒…（不过滤 UUID）"
        stateText = "正在扫描附近蓝牙…"
        Log("开始 15 秒 BLE 扫描（无过滤）")
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        let work = DispatchWorkItem { [weak self] in self?.finishBindingScan() }
        finishWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: work)
    }

    private func finishBindingScan() {
        guard bindingScanning else { return }
        bindingScanning = false
        scanning = false
        scannedOnce = true
        finishWork?.cancel()
        finishWork = nil
        central.stopScan()
        if discovered.isEmpty {
            scanStatus = "扫描结束：0 个设备"
            stateText = isBound ? "监听待恢复" : "未绑定设备，监听未启动"
        } else {
            let vinHits = discovered.filter { $0.hasVIN }.count
            scanStatus = "扫描结束：\(discovered.count) 个设备，\(vinHits) 个命中本车 VIN"
            stateText = isBound ? "监听待恢复" : "点设备即可绑定并开始监听"
        }
        Log(scanStatus)
        if enabled && !boundIdentifier.isEmpty {
            scheduleMonitorCycle(after: 0.4)
        }
    }

    // MARK: Bind / unbind / total switch

    func bind(_ device: DigitalKeyDiscoveredDevice) {
        if bindingScanning { finishBindingScan() }
        boundIdentifier = device.identifier.uuidString
        boundName = device.name
        d.set(boundIdentifier, forKey: K.identifier)
        d.set(boundName, forKey: K.name)
        enabled = true
        d.set(true, forKey: K.enabled)
        resetRoundState()
        near = false
        roundInfo = "已绑定，等待第一轮 RSSI"
        stateText = "已绑定 \(device.name.isEmpty ? "未知设备" : device.name)，监听开启"
        Log("绑定设备 \(boundName.isEmpty ? "未知设备" : boundName) · \(boundIdentifier.prefix(8))… · 阈值 \(rssiThreshold)dBm")
        if central.state == .poweredOn {
            scheduleMonitorCycle(after: 0.3)
        } else {
            stateText = adapterMessage(central.state)
        }
    }

    func unbind() {
        enabled = false
        d.set(false, forKey: K.enabled)
        boundIdentifier = ""
        boundName = ""
        d.removeObject(forKey: K.identifier)
        d.removeObject(forKey: K.name)
        stopAllScan()
        resetRoundState()
        near = false
        roundInfo = ""
        stateText = "已解绑，监听停止"
        Log("解绑设备，停止 RSSI 监听")
    }

    func setEnabled(_ on: Bool) {
        guard on else {
            enabled = false
            d.set(false, forKey: K.enabled)
            stopAllScan()
            resetRoundState()
            near = false
            stateText = "自动解锁监听已关闭"
            roundInfo = "监听关闭"
            Log("关闭自动解锁监听")
            return
        }
        guard !boundIdentifier.isEmpty else {
            stateText = "请先扫描并绑定一个蓝牙设备"
            return
        }
        enabled = true
        d.set(true, forKey: K.enabled)
        resetRoundState()
        near = false
        stateText = "监听开启，等待蓝牙就绪…"
        Log("开启自动解锁监听")
        if central.state == .poweredOn {
            scheduleMonitorCycle(after: 0.2)
        } else {
            stateText = adapterMessage(central.state)
        }
    }

    func adjustRSSI(_ delta: Int) {
        let v = max(-100, min(0, rssiThreshold + delta))
        rssiThreshold = v
        d.set(v, forKey: K.rssi)
        Log("RSSI 阈值 = \(v) dBm")
    }

    // MARK: Monitor cycle: 6s scan + 3s gap

    private func scheduleMonitorCycle(after delay: TimeInterval) {
        cycleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.startMonitorCycle() }
        cycleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, delay), execute: work)
    }

    private func startMonitorCycle() {
        guard enabled, !boundIdentifier.isEmpty, central.state == .poweredOn, !bindingScanning else { return }
        stopCycleScanOnly()
        bleSeenThisRound = false
        cycleScanning = true
        stateText = near ? "监听中 · 已靠近" : "监听中 · 等待靠近"
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        let work = DispatchWorkItem { [weak self] in self?.finishMonitorCycle() }
        finishWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    private func finishMonitorCycle() {
        guard enabled, !boundIdentifier.isEmpty else { return }
        if cycleScanning {
            central.stopScan()
            cycleScanning = false
        }
        finishWork?.cancel()
        finishWork = nil
        evaluateRound()
        guard enabled, central.state == .poweredOn, !bindingScanning else { return }
        scheduleMonitorCycle(after: 3)
    }

    private func stopCycleScanOnly() {
        if cycleScanning {
            central.stopScan()
            cycleScanning = false
        }
    }

    private func stopAllScan() {
        cycleWork?.cancel()
        cycleWork = nil
        finishWork?.cancel()
        finishWork = nil
        central.stopScan()
        cycleScanning = false
        bindingScanning = false
        scanning = false
        pendingBindScan = false
    }

    private func resetRoundState() {
        bleSeenThisRound = false
        bleSeenRounds = 0
        bleMissedRounds = 0
    }

    // MARK: Central state / discovery

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let mapped = mapState(central.state)
        bleState = mapped
        switch mapped {
        case .poweredOn:
            Log("蓝牙就绪")
            if pendingBindScan {
                pendingBindScan = false
                startBindingScanNow()
            } else if enabled && !boundIdentifier.isEmpty && !bindingScanning {
                scheduleMonitorCycle(after: 0.2)
            }
        case .poweredOff:
            stopAllScan()
            stateText = "蓝牙已关闭，监听暂停"
        case .unauthorized:
            stopAllScan()
            stateText = "蓝牙权限未授权，请到系统设置开启"
        case .unsupported:
            stopAllScan()
            stateText = "本机不支持 BLE"
        case .resetting:
            stopAllScan()
            stateText = "蓝牙重置中…"
        default:
            stateText = "等待蓝牙就绪…"
        }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        let rssi = RSSI.intValue
        if rssi == 127 { return }

        let advName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let devName = peripheral.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = !advName.isEmpty ? advName : (!devName.isEmpty ? devName : "未知设备")

        if bindingScanning {
            let connectable = (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue ?? false
            let vin = SessionStore.vin.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            var payloads: [Data] = []
            if let m = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data { payloads.append(m) }
            if let sd = advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data] {
                payloads.append(contentsOf: sd.values)
            }
            var hasVIN = false
            if !vin.isEmpty {
                hasVIN = payloads.contains { DigitalKeyVINMatcher.matches(advertisement: $0, vin: vin) }
                    || DigitalKeyVINMatcher.matches(advertisement: Data(name.utf8), vin: vin)
            }
            let device = DigitalKeyDiscoveredDevice(identifier: peripheral.identifier, name: name,
                                                    rssi: rssi, isConnectable: connectable, hasVIN: hasVIN)
            if let index = discovered.firstIndex(where: { $0.identifier == peripheral.identifier }) {
                discovered[index] = device
            } else {
                discovered.append(device)
            }
            return
        }

        guard cycleScanning, enabled, !boundIdentifier.isEmpty else { return }
        let idMatch = peripheral.identifier.uuidString == boundIdentifier
        var nameMatch = false
        if !idMatch, !boundName.isEmpty, boundName != "未知设备" {
            nameMatch = advName == boundName || devName == boundName
                || (!advName.isEmpty && advName.contains(boundName))
                || (!devName.isEmpty && devName.contains(boundName))
        }
        guard idMatch || nameMatch else { return }
        guard rssi >= rssiThreshold else { return }
        bleSeenThisRound = true
    }

    private func mapState(_ s: CBManagerState) -> DigitalKeyBLEState {
        switch s {
        case .poweredOn: return .poweredOn
        case .poweredOff: return .poweredOff
        case .unauthorized: return .unauthorized
        case .unsupported: return .unsupported
        case .resetting: return .resetting
        default: return .unknown
        }
    }

    private func adapterMessage(_ s: CBManagerState) -> String {
        switch s {
        case .poweredOn: return ""
        case .poweredOff: return "请先打开手机蓝牙"
        case .unauthorized: return "蓝牙权限未授权，请到系统设置开启"
        case .unsupported: return "本机不支持 BLE"
        case .resetting: return "蓝牙重置中，请稍后"
        default: return "等待蓝牙状态就绪…"
        }
    }

    // MARK: RSSI round state machine

    private func evaluateRound() {
        guard enabled, !boundIdentifier.isEmpty else { return }
        if bleSeenThisRound {
            bleMissedRounds = 0
            bleSeenRounds += 1
            roundInfo = "本轮看到绑定设备（连续 \(bleSeenRounds) 轮）"
            if !near && bleSeenRounds >= 2 {
                near = true
                bleSeenRounds = 0
                roundInfo = "连续 2 轮靠近 → 自动解锁"
                trigger(near: true)
            }
        } else {
            bleSeenRounds = 0
            if near {
                bleMissedRounds += 1
                roundInfo = "本轮未看到（连续 \(bleMissedRounds) 轮）"
                if bleMissedRounds >= 3 {
                    near = false
                    bleMissedRounds = 0
                    roundInfo = "连续 3 轮离开 → 自动关锁"
                    trigger(near: false)
                }
            } else {
                roundInfo = "本轮未看到绑定设备"
            }
        }
    }

    private func trigger(near: Bool) {
        if commandBusy {
            Log("跳过\(near ? "解锁" : "关锁")：上一条自动指令仍执行中")
            return
        }
        commandBusy = true
        let action: ControlAction = near ? .unlock : .lock
        stateText = near ? "已靠近，正在自动解锁…" : "已离开，正在自动关锁…"
        Log("\(near ? "靠近" : "离开")触发 → \(action.label)")
        Task { [weak self] in
            await self?.executeAutomatic(action, near: near)
        }
    }

    private func executeAutomatic(_ action: ControlAction, near: Bool) async {
        let api = ChanAPI.shared
        let outcome = await api.sendControl(action)
        if !outcome.ok {
            Log("自动\(near ? "解锁" : "关锁")失败：\(outcome.message)")
            stateText = "自动\(near ? "解锁" : "关锁")失败：\(outcome.message)"
            commandBusy = false
            return
        }
        let expectLocked = !near
        var gotStatus = false
        var confirmed = false
        for i in 0..<6 {
            if let st = await api.fetchStatus() {
                gotStatus = true
                SessionStore.statusCache = st.jsonString
                SessionStore.statusCacheAt = Date().timeIntervalSince1970
                onVehicleStatus?(st)
                if st.locked == expectLocked {
                    confirmed = true
                    break
                }
            }
            if i < 5 { try? await Task.sleep(nanoseconds: 1_000_000_000) }
        }
        let result: String
        if confirmed {
            result = "成功"
        } else if gotStatus {
            result = "失败（车况未确认）"
        } else {
            result = "已执行（未获取车况）"
        }
        roundInfo = "自动\(near ? "解锁" : "关锁")：\(result)"
        stateText = "监听中 · \(near ? "已靠近" : "已离开")"
        Log("自动\(near ? "解锁" : "关锁")结果：\(result)")
        commandBusy = false
    }

    // MARK: Logs

    private func Log(_ text: String) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        logs.insert("[\(f.string(from: Date()))] \(text)", at: 0)
        if logs.count > 80 { logs.removeLast(logs.count - 80) }
    }
}
