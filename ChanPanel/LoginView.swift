import SwiftUI
import UIKit
import Combine

struct LoginView: View {
    @EnvironmentObject var session: AppSession

    @State private var channel = 0          // 0 引力域 / 1 小安
    @State private var phone = ""
    @State private var code = ""
    @State private var statusText = ""
    @State private var busy = false
    @State private var countdown = 0
    @State private var captchaKey: String?
    @State private var captchaImage: UIImage?
    @State private var needCaptcha = false
    @State private var smsSent = false

    @State private var qrImage: UIImage?
    @State private var qrId = ""
    @State private var qrMsg = "正在获取二维码…"
    @State private var qrRetry = false
    @State private var qrGeneration = 0

    private let api = ChanAPI.shared
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                brandHeader

                HStack(spacing: 4) {
                    tabButton("引力通道", 0)
                    tabButton("小安通道", 1)
                }
                .padding(4)
                .background(Brand.surface2)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
                .padding(.top, 18)

                Text(channel == 0 ? "官方全功能通道（推荐）" : "小程序备用通道（功能较少）")
                    .font(.system(size: 12.5))
                    .foregroundColor(Brand.tertiary)
                    .padding(.top, 8)

                phoneCard
                    .padding(.top, 16)

                HStack(spacing: 10) {
                    Rectangle().fill(Brand.stroke).frame(height: 1)
                    Text("或使用引力域 App 扫码")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(Brand.tertiary)
                        .fixedSize()
                    Rectangle().fill(Brand.stroke).frame(height: 1)
                }
                .padding(.top, 22)
                .padding(.bottom, 12)

                qrCard

