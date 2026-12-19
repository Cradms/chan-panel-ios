import SwiftUI
import UIKit

// MARK: - Official 引力域 Bluetooth action bridge

/// 引力域 3.3.0 在系统 Shortcuts 中公开了 AppIntent `TestApp.BlueLock`（标题“蓝牙解闭锁”）。
/// 本 App 通过已命名的快捷指令调用它；车辆蓝牙认证继续由已开通数字钥匙的官方 App 完成。
enum OfficialBlueLock {
    static let shortcutName = "CHAN-蓝牙解闭锁"
    static let actionTitle = "蓝牙解闭锁"
    static let officialAppName = "引力域"
    static let lastLaunchKey = "officialBlueLock.lastLaunchAt"
    static let launchCountKey = "officialBlueLock.launchCount"

    /// `shortcuts://run-shortcut?name=CHAN-蓝牙解闭锁`
    static var runURL: URL? {
        var components = URLComponents()
        components.scheme = "shortcuts"
        components.host = "run-shortcut"
        components.queryItems = [URLQueryItem(name: "name", value: shortcutName)]
        return components.url
    }

    static var shortcutsURL: URL? {
        URL(string: "shortcuts://")
    }

    static var lastLaunch: Date? {
        let value = UserDefaults.standard.double(forKey: lastLaunchKey)
        return value > 0 ? Date(timeIntervalSince1970: value) : nil
    }

    static var launchCount: Int {
        UserDefaults.standard.integer(forKey: launchCountKey)
    }

    /// 交给系统 Shortcuts 执行官方动作。`opened` 只表示系统接受 URL，车辆响应由官方 App/车辆决定。
    @MainActor
    static func run(completion: @escaping (Bool) -> Void) {
        guard let url = runURL else {
            completion(false)
            return
        }
        UIApplication.shared.open(url, options: [:]) { accepted in
            DispatchQueue.main.async {
                if accepted {
                    let defaults = UserDefaults.standard
                    defaults.set(Date().timeIntervalSince1970, forKey: lastLaunchKey)
                    defaults.set(defaults.integer(forKey: launchCountKey) + 1, forKey: launchCountKey)
                }
                completion(accepted)
            }
        }
    }
}

// MARK: - Shared content

struct OfficialBluetoothKeyContent: View {
    @State private var busy = false
    @State private var status = ""
    @State private var lastLaunch: Date?
    @State private var launchCount = 0
    @Environment(\.scenePhase) private var scenePhase

