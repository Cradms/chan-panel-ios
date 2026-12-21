import SwiftUI
import UIKit

enum DigitalKeyUI {
    static let store = DigitalKeyMaterialStore()

    static var isConfigured: Bool {
        guard let m = try? store.load() else { return false }
        return m.isValid
    }
}

struct DigitalKeyView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var material: DigitalKeyMaterial?
    @State private var importText = ""
    @State private var status = ""
    @State private var logLines: [String] = []
    @State private var devices: [DigitalKeyDiscoveredDevice] = []
    @State private var session: DigitalKeySession?
    @State private var busy = false
    @State private var lastProbe: DigitalKeyProbeResult?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let m = material { materialCard(m) } else { importCard }
                if material != nil { bleCard }
                if !status.isEmpty {
                    Text(status).font(.system(size: 12.5)).foregroundColor(Brand.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10).background(Brand.idleBg).clipShape(RoundedRectangle(cornerRadius: 10))
                }
                if !logLines.isEmpty { logCard }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 24)
        }
        .background(AppBackground())
        .navigationTitle("蓝牙数字钥匙")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        .onAppear { material = try? DigitalKeyUI.store.load() }
    }

    private var importCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("导入蓝牙数字钥匙").font(.system(size: 16, weight: .semibold)).foregroundColor(Brand.text)
            Text("粘贴 CHANVK1:…、JSON，或 local.properties 里的 vkey.* 多行。兼容 Android 1.1.5 的 10 段 CHANVK1（含 shared）及旧 8/9 段格式；钥匙只保存在本机 Keychain。")
                .font(.system(size: 12.5)).foregroundColor(Brand.secondary)
            TextEditor(text: $importText)
                .font(.system(size: 12, design: .monospaced))
                .frame(minHeight: 130)
                .padding(6)
                .background(Brand.bg)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Brand.stroke))
            HStack(spacing: 10) {
                Button("粘贴") { importText = UIPasteboard.general.string ?? "" }
                    .buttonStyle(BrandButtonStyle(filled: false))
                Button("导入钥匙") { importMaterial() }
                    .buttonStyle(BrandButtonStyle())
                    .disabled(busy)
            }
            Text("钥匙跟账号绑定，由云端下发。没有钥匙时可先在 Android 端导入或导出。")
                .font(.system(size: 11.5)).foregroundColor(Brand.tertiary)
        }
        .card(radius: 16, padding: 14)
    }

    private func materialCard(_ m: DigitalKeyMaterial) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("蓝牙数字钥匙").font(.system(size: 16, weight: .semibold)).foregroundColor(Brand.text)
                Spacer()
                Text("已导入").font(.system(size: 11, weight: .semibold)).foregroundColor(Brand.green)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(Brand.okBg).clipShape(Capsule())
            }
            keyRow("SN", m.sn)
            keyRow("krIndex", "\(m.krindex)")
            keyRow("cywallId", m.cywallid)
            keyRow("共享钥匙", m.shared ? "是（无本地 wrapkey）" : "否")
            if !m.wrapkey.isEmpty {
                keyRow("wrapkey", String(m.wrapkey.prefix(16)) + "…")
            }
            HStack(spacing: 10) {
                Button("导出钥匙") {
                    UIPasteboard.general.string = m.exportCHANVK1()
                    status = "蓝牙数字钥匙已复制到剪贴板"
                }.buttonStyle(BrandButtonStyle(filled: false))
                Button("清除钥匙") {
                    try? DigitalKeyUI.store.delete()
                    material = nil
                    status = "蓝牙数字钥匙已清除"
                }.buttonStyle(BrandButtonStyle(filled: false))
            }
            Text("只清除本 App 保存的蓝牙数字钥匙材料，不影响登录、车辆和设置。清除后需重新获取或导入才能连车。")
                .font(.system(size: 11.5)).foregroundColor(Brand.tertiary)
        }
        .card(radius: 16, padding: 14)
    }

    private func keyRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label).font(.system(size: 12)).foregroundColor(Brand.tertiary).frame(width: 72, alignment: .leading)
            Text(value).font(.system(size: 12, design: .monospaced)).foregroundColor(Brand.text).lineLimit(2)
            Spacer(minLength: 0)
        }
    }

    private var bleCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("近场控车").font(.system(size: 16, weight: .semibold)).foregroundColor(Brand.text)
            Text("扫描并连接车端 BLE 数字钥匙服务。iOS 版已实现钥匙导入/导出、BLE 扫描/连接/服务发现、SELECT AID 与 STORE DATA 预认证；0082 握手与 8070 控车帧的加密依赖官方 Android ARM64 白盒库（libcywall_wrapper.so）中的 KDF，本工程未移植该库，因此完整握手会在预认证后返回明确的 cryptoUnavailable。")
                .font(.system(size: 12)).foregroundColor(Brand.secondary)
            HStack(spacing: 10) {
                Button {
                    Task { await doScan() }
                } label: { Text("扫描附近车端") }
                    .buttonStyle(BrandButtonStyle(filled: false))
                    .disabled(busy)
                Button {
                    Task { await doProbe() }
                } label: { Text("探测并预认证") }
                    .buttonStyle(BrandButtonStyle())
                    .disabled(busy)
            }
            if busy { ProgressView().frame(maxWidth: .infinity) }

            if !devices.isEmpty {
                Text("扫描结果").font(.system(size: 13, weight: .semibold)).foregroundColor(Brand.text)
                ForEach(devices, id: \.identifier) { d in
                    Button { Task { await doProbe(target: d.identifier) } } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(d.name.isEmpty ? d.identifier.uuidString.prefix(8).description : d.name)
                                    .font(.system(size: 13.5, weight: .medium)).foregroundColor(Brand.text)
                                Text("RSSI \(d.rssi) · \(d.isConnectable ? "可连接" : "不可连接")\(d.hasVIN ? " · VIN 命中" : "")")
                                    .font(.system(size: 11)).foregroundColor(Brand.tertiary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundColor(Brand.tertiary)
                        }
                        .padding(10).background(Brand.bg).clipShape(RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain)
                }
            }

            if let p = lastProbe {
                VStack(alignment: .leading, spacing: 5) {
                    Text("预认证结果").font(.system(size: 13, weight: .semibold)).foregroundColor(Brand.text)
                    Text("设备：\(p.deviceName.isEmpty ? p.deviceIdentifier.uuidString : p.deviceName)").font(.system(size: 12)).foregroundColor(Brand.secondary)
                    Text("rcSga：\(p.rcSga.digitalKeyHexString)").font(.system(size: 12, design: .monospaced)).foregroundColor(Brand.text)
                    Text("STORE DATA：\(p.storeDataOK ? "成功" : "失败")").font(.system(size: 12)).foregroundColor(p.storeDataOK ? Brand.green : Brand.orange)
                    Text("密码学：\(p.cryptoAvailable ? "可用" : "未移植")").font(.system(size: 12)).foregroundColor(p.cryptoAvailable ? Brand.green : Brand.orange)
                    Text(p.note).font(.system(size: 11.5)).foregroundColor(Brand.tertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(10).background(Brand.bg).clipShape(RoundedRectangle(cornerRadius: 10))
            }

            Button {
                Task { await doHandshake() }
            } label: { Text("完整握手 / 控车") }
                .buttonStyle(BrandButtonStyle(filled: false))
                .disabled(busy)
        }
        .card(radius: 16, padding: 14)
    }

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("诊断日志").font(.system(size: 14, weight: .semibold)).foregroundColor(Brand.text)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(logLines.suffix(80).enumerated()), id: \.offset) { _, line in
                        Text(line).font(.system(size: 10.5, design: .monospaced)).foregroundColor(Brand.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxHeight: 220)
        }
        .card(radius: 14, padding: 12)
    }

    private func importMaterial() {
        do {
            let m = try DigitalKeyMaterialParser.parse(importText)
            try DigitalKeyUI.store.save(m)
            material = m
            importText = ""
            status = "蓝牙数字钥匙已导入"
        } catch {
            status = "导入失败：\(error.localizedDescription)"
        }
    }

    private func makeSession() -> DigitalKeySession? {
        guard let m = material else { status = "未配置数字钥匙材料"; return nil }
        if let s = session { return s }
        let s = DigitalKeySession(material: m, log: { line in
            DispatchQueue.main.async { logLines.append(line) }
        })
        session = s
        return s
    }

    private func doScan() async {
        guard let s = makeSession() else { return }
        busy = true
        do {
            let list = try await s.scan(vin: SessionStore.vin, duration: 8)
            devices = list
            status = list.isEmpty ? "未发现车端广播：请靠近车辆、确认车已唤醒（解锁/开门）后重试" : "扫描到 \(list.count) 台设备"
        } catch {
            status = "扫描失败：\(error.localizedDescription)"
        }
        busy = false
    }

    private func doProbe(target: UUID? = nil) async {
        guard let s = makeSession() else { return }
        busy = true
        do {
            let p = try await s.probe(vin: SessionStore.vin, targetIdentifier: target)
            lastProbe = p
            status = p.storeDataOK ? "预认证完成（SELECT AID + STORE DATA）" : "预认证未完成"
        } catch {
            status = "探测失败：\(error.localizedDescription)"
        }
        busy = false
    }

    private func doHandshake() async {
        guard let s = makeSession() else { return }
        busy = true
        do {
            _ = try await s.handshake(vin: SessionStore.vin)
            status = "握手成功"
        } catch {
            status = "握手失败：\(error.localizedDescription)"
        }
        busy = false
    }
}


