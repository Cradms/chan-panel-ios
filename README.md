# CHAN-Panel iOS

长安汽车第三方控车客户端是基于 **CHAN-Panel 1.1.5 (183)** 的 iOS 原生复刻（SwiftUI，iOS 16+，无第三方依赖），当前版本 **1.4.0 (186)**。蓝牙数字钥匙页面恢复为独立 `CHANVK1` 导入导出、原生 BLE 探测与握手接口。

对应 Android APK：`io.github.aw1y2z.changan`，25,220,430 字节，SHA256 `79C718E4241703E64083E91434F139730CAA6C5B42FF72DB6F13B6B463F21A2C`。

界面按 [ui-ux-pro-max-skill](https://github.com/nextlevelbuilder/ui-ux-pro-max-skill) 的检索结果重构为 **Midnight Cockpit**（夜间驾驶舱 + 精密仪表 + 单一行动红）：深蓝黑 hero、语义状态胶囊、20–28pt 分层卡片、等宽数字、浅/深双主题 token；详细规格见 [`design-system/chan-panel/MASTER.md`](design-system/chan-panel/MASTER.md)。

最新真编译：Codemagic build `6b26874d4d74f41ebdee4156`，commit `46bbf7b0035e921d5eeb9eb9c8de28cad4efbf96`，全部构建步骤 success；`CHAN-Panel-unsigned.ipa` 1,388,725 字节（SHA256 `2c7826308ecbc5fe3590641b60d3338fee23f5585638f560179401724f8b9487`），版本 1.4.0 (186)，内嵌 `ChanPanelWidgetExtension.appex`。

## 已实现

- **登录**：引力域手机号 + 图形验证码 + 短信；小安手机号 + 短信；引力域 App 扫码授权。手机号登录后自动换 VCS 全功能通道。
- **控车**：16 条 VRTM 指令；锁车/解锁、启动/熄火、开/关空调、开/关车窗、开/关天窗、开/关后备箱 6 组合并为双态滑动开关。按钮根据最新车况显示下一步动作，成功后文字与图标滑动到另一侧；支持 2/3/4 列宽度、顺序保存、确认弹窗、结果轮询。
- **仪表盘**：17 项检测；新增油量百分比（后端字段缺失时按 53L 估算）和可点击的油耗入口；车辆外观图优先从 `/app2/api/resource/list?pubCode=CARPNG` 拉取并缓存，失败时显示打包的 C281 官方外观回退图。
- **我的**：头像（相册/默认）、账号、多车切换、车辆改名（仅本机）、深色模式、控车协议、关于、退出登录。
- **消息中心**：官方消息（APP-CONTROL / APP-SECURITY，分页、已读）+ 本机安全守护/点熄火记录。
- **车辆数据**：行车轨迹（7/30/90 天）、全景照片（“远程拍照 · 360 全景”：优先开放平台免 PIN 的 VCS 拍照路径，无控车码不预弹输入框；仅服务端明确返回“控车码错误”才提示输入，成功后约 25 秒自动刷新）、操作记录、控车码管理、油耗记录与云端日趋势。
- **蓝牙数字钥匙**：独立 `CHANVK1` / JSON / `vkey.*` 导入导出、Keychain 存储、CoreBluetooth 扫描/连接/服务发现/预认证。BLE GATT 同时兼容引力域 `160edd70…` 与长安车控 4.7.3 的 `FFF0/FFF1/FFF2` 服务。0082 白盒 KDF 仍待从 Android 厂商库移植，未注入 provider 时握手会明确返回 `cryptoUnavailable`。
- **桌面小部件**：WidgetKit `ChanPanelWidgetExtension`（`io.github.aw1y2z.changan.widget`，small + medium）展示车辆名、续航、油量/百分比、车锁、发动机、里程、位置/坐标和更新时间，并提供锁车/解锁、空调、后备箱、寻车快捷按钮。主 App 将 `WidgetSnapshot` 写入 App Group `group.io.github.aw1y2z.changan` 并 `reloadAllTimelines`；点击按钮通过 `chanpanel://control/<rawValue>` 打开 App 后直接下发。
- 小部件数据依赖两个 target 的签名 Profile 都开通同一 App Group（需要有效开发者账号/描述文件）；共享容器不可用时小部件显示 `-- / 打开 App 同步` 占位。签名方还必须保留并重签 `PlugIns/ChanPanelWidgetExtension.appex`。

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
  DigitalKeyView.swift     独立 CHANVK1 导入导出、原生 BLE 扫描/预认证/握手
  FuelView.swift           油耗趋势、当前油量百分比、本地加油记录与实测油耗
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

## 小部件签名说明

- 小部件只做展示和深链，不读取主 App 的 UserDefaults/App Group；因此不依赖付费开发者账号的 App Group 能力。
- 自签工具必须重签 `Payload/ChanPanel.app/PlugIns/ChanPanelWidgetExtension.appex` 并保留 `NSExtensionPointIdentifier=com.apple.widgetkit-extension`；只重签主 App、丢弃或覆盖 `.appex` 的流程会让小部件注册失败。
- 深链：`chanpanel://control/lock`、`unlock`、`openAir`、`searchCar`、`openTrunk`、`remoteStart`。App 前台处理 URL 后直接执行并刷新车况。

## 蓝牙钥匙使用前提

1. 从安卓版 CHAN-Panel 导出 `CHANVK1:…`。
2. 打开 CHAN-Panel → 控车 → 蓝牙控车 / 我的 → 蓝牙数字钥匙，粘贴导入。材料只存本机 Keychain。
3. 独立 BLE 页面可扫描、连接并做预认证；完整 0082/8070 仍需白盒 crypto provider，当前 UI 会在未注入时标明。

## 边界

- 未签名 IPA，用 AltStore / Sideloadly / 爱思助手自签安装。
- 第三方开源客户端，与长安汽车官方无关。所有 token、控车码、车辆别名、钥匙材料只保存在本机。
