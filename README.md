# CHAN-Panel iOS

长安汽车第三方控车客户端是基于 **CHAN-Panel 1.1.5 (183)** 的 iOS 原生复刻（SwiftUI，iOS 16+，无第三方依赖），当前版本 **1.2.0 (184)**。蓝牙钥匙直接调用官方引力域 3.3.0 的 `BlueLock`（“蓝牙解闭锁”）AppIntent。

对应 Android APK：`io.github.aw1y2z.changan`，25,220,430 字节，SHA256 `79C718E4241703E64083E91434F139730CAA6C5B42FF72DB6F13B6B463F21A2C`。

界面按 [ui-ux-pro-max-skill](https://github.com/nextlevelbuilder/ui-ux-pro-max-skill) 的检索结果重构为 **Midnight Cockpit**（夜间驾驶舱 + 精密仪表 + 单一行动红）：深蓝黑 hero、语义状态胶囊、20–28pt 分层卡片、等宽数字、浅/深双主题 token；详细规格见 [`design-system/chan-panel/MASTER.md`](design-system/chan-panel/MASTER.md)。

最新真编译：Codemagic build `6b26481ff818d5d153903d7a`，commit `95b462acce39857778b07a073003a1373a9234f1`，全部构建步骤 success；`CHAN-Panel-unsigned.ipa` 982,957 字节（SHA256 `633f4197c6d0c1886453f8de956a42a24b32154baf526ad47979af57d3bb4706`），版本 1.2.0 (184)。

## 已实现

- **登录**：引力域手机号 + 图形验证码 + 短信；小安手机号 + 短信；引力域 App 扫码授权。手机号登录后自动换 VCS 全功能通道。
- **控车**：16 条 VRTM 指令（锁车/解锁/远程启动/熄火/车窗开/关/微开/天窗开/关/鸣笛/闪灯/寻车/空调开/关/后备箱开/关），空调温度可调；支持 2/3/4 列宽度与顺序保存、确认弹窗、结果轮询。
- **仪表盘**：续航、油量、车锁/车门/车窗/天窗/后备箱/引擎盖/空调/电瓶/四轮胎压/PM2.5/车内外温度/总里程/油耗/钥匙/水温；车辆位置与地图跳转；下拉刷新。
- **我的**：头像（相册/默认）、账号、多车切换、车辆改名（仅本机）、深色模式、控车协议、关于、退出登录。
- **消息中心**：官方消息（APP-CONTROL / APP-SECURITY，分页、已读）+ 本机安全守护/点熄火记录。
- **车辆数据**：行车轨迹（7/30/90 天）、全景照片、操作记录、控车码管理。
- **蓝牙数字钥匙**：蓝牙控车页直接提供“运行蓝牙解闭锁”按钮。首次在系统「快捷指令」里新建一个包含引力域官方“蓝牙解闭锁”动作、命名为 `CHAN-蓝牙解闭锁` 的快捷指令；之后在 CHAN-Panel 一键调用。App 内已提供复制名称、打开快捷指令和步骤向导，无需导入任何私钥或奔波于多个方案。

## 工程结构

```
ChanPanel/
  ChanPanelApp.swift       入口 + 三 Tab
  LoginView.swift          手机号/扫码登录
  ControlView.swift        控车页（云端/蓝牙）
  DashboardView.swift      仪表盘
  MineView.swift           我的
  InfoCenterView.swift     消息中心
  VehicleDataView.swift    行程/照片/记录/控车码
  DigitalKeyView.swift     官方蓝牙解闭锁快捷动作桥接：向导、调用、状态
  ChanAPI.swift            三通道接口 + 签名 + VCS
  UniAuth.swift            引力域加密登录
  Crypto.swift             AES / RSA / SHA / HMAC
  SessionStore.swift       本机会话与布局
  InfoCenter.swift         本机安全消息
  DigitalKey/              旧实验协议实现（保留源码，不参与界面调用）
```

## 编译（无 Mac 时走 Codemagic）

仓库含 `codemagic.yaml`，工作流 `chan-panel-unsigned` 会：

1. `brew install xcodegen`
2. `xcodegen generate`
3. `xcodebuild`（`CODE_SIGNING_ALLOWED=NO`）真编译
4. 打包 `CHAN-Panel-unsigned.ipa`

本地 macOS 编译：

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project ChanPanel.xcodeproj -scheme ChanPanel -configuration Release \
  -sdk iphoneos -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
```

## 蓝牙钥匙使用前提

1. iPhone 保留官方引力域 3.3.0（或更新）并登录已开通蓝牙数字钥匙的账号。
2. 首次打开 CHAN-Panel → 控车 → 蓝牙控车，按页面向导在系统「快捷指令」中新建同名快捷指令 `CHAN-蓝牙解闭锁`，动作选择引力域官方「蓝牙解闭锁」。
3. 返回 CHAN-Panel 点击“运行蓝牙解闭锁”。

蓝牙认证和车钥匙始终由官方 App 执行；CHAN-Panel 通过系统 Shortcuts URL 调起该动作，不读取或保存私钥。真车响应取决于车辆钥匙状态、停靠环境和官方动作本身。

## 边界

- 未签名 IPA，用 AltStore / Sideloadly / 爱思助手自签安装。
- 第三方开源客户端，与长安汽车官方无关。所有 token、控车码、车辆别名、钥匙材料只保存在本机。
