# CHAN-Panel iOS

长安汽车第三方控车客户端是基于 **CHAN-Panel 1.1.5 (183)** 的 iOS 原生复刻（SwiftUI，iOS 16+，无第三方依赖），当前版本 **1.6.0 (191)**。全部控车卡片使用实时绑定 `Binding` 的滑动开关；蓝牙控车页按长安车控 4.7.3 源码拆成两个独立功能页：**蓝牙自动解锁**（15 秒扫描 → 绑定设备 → 6 秒/3 秒 RSSI 轮询 → 2 轮靠近解锁 / 3 轮离开关锁 → 云端结果确认）与 **官方钥匙诊断**（15 秒扫描 → 点设备 GATT 连接/服务特征发现/通知订阅）。浅色模式 hero 为冰蓝玻璃卡。

对应 Android APK：`io.github.aw1y2z.changan`，25,220,430 字节，SHA256 `79C718E4241703E64083E91434F139730CAA6C5B42FF72DB6F13B6B463F21A2C`。

界面按 [ui-ux-pro-max-skill](https://github.com/nextlevelbuilder/ui-ux-pro-max-skill) 的检索结果重构为 **Midnight Cockpit**：深色模式午夜蓝黑 hero，浅色模式冰蓝玻璃 hero（深色不再硬套到浅色主题）、语义状态胶囊、20–28pt 分层卡片、等宽数字；详细规格见 [`design-system/chan-panel/MASTER.md`](design-system/chan-panel/MASTER.md)。

最新真编译：Codemagic build `6b274afeb6a65543b415ed34`，commit `af2e5d0388dc944fa4f992c730eebb5bf67f6917`，全部构建步骤 success；`CHAN-Panel-unsigned.ipa` 1,487,445 字节（SHA256 `c7f0bb883d04d7f73f1dfa1ca3da470c84f9a0b1f5e7a458c75fdb1fdf03f01e`），版本 1.6.0 (191)，单 target、无 `.appex`、无 App Group，`UIBackgroundModes=bluetooth-central`。

## 已实现

- **登录**：引力域手机号 + 图形验证码 + 短信；小安手机号 + 短信；引力域 App 扫码授权。手机号登录后自动换 VCS 全功能通道。
- **控车**：16 条 VRTM 指令。全部 10 个控车卡片使用原生滑动开关（`Toggle`）：6 组状态开关绑定实时车况（车锁=已上锁、空调=已开、发动机=运行、车窗=已关、天窗=已开、后备箱=已开）；滑到开侧直接下发对应开指令、滑到关侧下发反向指令，无额外确认弹窗。切换时开关先在本地跟手到目标侧并显示“切换中…”，成功后由刷新后的车况确认位置，失败/超时动画回弹到真实状态并触发错误触感。车窗微开/闪灯/鸣笛/寻车为瞬时开关：滑到开侧执行、结束后自动回位。空调卡片不内嵌加减按钮：长按空调卡片弹出 16–32℃ 温度设定面板（滑条/加减/常用温度快捷值）；空调已开时应用后立即下发新温度，空调关闭时保存为下次开启温度。支持 2/3/4 列宽度、编辑模式长按拖动排序、方向箭头微调与顺序保存。
- **仪表盘**：17 项检测；新增油量百分比（后端字段缺失时按 53L 估算）和可点击的油耗入口；车辆外观图优先从 `/app2/api/resource/list?pubCode=CARPNG` 拉取并缓存，失败时显示打包的 C281 官方外观回退图。
- **我的**：头像（相册/默认）、账号、多车切换、车辆改名（仅本机）、深色模式、控车协议、关于、退出登录。
- **消息中心**：官方消息（APP-CONTROL / APP-SECURITY，分页、已读）+ 本机安全守护/点熄火记录。
- **车辆数据**：行车轨迹（7/30/90 天）、全景照片（“远程拍照 · 360 全景”：优先开放平台免 PIN 的 VCS 拍照路径，无控车码不预弹输入框；仅服务端明确返回“控车码错误”才提示输入，成功后约 25 秒自动刷新）、操作记录、控车码管理、油耗记录与云端日趋势。
- **蓝牙自动解锁（复刻 4.7.3 BtBindActivity + BtMonitorService）**：蓝牙控车页分段“蓝牙自动解锁”。15 秒无过滤扫描，列出设备名、短 identifier、RSSI、可连接性、VIN 命中；点选即绑定唯一设备并默认开启监听（可用开关暂停/恢复，可解绑；选新设备替换旧绑定）。监听每轮扫描 6 秒、间隔 3 秒；MAC 在 iOS 不可见，改为 `CBPeripheral.identifier` 优先、保存名称等于/包含兜底；RSSI 阈值默认 -80 dBm（-100…0，±5 可调）。连续 2 轮看到且 RSSI≥阈值判定靠近 → 云端 `UnLockDoor`；连续 3 轮未看到判定离开 → 云端 `LockDoor`；成功后最多 6 次 `fetchStatus` 确认锁态，只在状态跃迁执行。iOS 标识随系统可能变化；无 Service UUID 全量扫描退后台会被系统暂停，`UIBackgroundModes=bluetooth-central` 已声明，前台监听最可靠。日志显示本轮/连续计数与云端确认结果。
- **官方钥匙诊断（复刻 4.7.3 BleKeyActivity + BleKeyClient）**：分段“官方钥匙诊断”。15 秒无过滤扫描；点设备停止扫描 → 15 秒 GATT 连接 → 服务/特征发现 → 通知订阅/CCCD。iOS 不暴露 Android 的 `requestMtu(185)`，由系统协商。优先引力域 `160edd70…`，其次诊断样本 `FFF0/FFF1/FFF2`；两者都不存在时遍历全部服务，取第一个可写特征与第一个可通知/指示特征兜底。`FFF0/FFF1/FFF2` 在 4.7.3 源码注释中是“常见布局占位、需按实车替换”，不是已证实官方钥匙 UUID。Android 诊断页之所以能 READY 是 `PlainAuthProvider` 无认证直传；iOS 仍缺 0082 白盒 KDF provider，握手/完整控车会返回 `cryptoUnavailable`。另保留独立 `CHANVK1` / JSON / `vkey.*` 导入导出与 Keychain 存储。
- **桌面小部件（已撤下）**：1.4.0 试过 WidgetKit 扩展，但免费个人自签的 Profile 不带 App Group，真机只能显示占位数据；即使补齐界面也无法在目标签名条件下交付。1.5.0 已移除 `ChanPanelWidgetExtension`、`WidgetSnapshot` 与 App Group entitlements，恢复单 target，源码留在 `_logs/widget_abandoned` 作记录。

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

## 小部件状态

- 1.5.0 为单 target（仅 `ChanPanel`），IPA 不再包含 `PlugIns/*.appex`，也不需要 App Group/额外 entitlements，自签安装不再被小部件扩展拖累。
- 保留 `chanpanel://control/<rawValue>` URL Scheme 与 `pendingWidgetAction` 深链入口；后续若改用付费账号并能给主 App 与扩展同时配置 App Group，可从 `_logs/widget_abandoned` 取回实现。

## 蓝牙钥匙使用前提

1. 从安卓版 CHAN-Panel 导出 `CHANVK1:…`。
2. 打开 CHAN-Panel → 控车 → 蓝牙控车 / 我的 → 蓝牙数字钥匙，粘贴导入。材料只存本机 Keychain。
3. 独立 BLE 页面可扫描、连接并做预认证；完整 0082/8070 仍需白盒 crypto provider，当前 UI 会在未注入时标明。

## 边界

- 未签名 IPA，用 AltStore / Sideloadly / 爱思助手自签安装。
- 第三方开源客户端，与长安汽车官方无关。所有 token、控车码、车辆别名、钥匙材料只保存在本机。
