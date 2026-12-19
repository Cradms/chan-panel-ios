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
        .background(Brand.bg.ignoresSafeArea())
        .navigationTitle("蓝牙数字钥匙")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        .onAppear { material = try? DigitalKeyUI.store.load() }
    }

    private var importCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("导入蓝牙数字钥匙").font(.system(size: 16, weight: .semibold)).foregroundColor(Brand.text)
            Text("粘贴 CHANVK1:…、JSON，或 local.properties 里的 vkey.* 多行。钥匙只保存在本机 Keychain。")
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
            keyRow("wrapkey", String(m.wrapkey.prefix(16)) + "…")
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