/// 控车页「蓝牙控车」内嵌面板：材料状态、扫描预认证、握手与 8070 控车指令入口。
struct DigitalKeyPanel: View {
    @EnvironmentObject var session: AppSession

    @State private var material: DigitalKeyMaterial?
    @State private var dkSession: DigitalKeySession?
    @State private var busy = false
    @State private var status = ""
    @State private var probe: DigitalKeyProbeResult?
    @State private var showManager = false
    @State private var bleClient: DigitalKeyBLEClient?
    @State private var discovered: [DigitalKeyDiscoveredDevice] = []
    @State private var scanning = false
    @State private var scannedOnce = false
    @State private var connectingID: UUID?
    @State private var connectedID: UUID?
    @State private var toolTab = 0

    private let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("蓝牙控车").font(.system(size: 15, weight: .semibold)).foregroundColor(Brand.text)
                Circle().fill(toolTab == 0 ? Brand.blue : dotColor).frame(width: 8, height: 8)
                Text(toolTab == 0 ? "RSSI 自动解锁" : stateLabel)
                    .font(.system(size: 11.5)).foregroundColor(Brand.tertiary)
                Spacer()
                if toolTab == 1 {
                    Button("管理钥匙") { showManager = true }
                        .font(.system(size: 12.5, weight: .medium)).foregroundColor(Brand.red)
                }
            }

            Picker("", selection: $toolTab) {
                Text("蓝牙自动解锁").tag(0)
                Text("官方钥匙诊断").tag(1)
            }
            .pickerStyle(.segmented)

            if toolTab == 0 {
                BleAutoUnlockView()
            } else {
                diagnosticContent
            }
        }
        .card(radius: 16, padding: 14)
        .onAppear { material = try? DigitalKeyUI.store.load() }
        .sheet(isPresented: $showManager, onDismiss: {
            material = try? DigitalKeyUI.store.load()
            dkSession = nil
        }) {
            NavigationView { DigitalKeyView() }
        }
    }

    /// 4.7.3 `BleKeyActivity + BleKeyClient` 的诊断路径：15 秒扫描 → 点设备 GATT 连接 → 服务/特征/通知诊断。
    private var diagnosticContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            scanSection

            if material == nil {
                Text("未配置数字钥匙材料。可从 Android 端导出 CHANVK1 后粘贴导入；钥匙只保存在本机 Keychain。")
                    .font(.system(size: 12.5)).foregroundColor(Brand.secondary)
                Button {
                    showManager = true
                } label: {
                    Label("导入蓝牙数字钥匙", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(BrandButtonStyle())
            } else {
                Text("SN \(material?.sn.prefix(12) ?? "")… · krIndex \(material?.krindex ?? 0)")
                    .font(.system(size: 11.5, design: .monospaced)).foregroundColor(Brand.tertiary)

                HStack(spacing: 10) {
                    Button {
                        Task { await runProbe() }
                    } label: {
                        Text("扫描并预认证")
                    }
                    .buttonStyle(BrandButtonStyle(filled: false))
                    .disabled(busy)

                    Button {
                        Task { await runHandshake() }
                    } label: {
                        Text("完整握手")
                    }
                    .buttonStyle(BrandButtonStyle())
                    .disabled(busy)
                }

                LazyVGrid(columns: cols, spacing: 8) {
                    ForEach(DigitalKeyCommand.allCases, id: \.self) { cmd in
                        Button {
                            Task { await runCommand(cmd) }
                        } label: {
                            Text(cmd.title)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(Brand.text)
                                .frame(maxWidth: .infinity).frame(height: 38)
                                .background(Brand.bg)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Brand.stroke))
                        }
                        .buttonStyle(.plain)
                        .disabled(busy)
                    }
                }
                .opacity(busy ? 0.55 : 1)

                if busy { ProgressView().frame(maxWidth: .infinity) }
                if let p = probe {
                    Text("预认证：\(p.storeDataOK ? "SELECT AID + STORE DATA 已通过" : "STORE DATA 未通过") · 密码学：\(p.cryptoAvailable ? "可用" : "未移植")")
                        .font(.system(size: 11.5)).foregroundColor(Brand.tertiary)
                }
            }

            if !status.isEmpty {
                Text(status).font(.system(size: 11.5)).foregroundColor(Brand.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(9).background(Brand.bg).clipShape(RoundedRectangle(cornerRadius: 9))
            }
            Text("诊断模式：15 秒无过滤扫描 → 点设备直连 GATT → 发现服务/特征并订阅通知。优先引力域 160edd70…；没有已知服务时遍历全部服务取第一个可写/可通知特征（对应 4.7.3 BleKeyClient 兜底）。4.7.3 源码的 FFF0/FFF1/FFF2 是无加密诊断占位，不是已证实官方钥匙 UUID；真实 0082 握手仍待移植，未注入 provider 时会返回 cryptoUnavailable。")
                .font(.system(size: 11)).foregroundColor(Brand.tertiary)
        }
    }

    /// 4.7.3 BleKeyActivity 诊断路径：15 秒原生 CoreBluetooth 无过滤扫描，点设备连接并发现 GATT 服务/特征。
    private var scanSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 13, weight: .semibold)).foregroundColor(Brand.blue)
                Text("附近蓝牙扫描").font(.system(size: 13.5, weight: .semibold)).foregroundColor(Brand.text)
                Spacer()
                Button {
                    runBleScan()
                } label: {
                    HStack(spacing: 5) {
                        if scanning { ProgressView().scaleEffect(0.72) }
                        Text(scanning ? "扫描中…" : "扫描附近")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 12).frame(minHeight: 34)
                    .background(Brand.blue.opacity(scanning ? 0.10 : 0.14))
                    .foregroundColor(Brand.blue)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(scanning)
            }
            Text("4.7.3 诊断模式：15 秒无过滤扫描、LOW_LATENCY 等价配置；优先显示含本车 VIN 的广播。点设备后直连 GATT，优先引力域 160edd70…，否则遍历全部服务找第一个可写/可通知特征。")
                .font(.system(size: 11)).foregroundColor(Brand.tertiary)

            if scanning {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.8)
                    Text("正在搜索附近车端蓝牙与数字钥匙广播…").font(.system(size: 11.5)).foregroundColor(Brand.secondary)
                }
                .padding(.vertical, 2)
            } else if !discovered.isEmpty {
                VStack(spacing: 6) {
                    ForEach(discovered, id: \.identifier) { d in
                        Button {
                            connectDiscovered(d)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: d.hasVIN ? "car.side.fill" : "wave.3.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(d.hasVIN ? Brand.green : Brand.secondary)
                                    .frame(width: 24, height: 24)
                                    .background((d.hasVIN ? Brand.green : Brand.secondary).opacity(0.10))
                                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(d.name.isEmpty ? "未命名蓝牙设备" : d.name)
                                        .font(.system(size: 12, weight: .semibold)).foregroundColor(Brand.text).lineLimit(1)
                                    Text("\(d.identifier.uuidString.prefix(8))… \(d.isConnectable ? "可连接" : "不可连接")")
                                        .font(.system(size: 10, design: .monospaced)).foregroundColor(Brand.tertiary)
                                }
                                Spacer(minLength: 4)
                                if d.hasVIN {
                                    Text("VIN 命中").font(.system(size: 9.5, weight: .bold)).foregroundColor(Brand.green)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Brand.green.opacity(0.12)).clipShape(Capsule())
                                }
                                Text("\(d.rssi) dBm").font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundColor(Brand.secondary)
                                if connectingID == d.identifier {
                                    ProgressView().scaleEffect(0.7)
                                } else if connectedID == d.identifier {
                                    Image(systemName: "checkmark.circle.fill").foregroundColor(Brand.green).font(.system(size: 13))
                                } else {
                                    Image(systemName: "chevron.right").foregroundColor(Brand.tertiary).font(.system(size: 10, weight: .semibold))
                                }
                            }
                            .padding(.horizontal, 8).padding(.vertical, 6)
                            .background(connectedID == d.identifier ? Brand.green.opacity(0.10) : Brand.bg)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(connectingID != nil || !d.isConnectable || !scanStatus.isEmpty && scanStatus.hasPrefix("正在连接"))
                    }
                    Text("点设备 → 连接 → 发现 GATT 服务。找到 FFF0/引力域服务只证明通道可用；完整车控仍需导入钥匙材料与 0082 密码实现。")
                        .font(.system(size: 10.5)).foregroundColor(Brand.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if scannedOnce {
                Text("未发现 BLE 广播。确认蓝牙与定位权限已开启，靠近车端后再扫描。")
                    .font(.system(size: 11.5)).foregroundColor(Brand.orange)
            }
            if !scanStatus.isEmpty {
                Text(scanStatus).font(.system(size: 11)).foregroundColor(Brand.tertiary)
            }
        }
        .padding(10)
        .background(Brand.surface2)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
    }

    @State private var scanStatus = ""

    /// 扫描结果点按后真实连接并发现服务：FFF0/FFF1/FFF2 或引力域 160edd70… 会显示在 scanStatus。
    private func connectDiscovered(_ d: DigitalKeyDiscoveredDevice) {
        guard let client = bleClient, connectingID == nil, d.isConnectable else { return }
        connectingID = d.identifier
        connectedID = nil
        scanStatus = "正在连接 \(d.name.isEmpty ? "未命名设备" : d.name)…"
        client.connect(identifier: d.identifier, timeout: 15) { result in
            DispatchQueue.main.async {
                switch result {
                case .failure(let error):
                    connectingID = nil
                    scanStatus = "连接失败：\(error.localizedDescription)"
                case .success:
                    scanStatus = "已连接，正在发现 GATT 服务…"
                    client.prepareDigitalKeyService(timeout: 15) { gatt in
                        DispatchQueue.main.async {
                            connectingID = nil
                            switch gatt {
                            case .success(let profile):
                                connectedID = d.identifier
                                scanStatus = "GATT 就绪：服务 \(profile.serviceUUID.prefix(8))… · 写 \(profile.writeCharacteristicUUID.prefix(8))… · 通知 \(profile.indicateCharacteristicUUID.prefix(8))… · 单次写 \(profile.maximumWriteLength)B"
                            case .failure(let error):
                                scanStatus = "已连接，但 GATT 发现失败：\(error.localizedDescription)"
                            }
                        }
                    }
                }
            }
        }
    }

    private func runBleScan() {
        guard !scanning else { return }
        scanning = true
        scannedOnce = false
        discovered = []
        connectingID = nil
        connectedID = nil
        scanStatus = "正在扫描 15 秒…"
        let client = DigitalKeyBLEClient()
        bleClient = client
        client.startScan(vin: SessionStore.vin.isEmpty ? nil : SessionStore.vin, duration: 15, stopOnVINMatch: false) { result in
            DispatchQueue.main.async {
                scanning = false
                scannedOnce = true
                switch result {
                case .success(let list):
                    discovered = list
                    let matched = list.filter { $0.hasVIN }.count
                    scanStatus = list.isEmpty ? "扫描完成：0 个设备" : "扫描完成：\(list.count) 个设备，其中 \(matched) 个命中本车 VIN"
                case .failure(let error):
                    scanStatus = "扫描失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private var dotColor: Color {
        if material == nil { return Brand.tertiary }
        if probe?.storeDataOK == true { return Brand.green }
        return Brand.orange
    }

    private var stateLabel: String {
        if material == nil { return "未配置" }
        if probe?.storeDataOK == true { return "已预认证 · 等待完整握手" }
        return "材料已就绪"
    }

    private func ensureSession() -> DigitalKeySession? {
        if let s = dkSession { return s }
        guard let m = material else { status = "未配置数字钥匙材料"; return nil }
        let s = DigitalKeySession(material: m)
        dkSession = s
        return s
    }

    private func runProbe() async {
        guard let s = ensureSession() else { return }
        busy = true; status = "正在扫描并预认证…"
        do {
            let p = try await s.probe(vin: SessionStore.vin, scanDuration: 8)
            probe = p
            status = p.storeDataOK ? "预认证完成（SELECT AID + STORE DATA）" : "预认证未完成"
        } catch {
            status = "预认证失败：\(error.localizedDescription)"
        }
        busy = false
    }

    private func runHandshake() async {
        guard let s = ensureSession() else { return }
        busy = true; status = "正在完整握手…"
        do {
            _ = try await s.handshake(vin: SessionStore.vin, scanDuration: 8)
            status = "握手成功"
        } catch {
            status = "握手失败：\(error.localizedDescription)"
        }
        busy = false
    }

    private func runCommand(_ cmd: DigitalKeyCommand) async {
        guard let s = ensureSession() else { return }
        busy = true; status = "正在近场控车「\(cmd.title)」…"
        do {
            let hs = try await s.handshake(vin: SessionStore.vin, scanDuration: 8)
            var auth = hs.session
            let r = try await s.operate(session: &auth, command: cmd, usedCounts: 0)
            status = r.success ? "「\(cmd.title)」执行成功" : "「\(cmd.title)」未通过（状态 \(r.statusWord.map { String(format: "%04X", $0) } ?? "--")）"
        } catch {
            status = "「\(cmd.title)」未执行：\(error.localizedDescription)"
        }
        busy = false
    }
}
