import SwiftUI

/// 4.7.3 `BtBindActivity` + `BtMonitorService` 的 iOS 界面：
/// 15 秒扫描选一台绑定；绑定后 6 秒扫描 / 3 秒间隔；连续 2 轮靠近解锁、3 轮离开关锁。
struct BleAutoUnlockView: View {
    @EnvironmentObject var session: AppSession
    @ObservedObject private var monitor = BleAutoUnlockController.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            statusHeader
            boundCard
            Text("按 4.7.3 操作逻辑：扫描 15 秒选设备绑定 → 每轮 6 秒扫描 + 3 秒间隔 → 连续 2 轮看到且 RSSI≥阈值解锁，连续 3 轮看不到关锁 → 云端指令后最多 6 次读车况确认。iOS 用 identifier/名称代替 MAC；无 Service UUID 的全量扫描退到后台后会被系统暂停，前台监听最可靠。")
                .font(.system(size: 11)).foregroundColor(Brand.tertiary)
            scanBox
            if monitor.scannedOnce || monitor.scanning { deviceList }
            thresholdRow
            if !monitor.roundInfo.isEmpty || monitor.commandBusy {
                HStack(spacing: 6) {
                    if monitor.commandBusy { ProgressView().scaleEffect(0.72) }
                    Text(monitor.roundInfo.isEmpty ? monitor.stateText : monitor.roundInfo)
                        .font(.system(size: 11.5, weight: .medium)).foregroundColor(Brand.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(9).background(Brand.bg).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            if !monitor.logs.isEmpty { logBox }
        }
        .onAppear {
            monitor.onVehicleStatus = { status in
                session.status = status
                let added = InfoCenter.observe(status)
                if !added.isEmpty { session.infoUnread = InfoCenter.unreadCount() }
            }
        }
    }

    private var statusHeader: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: monitor.near ? "car.side.fill" : "dot.radiowaves.left.and.right")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(monitor.near ? Brand.green : Brand.blue)
                .frame(width: 32, height: 32)
                .background((monitor.near ? Brand.green : Brand.blue).opacity(0.11))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("蓝牙自动解锁").font(.system(size: 14, weight: .semibold)).foregroundColor(Brand.text)
                Text(monitor.stateText).font(.system(size: 11)).foregroundColor(Brand.tertiary)
                    .lineLimit(2).minimumScaleFactor(0.75)
            }
            Spacer(minLength: 4)
            Toggle("", isOn: Binding(get: { monitor.enabled }, set: { monitor.setEnabled($0) }))
                .labelsHidden()
                .tint(Brand.accent)
                .disabled(!monitor.isBound && !monitor.enabled)
                .accessibilityLabel("蓝牙自动解锁监听开关")
                .accessibilityValue(monitor.enabled ? "开" : "关")
        }
    }

    private var boundCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            if monitor.isBound {
                HStack(spacing: 8) {
                    Image(systemName: "link.circle.fill").font(.system(size: 17)).foregroundColor(Brand.green)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("已绑定：\(monitor.boundName.isEmpty ? "未知设备" : monitor.boundName)")
                            .font(.system(size: 12.5, weight: .semibold)).foregroundColor(Brand.text).lineLimit(1)
                        Text("\(monitor.boundIdentifier.prefix(8))… · 靠近阈值 \(monitor.rssiThreshold) dBm")
                            .font(.system(size: 10.5, design: .monospaced)).foregroundColor(Brand.tertiary)
                    }
                    Spacer(minLength: 4)
                    Button("解绑") { monitor.unbind() }
                        .font(.system(size: 11.5, weight: .semibold)).foregroundColor(Brand.accent)
                        .padding(.horizontal, 10).frame(minHeight: 30)
                        .background(Brand.redSoft).clipShape(Capsule())
                        .buttonStyle(.plain)
                }
                Text(monitor.enabled ? "监听已开启：靠近自动解锁，离开自动关锁。" : "已绑定，监听开关当前关闭。")
                    .font(.system(size: 11)).foregroundColor(monitor.enabled ? Brand.green : Brand.tertiary)
            } else {
                Text("未绑定蓝牙设备。先点下方“扫描附近蓝牙（15 秒）”，然后在结果里点选一个设备；只能绑定一个，选新设备会替换旧绑定。")
                    .font(.system(size: 11.5)).foregroundColor(Brand.secondary)
            }
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.bg).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
    }

    private var scanBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundColor(Brand.blue)
                Text("扫描附近蓝牙（15 秒）").font(.system(size: 12.5, weight: .semibold)).foregroundColor(Brand.text)
                Spacer()
                Button { monitor.scanForBinding() } label: {
                    HStack(spacing: 5) {
                        if monitor.scanning { ProgressView().scaleEffect(0.72) }
                        Text(monitor.scanning ? "扫描中…" : (monitor.scannedOnce ? "重新扫描" : "开始扫描"))
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 12).frame(minHeight: 34)
                    .background(Brand.blue.opacity(monitor.scanning ? 0.09 : 0.14))
                    .foregroundColor(Brand.blue).clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(monitor.scanning)
            }
            if !monitor.scanStatus.isEmpty {
                Text(monitor.scanStatus).font(.system(size: 11)).foregroundColor(Brand.tertiary)
            }
        }
        .padding(10).background(Brand.surface2).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
    }

    private var deviceList: some View {
        let sorted = monitor.discovered.sorted { a, b in
            if a.hasVIN != b.hasVIN { return a.hasVIN }
            if a.isConnectable != b.isConnectable { return a.isConnectable }
            return a.rssi > b.rssi
        }
        return VStack(alignment: .leading, spacing: 6) {
            if sorted.isEmpty && !monitor.scanning {
                Text("未发现 BLE 广播。确认手机蓝牙已开启并靠近车端后重试。")
                    .font(.system(size: 11.5)).foregroundColor(Brand.orange)
            }
            ForEach(sorted, id: \.identifier) { d in
                let bound = d.identifier.uuidString == monitor.boundIdentifier
                Button { monitor.bind(d) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: d.hasVIN ? "car.side.fill" : "wave.3.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(d.hasVIN ? Brand.green : Brand.secondary)
                            .frame(width: 24, height: 24)
                            .background((d.hasVIN ? Brand.green : Brand.secondary).opacity(0.11))
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(d.name.isEmpty ? "未知设备" : d.name)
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
                        if bound {
                            Image(systemName: "checkmark.circle.fill").foregroundColor(Brand.green).font(.system(size: 13))
                        } else {
                            Image(systemName: "plus.circle").foregroundColor(Brand.tertiary).font(.system(size: 13))
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(bound ? Brand.green.opacity(0.10) : Brand.bg)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var thresholdRow: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text("靠近判定 RSSI 阈值").font(.system(size: 11.5, weight: .medium)).foregroundColor(Brand.secondary)
                Spacer()
                Button { monitor.adjustRSSI(-5) } label: {
                    Image(systemName: "minus").font(.system(size: 12, weight: .bold))
                        .frame(width: 32, height: 32).background(Brand.surface2)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }.buttonStyle(.plain).foregroundColor(Brand.text).disabled(monitor.rssiThreshold <= -100)
                Text("\(monitor.rssiThreshold) dBm").font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    .foregroundColor(Brand.text).frame(minWidth: 70)
                Button { monitor.adjustRSSI(5) } label: {
                    Image(systemName: "plus").font(.system(size: 12, weight: .bold))
                        .frame(width: 32, height: 32).background(Brand.surface2)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }.buttonStyle(.plain).foregroundColor(Brand.text).disabled(monitor.rssiThreshold >= 0)
            }
            Text("默认 -80；数值越高越近才触发（-65 更严格），越低越容易触发（-90 更宽松），-100 近似不限制。")
                .font(.system(size: 10.5)).foregroundColor(Brand.tertiary)
        }
    }

    private var logBox: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("自动解锁日志").font(.system(size: 11, weight: .semibold)).foregroundColor(Brand.tertiary)
            ForEach(Array(monitor.logs.prefix(10).enumerated()), id: \.offset) { _, line in
                Text(line).font(.system(size: 9.5, design: .monospaced))
                    .foregroundColor(Brand.tertiary).lineLimit(1).minimumScaleFactor(0.72)
            }
        }
        .padding(9).frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.bg).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}