    private let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm:ss"
        return formatter
    }()

    var body: some View {
        VStack(spacing: 12) {
            hero
            actionCard
            guideCard
            statusCard
        }
        .onAppear {
            lastLaunch = OfficialBlueLock.lastLaunch
            launchCount = OfficialBlueLock.launchCount
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active, lastLaunch != nil, status.hasPrefix("已唤起") {
                status = "已返回 CHAN-Panel。车锁状态以车辆反馈为准。"
            }
        }
    }

    // MARK: Hero

    private var hero: some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x16304D), Color(hex: 0x07111F)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle()
                .fill(Brand.accent.opacity(0.22))
                .frame(width: 180, height: 180)
                .blur(radius: 36)
                .offset(x: 42, y: -74)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 26, height: 26)
                        .background(Brand.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Text("OFFICIAL BLUETOOTH KEY")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .tracking(1.2)
                        .foregroundColor(Brand.heroMuted)
                    Spacer()
                    Text("APPINTENT")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .tracking(0.8)
                        .foregroundColor(Brand.heroMuted)
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
                }

                Text("蓝牙解闭锁")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(.white)

                Text("由已开通数字钥匙的\(OfficialBlueLock.officialAppName)执行。CHAN-Panel 只负责发起动作，官方进程负责与车辆完成蓝牙认证。")
                    .font(.system(size: 12.5))
                    .foregroundColor(Brand.heroMuted)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(18)
        }
        .shadow(color: Color.black.opacity(0.22), radius: 16, x: 0, y: 8)
    }

    // MARK: Action

    private var actionCard: some View {
        VStack(spacing: 11) {
            Button {
                fire()
            } label: {
                HStack(spacing: 8) {
                    if busy {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "dot.radiowaves.left.and.right")
                    }
                    Text(busy ? "正在调用官方动作…" : "运行蓝牙解闭锁")
                        .font(.system(size: 16, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: 54)
            }
            .buttonStyle(BrandButtonStyle())
            .disabled(busy)

            HStack(spacing: 8) {
                Text("快捷指令：\(OfficialBlueLock.shortcutName)")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundColor(Brand.tertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Label("官方动作", systemImage: "checkmark.seal.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Brand.green)
            }
        }
        .card(radius: 18, padding: 14)
    }

    // MARK: One-time setup

    private var guideCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("首次设置")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Brand.text)
                Spacer()
                Text("约 20 秒 · 仅一次")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(Brand.tertiary)
            }

            step(number: 1, icon: "square.and.pencil", title: "打开系统「快捷指令」并新建快捷指令")
            step(number: 2, icon: "plus.circle.fill", title: "添加操作 → 搜索「\(OfficialBlueLock.officialAppName)」→ 选择「蓝牙解闭锁」")
            step(number: 3, icon: "tag.fill", title: "把快捷指令命名为下方名称并保存")

            HStack(spacing: 6) {
                Image(systemName: "textformat")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Brand.accent)
                Text(OfficialBlueLock.shortcutName)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundColor(Brand.text)
                Spacer()
                Text("\(OfficialBlueLock.shortcutName.count) 字符")
                    .font(.system(size: 10.5))
                    .foregroundColor(Brand.tertiary)
            }
            .padding(.horizontal, 11).padding(.vertical, 9)
            .background(Brand.surface2)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Brand.stroke, lineWidth: 1))

            HStack(spacing: 10) {
                Button {
                    UIPasteboard.general.string = OfficialBlueLock.shortcutName
                    status = "已复制快捷指令名称。粘贴到系统快捷指令的标题即可。"
                } label: {
                    Label("复制名称", systemImage: "doc.on.doc")
                }
                .buttonStyle(BrandButtonStyle(filled: false))

                Button {
                    openShortcuts()
                } label: {
                    Label("打开快捷指令", systemImage: "arrow.up.forward.app")
                }
                .buttonStyle(BrandButtonStyle(filled: false))
            }
            .font(.system(size: 13, weight: .semibold))

            Text("请保持\(OfficialBlueLock.officialAppName)已安装、账号已登录且车辆钥匙已开通。建好一次后，以后只需点上方“运行蓝牙解闭锁”。")
                .font(.system(size: 11.5))
                .foregroundColor(Brand.tertiary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(radius: 18, padding: 14)
    }

    private func step(number: Int, icon: String, title: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .frame(width: 22, height: 22)
                .background(Brand.accent)
                .clipShape(Circle())
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(Brand.secondary)
                .frame(width: 20, height: 22)
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(Brand.text)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    // MARK: Status

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(lastLaunch == nil ? Brand.orange : Brand.green)
                    .frame(width: 7, height: 7)
                Text(lastLaunch == nil ? "等待首次调用" : "已调用 \(launchCount) 次")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(Brand.text)
                Spacer()
                if let lastLaunch {
                    Text(timeFormatter.string(from: lastLaunch))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(Brand.tertiary)
                }
            }
            if !status.isEmpty {
                Text(status)
                    .font(.system(size: 12))
                    .foregroundColor(Brand.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("操作前请确认车辆处于安全停放状态。点按后系统会切到快捷指令并执行官方“蓝牙解闭锁”动作。")
                .font(.system(size: 11.5))
                .foregroundColor(Brand.tertiary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(radius: 16, padding: 13)
    }

    // MARK: Actions

    private func fire() {
        guard !busy else { return }
        busy = true
        status = "正在唤起系统快捷指令…"
        OfficialBlueLock.run { accepted in
            busy = false
            lastLaunch = OfficialBlueLock.lastLaunch
            launchCount = OfficialBlueLock.launchCount
            status = accepted
                ? "已唤起快捷指令“\(OfficialBlueLock.shortcutName)”。观察车辆解闭锁反馈；若没有反应，先按首次设置检查动作。"
                : "系统没有接受快捷指令调用。请点“打开快捷指令”检查是否已创建同名快捷指令。"
        }
    }

    private func openShortcuts() {
        guard let url = OfficialBlueLock.shortcutsURL else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }
}

// MARK: - 我的 → 蓝牙数字钥匙

struct DigitalKeyView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            OfficialBluetoothKeyContent()
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
        }
        .background(AppBackground())
        .navigationTitle("蓝牙数字钥匙")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("关闭") { dismiss() }
            }
        }
    }
}

// MARK: - 控车 → 蓝牙控车

struct DigitalKeyPanel: View {
    var body: some View {
        OfficialBluetoothKeyContent()
    }
}