                if qrRetry {
                    Button("刷新二维码") { Task { await loadQr() } }
                        .buttonStyle(BrandButtonStyle(filled: false))
                        .padding(.top, 14)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 36)
        }
        .background(AppBackground())
        .onReceive(ticker) { _ in if countdown > 0 { countdown -= 1 } }
        .onChange(of: phone) { newValue in
            if channel == 0 && newValue.count == 11 && captchaImage == nil && !smsSent {
                Task { await loadCaptcha() }
            }
        }
        .task(id: qrGeneration) { await pollQr() }
    }

    private var brandHeader: some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(colors: [Brand.accent, Brand.accentStrong],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "car.side.fill")
                    .font(.system(size: 29, weight: .medium))
                    .foregroundColor(.white)
            }
            .frame(width: 66, height: 66)
            .shadow(color: Brand.accent.opacity(0.35), radius: 18, y: 8)

            Text("CHAN-Panel")
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .foregroundColor(Brand.text)
            Text("CONNECTED CAR · IOS")
                .font(.system(size: 10, weight: .bold))
                .tracking(2.2)
                .foregroundColor(Brand.accent)
        }
        .padding(.top, 28)
    }

    private func tabButton(_ title: String, _ value: Int) -> some View {
        let selected = channel == value
        return Button {
            channel = value
            captchaKey = nil; captchaImage = nil; needCaptcha = false; smsSent = false
            code = ""; statusText = ""; countdown = 0
        } label: {
            Text(title)
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundColor(selected ? Brand.text : Brand.tertiary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 42)
                .background(selected ? Brand.surface : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .shadow(color: selected ? Color.black.opacity(0.08) : .clear, radius: 6, y: 2)
        }
        .buttonStyle(PressableTileStyle())
    }

    private var phoneCard: some View {
        VStack(spacing: 10) {
            FieldBox(icon: "phone", placeholder: "手机号", text: $phone, keyboard: .numberPad)

            HStack(spacing: 6) {
                FieldBox(icon: "checkmark.shield",
                         placeholder: needCaptcha ? "图形验证码" : "短信验证码",
                         text: $code,
                         keyboard: needCaptcha ? .default : .numberPad)
                if let img = captchaImage {
                    Image(uiImage: img)
                        .resizable().scaledToFit()
                        .frame(width: 82, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Brand.stroke))
                        .onTapGesture { Task { await loadCaptcha() } }
                }
            }

            HStack(spacing: 10) {
                Button {
                    Task { await sendCode() }
                } label: {
                    Text(countdown > 0 ? "\(countdown)s" : "获取验证码")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundColor(Brand.red)
                        .frame(maxWidth: .infinity).frame(height: 46)
                        .background(Brand.bg)
                        .clipShape(RoundedRectangle(cornerRadius: 11))
                        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Brand.stroke))
                }
                .disabled(busy || countdown > 0)

                Button {
                    Task { await doLogin() }
                } label: {
                    HStack(spacing: 6) {
                        if busy { ProgressView().tint(.white) }
                        Text(busy ? "登录中…" : "登录")
                    }
                }
                .buttonStyle(BrandButtonStyle())
                .frame(maxWidth: .infinity)
                .disabled(busy)
            }

            if !statusText.isEmpty {
                Text(statusText)
                    .font(.system(size: 12))
                    .foregroundColor(Brand.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
        .card(radius: 24, padding: 18)
    }

    private var qrCard: some View {
        VStack(spacing: 12) {
            if let img = qrImage {
                Image(uiImage: img).interpolation(.none).resizable().scaledToFit()
                    .frame(width: 200, height: 200)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(Brand.bg).frame(width: 200, height: 200)
                    ProgressView()
                }
            }
            Text(qrMsg)
                .font(.system(size: 13))
                .foregroundColor(Brand.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .background(Brand.surface)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Brand.stroke, lineWidth: 1))
        .shadow(color: .black.opacity(0.05), radius: 12, y: 6)
    }

    private func loadCaptcha() async {
        guard channel == 0, phone.count == 11 else { return }
        guard let g = await UniAuth.fetchGraphics(phone: phone) else { return }
        captchaKey = g.key
        if let data = Data(base64Encoded: g.imageB64, options: .ignoreUnknownCharacters) {
            captchaImage = UIImage(data: data)
        }
        needCaptcha = true
    }

    private func sendCode() async {
        guard phone.count == 11 else { statusText = "请输入 11 位手机号"; return }
        if channel == 1 {
            busy = true
            let ok = await api.sendXiaoanCode(phone)
            busy = false
            if ok { smsSent = true; statusText = "验证码已发送，请查收短信"; countdown = 60 }
            else { statusText = "发送失败，请稍后重试" }
            return
        }
        if !needCaptcha || captchaKey == nil || captchaImage == nil {
            await loadCaptcha()
            statusText = "请先输入右侧图形验证码，再点一次获取验证码"
            code = ""
            return
        }
        guard !code.isEmpty else { statusText = "请先输入右侧图形验证码"; return }
        guard let key = captchaKey else { return }
        busy = true
        let err = await api.sendUniSms(phone: phone, graphicsKey: key, graphicsCode: code)
        busy = false
        if err == nil {
            smsSent = true; needCaptcha = false; captchaKey = nil; captchaImage = nil; code = ""
            statusText = "验证码已发送，请查收短信"; countdown = 60
        } else {
            statusText = err ?? "发送失败"
            await loadCaptcha()
        }
    }

    private func doLogin() async {
        guard phone.count == 11 else { statusText = "请填写 11 位手机号"; return }
        guard code.count >= 4 else { statusText = "请填写短信验证码"; return }
        busy = true
        statusText = "正在登录…"
        let err: String?
        if channel == 0 { err = await api.loginUni(phone: phone, code: code) }
        else { err = await api.loginXiaoan(phone: phone, code: code) }
        busy = false
        if let e = err {
            statusText = "登录失败：\(e)"
        } else {
            statusText = "登录成功"
            await session.onLoginSuccess()
        }
    }

    private func loadQr() async {
        qrRetry = false
        qrMsg = "正在获取二维码…"
        qrImage = nil
        if let (id, data) = await api.requestQrCode() {
            qrId = id
            qrImage = UIImage(data: data)
            qrMsg = "请用引力域 App 扫码"
            qrGeneration += 1
        } else {
            qrMsg = "二维码获取失败"
            qrRetry = true
        }
    }

    private func pollQr() async {
        if qrId.isEmpty { await loadQr(); return }
        while !Task.isCancelled && !session.loggedIn {
            let state = await api.pollQrStatus(qrId)
            if state == "authorized" {
                qrMsg = "登录成功"
                await session.onLoginSuccess()
                return
            } else if state == "token_fail" {
                qrMsg = "换取 token 失败，请重试"; qrRetry = true; return
            } else if state == "scanned" {
                qrMsg = "已扫码，请在手机上确认"
            } else {
                qrMsg = "等待扫码…"
            }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }
}
