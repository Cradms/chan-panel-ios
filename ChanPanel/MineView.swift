import SwiftUI
import PhotosUI
import UIKit

struct MineView: View {
    @EnvironmentObject var session: AppSession

    @State private var showAccount = false
    @State private var showAbout = false
    @State private var showLogout = false
    @State private var showTheme = false
    @State private var showProtocol = false
    @State private var showDefaultPage = false
    @State private var showDigitalKey = false
    @State private var renameCar: CarInfo?
    @State private var renameText = ""
    @State private var pickerItem: PhotosPickerItem?
    @State private var avatarImage: UIImage?
    @State private var localUnread = 0
    @State private var refreshTick = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                accountCard
                carsCard
                messageCard
                dataCard
                settingsCard
                footer
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 28)
        }
        .background(AppBackground())
        .navigationTitle("我的")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { loadAvatar(); reloadUnread() }
        .sheet(isPresented: $showAccount) { accountSheet }
        .sheet(isPresented: $showAbout) { aboutSheet }
        .sheet(isPresented: $showDigitalKey) { NavigationView { DigitalKeyView() }.environmentObject(session) }
        .sheet(item: $renameCar) { car in renameSheet(car) }
        .confirmationDialog("深色模式", isPresented: $showTheme, titleVisibility: .visible) {
            Button("跟随系统") { session.setTheme(0) }
            Button("浅色") { session.setTheme(1) }
            Button("深色") { session.setTheme(2) }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("默认主页", isPresented: $showDefaultPage, titleVisibility: .visible) {
            Button("仪表盘") { SessionStore.defaultPage = 0 }
            Button("云端控车") { SessionStore.defaultPage = 1 }
            Button("蓝牙控车") { SessionStore.defaultPage = 2 }
            Button("我的") { SessionStore.defaultPage = 3 }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("控车协议", isPresented: $showProtocol, titleVisibility: .visible) {
            Button("自动") { SessionStore.protocolMode = "auto" }
            Button("协议 v3") { SessionStore.protocolMode = "v3" }
            Button("协议 v5") { SessionStore.protocolMode = "v5" }
            Button("旧版 open") { SessionStore.protocolMode = "open" }
            Button("取消", role: .cancel) {}
        }
        .alert("退出登录", isPresented: $showLogout) {
            Button("退出", role: .destructive) { session.logout() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("退出后需要重新用手机号或扫码授权登录，本机保存的控车码、车辆别名也会一并清除。")
        }
        .onChange(of: pickerItem) { item in
            guard let item = item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    saveAvatar(data)
                }
            }
        }
    }

    private var avatarImageOrPlaceholder: some View {
        Group {
            if let img = avatarImage {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [Brand.red.opacity(0.8), Brand.red], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Text(avatarFallback).font(.system(size: 23, weight: .bold)).foregroundColor(.white)
                }
            }
        }
        .frame(width: 58, height: 58)
        .clipShape(Circle())
    }

    private var avatarFallback: String {
        let digits = (session.profile.mobile.isEmpty ? SessionStore.phone : session.profile.mobile).filter { $0.isNumber }
        return String(digits.suffix(2)).isEmpty ? "CP" : String(digits.suffix(2))
    }

    private var accountCard: some View {
        Button { showAccount = true } label: {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(LinearGradient(colors: [Brand.heroTop, Brand.heroBottom],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle().fill(Brand.accent.opacity(0.2)).frame(width: 180, height: 180)
                    .blur(radius: 34).offset(x: 58, y: -88)
                HStack(spacing: 14) {
                    avatarImageOrPlaceholder
                        .overlay(Circle().stroke(Color.white.opacity(0.7), lineWidth: 2))
                        .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("MY GARAGE")
                            .font(.system(size: 10, weight: .bold)).tracking(1.5)
                            .foregroundColor(Brand.heroMuted)
                        Text(session.profile.nickName.isEmpty ? "已登录" : session.profile.nickName)
                            .font(.system(size: 21, weight: .bold, design: .rounded))
                            .foregroundColor(Brand.heroText).lineLimit(1)
                        Text(session.profile.mobile.isEmpty ? SessionStore.phone : session.profile.mobile)
                            .font(.system(size: 12.5)).foregroundColor(Brand.heroMuted)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("\(session.cars.count) 辆")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundColor(Brand.heroText)
                        Text("已绑定").font(.system(size: 10.5)).foregroundColor(Brand.heroMuted)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Brand.heroMuted.opacity(0.8)).padding(.top, 10)
                    }
                }
                .padding(18)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Brand.heroStroke, lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 20, y: 10)
        }
        .buttonStyle(PressableTileStyle())
        .accessibilityLabel("账号 \(session.profile.nickName.isEmpty ? "已登录" : session.profile.nickName)")
    }

    private var carsCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(title: "我的车辆", trailing: "\(session.cars.count) 辆")
            if session.cars.isEmpty {
                EmptyTip(text: "未取到车辆列表，点这里重试")
                    .onTapGesture { Task { await session.refreshAll() } }
            } else {
                ForEach(session.cars) { car in
                    Button { Task { await session.selectCar(car) } } label: {
                        HStack(spacing: 12) {
                            IconBadge(icon: "car.fill", tint: Brand.accent, size: 34)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(SessionStore.aliasOf(car.carId).isEmpty ? car.displayName : SessionStore.aliasOf(car.carId))
                                    .font(.system(size: 14.5, weight: .medium)).foregroundColor(Brand.text)
                                Text(car.vin.isEmpty ? car.plateNumber : car.vin)
                                    .font(.system(size: 11)).foregroundColor(Brand.tertiary).lineLimit(1)
                            }
                            Spacer()
                            if car.carId == session.selectedCarId {
                                Image(systemName: "checkmark.circle.fill").foregroundColor(Brand.red)
                            }
                        }
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button { renameCar = car; renameText = SessionStore.aliasOf(car.carId) } label: {
                            Label("修改车辆名称", systemImage: "pencil")
                        }
                    }
                }
            }
        }
        .card(radius: 20, padding: 14)
    }

    private var messageCard: some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionTitle(title: "消息中心")
            NavigationLink {
                InfoCenterView(category: .control)
            } label: {
                RowLink(icon: "bolt.car.fill", title: "点火熄火", badge: unread(kind: InfoCenter.kindIgnition))
            }
            .buttonStyle(.plain)
            NavigationLink {
                InfoCenterView(category: .security)
            } label: {
                RowLink(icon: "shield.lefthalf.filled", title: "安全守护", badge: unread(kind: InfoCenter.kindSafety))
            }
            .buttonStyle(.plain)
        }
        .card(radius: 20, padding: 14)
    }

    private var dataCard: some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionTitle(title: "车辆数据")
            NavigationLink { VehicleDataView(mode: .driving) } label: {
                RowLink(icon: "map.fill", title: "行车轨迹")
            }.buttonStyle(.plain)
            NavigationLink { VehicleDataView(mode: .media) } label: {
                RowLink(icon: "photo.on.rectangle.angled", title: "全景照片")
            }.buttonStyle(.plain)
            NavigationLink { VehicleDataView(mode: .records) } label: {
                RowLink(icon: "clock.arrow.circlepath", title: "操作记录")
            }.buttonStyle(.plain)
            NavigationLink { VehicleDataView(mode: .pin) } label: {
                RowLink(icon: "lock.shield.fill", title: "控车码管理")
            }.buttonStyle(.plain)
            NavigationLink { FuelView() } label: {
                RowLink(icon: "fuelpump.fill", title: "油耗记录", value: FuelStore.latestPer100.map { String(format: "%.1f L/100km", $0) } ?? "趋势")
            }.buttonStyle(.plain)
        }
        .card(radius: 20, padding: 14)
    }

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionTitle(title: "设置")
            Button { showDefaultPage = true } label: {
                RowLink(icon: "house.fill", title: "默认主页", value: defaultPageLabel)
            }.buttonStyle(.plain)
            Button { showTheme = true } label: {
                RowLink(icon: "circle.lefthalf.filled", title: "深色模式", value: themeLabel)
            }.buttonStyle(.plain)
            Button { showProtocol = true } label: {
                RowLink(icon: "arrow.triangle.branch", title: "控车协议", value: protocolLabel)
            }.buttonStyle(.plain)
            Button { showDigitalKey = true } label: {
                RowLink(icon: "key.fill", title: "蓝牙数字钥匙", value: DigitalKeyUI.isConfigured ? "已导入" : "未获取")
            }.buttonStyle(.plain)
            Button { showAbout = true } label: {
                RowLink(icon: "info.circle.fill", title: "关于", value: "v1.5.2 (190)")
            }.buttonStyle(.plain)
            Button(role: .destructive) { showLogout = true } label: {
                Text("退出登录").font(.system(size: 14.5, weight: .medium)).foregroundColor(Brand.danger)
                    .frame(maxWidth: .infinity).frame(height: 42)
            }
        }
        .card(radius: 20, padding: 14)
    }

    private var footer: some View {
        Text("第三方开源客户端，与长安官方无关\n数据仅保存在本机")
            .font(.system(size: 11)).foregroundColor(Brand.tertiary)
            .multilineTextAlignment(.center).padding(.top, 6)
    }

    private var themeLabel: String {
        switch session.themeMode { case 1: return "浅色"; case 2: return "深色"; default: return "跟随系统" }
    }

    private var defaultPageLabel: String {
        switch SessionStore.defaultPage {
        case 0: return "仪表盘"
        case 2: return "蓝牙控车"
        case 3: return "我的"
        default: return "云端控车"
        }
    }

    private var protocolLabel: String {
        switch SessionStore.protocolMode {
        case "v3": return "协议 v3"
        case "v5": return "协议 v5"
        case "open": return "旧版 open"
        default: return "自动"
        }
    }

    private func unread(kind: String) -> Int {
        InfoCenter.unreadCount(kind: kind)
    }

    private func reloadUnread() {
        localUnread = InfoCenter.unreadCount()
    }

    private var accountSheet: some View {
        NavigationView {
            VStack(spacing: 16) {
                avatarImageOrPlaceholder.scaleEffect(1.6).padding(.top, 26).padding(.bottom, 10)
                Text(session.profile.nickName.isEmpty ? "已登录" : session.profile.nickName)
                    .font(.system(size: 18, weight: .semibold))
                Text(session.profile.mobile.isEmpty ? SessionStore.phone : session.profile.mobile)
                    .font(.system(size: 13)).foregroundColor(Brand.tertiary)
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Label("从相册选择头像", systemImage: "photo")
                        .frame(maxWidth: .infinity).frame(height: 46)
                        .background(Brand.bg).clipShape(RoundedRectangle(cornerRadius: 12))
                }
                Button {
                    clearAvatar()
                } label: {
                    Text("恢复默认头像").frame(maxWidth: .infinity).frame(height: 46)
                }
                .buttonStyle(BrandButtonStyle(filled: false))
                Spacer()
            }
            .padding(.horizontal, 22)
            .navigationTitle("账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { showAccount = false } } }
        }
    }

    private var aboutSheet: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("CHAN-Panel").font(.system(size: 24, weight: .bold))
                    Text("为长安汽车（引力域 / 小安控车）开发的第三方控车客户端 iOS 复刻版。")
                        .font(.system(size: 14)).foregroundColor(Brand.secondary)
                    Text("功能").font(.system(size: 15, weight: .semibold))
                    Text("仪表盘车况、原生 Toggle 双态控车（与实时状态双向绑定）、多车切换、官方消息中心、行车轨迹、远程全景拍照、油耗记录与趋势、操作记录、控车码管理和独立 CHANVK1 蓝牙钥匙入口。")
                        .font(.system(size: 13.5)).foregroundColor(Brand.secondary)
                    Text("声明").font(.system(size: 15, weight: .semibold))
                    Text("与长安汽车官方无关，协议与实现仅供学习研究。所有 token、控车码、车辆别名只保存在本机。")
                        .font(.system(size: 13.5)).foregroundColor(Brand.secondary)
                    Text("版本 1.5.2 (190) · iOS 16+").font(.system(size: 12)).foregroundColor(Brand.tertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .navigationTitle("关于")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { showAbout = false } } }
        }
    }

    private func renameSheet(_ car: CarInfo) -> some View {
        NavigationView {
            Form {
                Section("只改本机显示名，不会同步到车机或官方账号") {
                    TextField("车辆名称", text: $renameText)
                }
                Section {
                    Button("保存") {
                        SessionStore.setAlias(car.carId, renameText)
                        renameCar = nil
                    }
                }
            }
            .navigationTitle("修改车辆名称")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { renameCar = nil } } }
        }
    }

    private func loadAvatar() {
        let path = SessionStore.localAvatarPath
        if !path.isEmpty, let img = UIImage(contentsOfFile: path) { avatarImage = img }
    }

    private func saveAvatar(_ data: Data) {
        guard let img = UIImage(data: data) else { return }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = dir.appendingPathComponent("chan_avatar.jpg")
        if let jpeg = img.jpegData(compressionQuality: 0.85) {
            try? jpeg.write(to: url, options: .atomic)
            SessionStore.localAvatarPath = url.path
            avatarImage = UIImage(data: jpeg)
        }
    }

    private func clearAvatar() {
        SessionStore.localAvatarPath = ""
        avatarImage = nil
        SessionStore.uniAvatar = ""
        pickerItem = nil
    }
}
