# Design System Master File — CHAN-Panel「Midnight Cockpit」

> Built with `nextlevelbuilder/ui-ux-pro-max-skill` data and scripts.
> Project: CHAN-Panel iOS 1.1.5 · Stack: SwiftUI (iOS 16+) · Mode: Light + Dark（深色优先）

## 0. 检索与取舍记录

`--design-system "automotive companion app remote vehicle control telemetry dashboard"` 自动聚合返回的是
Hero-Centric / Motion-Driven（Syncopate + Space Mono），面向营销落地页，与「三 Tab 原生控车工具」不符。
按 skill 的 Query Contract 重试并改用显式 domain 检索，最终采用以下已验证命中：

| 来源查询 | 命中 | 采用方式 |
|---|---|---|
| `product`: `automotive car companion mobile app` | Automotive/Car Dealership；推荐 Dark Mode (OLED) + Glassmorphism；色彩 Brand + Metallic + Dark/Light | 采用「驾驶舱 hero + 语义状态色 + 轻玻璃层」，舍弃落地页 Hero Pattern |
| `style`: `dark dashboard automotive mobile premium` | Dark Mode (OLED)；Data-Dense Dashboard；Material 3 参考 | 采用 OLED 深底 + 数据密集卡片；不照搬 Android M3 组件外观 |
| `color`: `dark automotive red accent dashboard` | Primary `#1E293B` / Secondary `#334155` / Accent `#DC2626` / Background `#F8FAFC` / Card `#FFFFFF` / Muted `#E9EDF1` / Border `#E2E8F0`；Notes「Premium dark + action red」 | 作为浅色 token；深色派生自同组结果：`#020617` 底、`#0E1223` 卡、`#334155` 边、`#F8FAFC` 字 |
| `typography`: `automotive dashboard clean premium` | DM Sans（Premium Sans）；Dashboard Data（Mono + Sans） | iOS 原生不引入 Google 字体：标题/正文映射 SF Pro，数字用 `.rounded` + `.monospacedDigit()`（对齐 Dashboard Data 的等宽数字要求） |
| `--stack swiftui`: `touch target feedback loading state safe area` | 表单校验反馈、ProgressView loading、@State 局部状态；另有 `navigationDestination` 建议（iOS 16+） | 触控区 ≥44pt、按压反馈 120ms、loading 明确、保留现有 NavigationLink 兼容写法 |

> 说明：上述 token 已写入 `ChanPanel/Theme.swift`；hex 不在业务 View 中散落硬编码（除固定的深色 hero 渐变）。

---

## 1. 视觉方向

**Midnight Cockpit — 夜间驾驶舱 + 精密仪表 + 单一行动红。**

- **Hero 区**：深海蓝黑渐变（`#16233A → #050810`），左上/右上极轻的 accent 光晕；承载车名、在线状态、续航/油量、车图与更新时间，是每屏唯一强视觉锚点。
- **内容区**：浅色模式为冷白蓝底（`#F3F6FB`）+ 白卡；深色模式为 OLED 近黑（`#05070D`）+ `#0E1223` 卡。卡片 20–28pt 连续圆角、1px 语义描边、极轻投影。
- **强调色**：仅用于主行动（刷新/执行/主按钮）、选中态、异常警告的辅助。红不铺满整屏。
- **信息密度**：仪表盘 16 项车况用 2 列紧凑数据卡；控车 16 项用 2/3/4 列可变宽度磁贴。数字全部 `.monospacedDigit()` 防跳动。
- **状态不只靠颜色**：状态胶囊带图标 + 文案；异常卡片带 `exclamationmark.triangle.fill`；选中/在线同时有形状或文本标识。

## 2. Color Tokens

| Token | Light | Dark | 用途 |
|---|---|---|---|
| `brand.accent` | `#DC2626` | `#FF4D5E` | 主 CTA、选中、强调 |
| `brand.accentStrong` | `#B91C1C` | `#FF6B78` | 渐变尾色 |
| `brand.redSoft` | `#FEE2E2` | `#2D1218` | accent tint 底 |
| `brand.bg` | `#F3F6FB` | `#05070D` | 页面底 |
| `brand.surface` | `#FFFFFF` | `#0E1223` | 卡片/磁贴 |
| `brand.surface2` | `#F8FAFC` | `#141B30` | 输入框/次级块 |
| `brand.stroke` | `#E2E8F0` | `#25304A` | 1px 描边/分隔 |
| `brand.strokeStrong` | `#CBD5E1` | `#334155` | 次级按钮边 |
| `brand.text` | `#0F172A` | `#F8FAFC` | 主文字（对比度 ≥ 15:1） |
| `brand.secondary` | `#475569` | `#C7D2E5` | 次级文字（≥ 7:1） |
| `brand.tertiary` | `#64748B` | `#93A4BF` | 辅助元信息（≥ 4.5:1 on card） |
| `brand.green` / `okBg` | `#15803D` / `#DCFCE7` | `#4ADE80` / `#0F2A1D` | 正常/在线/成功 |
| `brand.orange` / `warnBg` | `#B45309` / `#FEF3C7` | `#FBBF24` / `#2B2110` | 异常/提醒 |
| `brand.blue` | `#1D4ED8` | `#60A5FA` | 空调/信息 |
| `brand.purple` | `#6D28D9` | `#C4B5FD` | 车窗/天窗 |
| heroTop / heroBottom | `#16233A` → `#050810` | 同左（固定） | 驾驶舱 hero |
| heroText / heroMuted | `#FFFFFF` / `#A9B8CE` | 同左 | hero 文字 |

**对比度**：主文字/次级文字在两种模式均 ≥ 4.5:1；状态色文字配同色系低透明底，不用浅灰配灰。颜色反转不是简单 invert，深色使用提亮、降饱和变体。

## 3. Typography Scale

| 角色 | SwiftUI | 用途 |
|---|---|---|
| Display | `.system(size: 28–30, weight: .bold/.heavy, design: .rounded)` | 页面主标题、车名、账号名 |
| Title | `.system(size: 17, weight: .bold)` | 区块标题 |
| Tile Title | `.system(size: 15, weight: .semibold)` | 控车磁贴、状态值 |
| Body | `.system(size: 14–16)` | 正文、输入框（≥16 避免缩放） |
| Meta | `.system(size: 11.5–12.5)` | 更新时间、VIN、辅助说明 |
| Eyebrow | `.system(size: 10.5, weight: .bold).tracking(1.2–2.2)` | 英文小标 |
| Metric | `.system(size: 24–28, weight: .bold, design: .rounded).monospacedDigit()` | 续航、油量、里程 |

中文全部使用系统字体，支持 Dynamic Type；行数限制只用于单行数值/标题并加 `minimumScaleFactor`。

## 4. Spacing / Radius / Motion

- 间距节律：4 / 8 / 10 / 14 / 16 / 22 / 28pt；页面左右 16pt（登录 20pt），卡片内 14–18pt。
- 圆角：磁贴/输入/分段 14–20pt；信息卡 20pt；Hero/账号 28pt；胶囊 999。
- 触控区：按钮/磁贴/分段/图标按钮最小 44pt；编辑模式下宽度选择为 36pt 高可视胶囊 + 间距 8pt。
- 按压反馈：`scaleEffect(0.975–0.985)` + `opacity(0.82–0.84)`，120ms easeOut；不改变布局 bounds。
- 动画：状态切换/Toast 200ms easeOut；不做无限装饰动画，不依赖动画传达唯一信息。

## 5. 组件规格

- **Cockpit Hero**：28pt 圆角，深蓝黑渐变，右上 accent 径向光晕；车名 27pt 圆角粗体；在线状态为绿点 + 文案；续航/油量为 `MetricBlock`，总里程作为次级数据；底部一行车端时间 + 地址/VIN。
- **StatusChip**：图标 + 文案 + 胶囊；正常=绿底绿字，异常=橙底橙字，未知=中性；始终带 `accessibilityElement(children: .combine)`。
- **Segmented Control**：4pt 内边距 + 16pt 圆角容器；选中项提升为 surface 底并加轻投影，≥44pt 高。
- **Control Tile**：IconBadge 42pt（4 列时 34）+ 单行动作名；空调在 2 列宽时内嵌 `- / 温度 / +`；按压 0.975 缩放；busy 时 0.62 透明 + ProgressView；编辑时选中红描边 + 勾选图标。
- **Stat Tile**：36pt IconBadge + 标签 + 数值；异常用橙色图标/数值/描边 + 警示三角；最小高 78pt。
- **Location Card**：图标徽章 + 标题/元信息 + 「导航」胶囊按钮 + 地址两行。
- **RowLink**：34pt IconBadge + 15pt 标题 + 可选角标/值 + chevron；最小高 50pt；卡片内分隔用 1px 描边。
- **Toast**：深色胶囊 + `checkmark.circle.fill` + 文案，底部安全区上方 18pt，最多 3 行。
- **Button**：Primary = accent 底白字 50pt 高圆角 14；Secondary = surface2 + 1px stroke；按压 0.985/0.82。

## 6. 页面应用

| 页面 | 关键改动 |
|---|---|
| 登录 | 品牌渐变徽标 + 英文 eyebrow + 标题；通道切换改分段控件；输入/卡片改 24pt 圆角；分隔线夹扫码提示；二维码卡统一新表面与投影。 |
| 控车 | 自定义大标题头 + 圆形刷新按钮；深色 Cockpit Hero（车名/在线/车图/续航/油量/时间/VIN）；状态胶囊行；分段 Tab；磁贴新视觉；编辑模式改为「点选磁贴 → 顶部编辑栏调 2/3/4 列与左右顺序」，避免小目标；确认弹窗、Toast。 |
| 仪表盘 | 深色遥测 Hero（续航/油量/总里程 + 车图）；16 项车况 2 列数据卡（图标徽章、异常警示三角）；位置卡带导航胶囊。 |
| 我的 | 深色账号 Hero（头像白环、英文 eyebrow、车辆数）；消息中心/车辆数据/设置三张 20pt 圆角卡；行图标统一 34pt 徽章。 |
| 数字钥匙 / 消息 / 车辆数据 | 统一 AppBackground、语义色与卡片投影；保留功能与文案。 |

## 7. Pre-Delivery Checklist（本工程范围）

- [x] 使用了明确的 domain 检索；未采用跑偏的 Hero-Centric 落地页结果。
- [x] 无 emoji 图标；统一 SF Symbols，图标徽章尺寸 token 化。
- [x] 所有主按钮/分段/磁贴 ≥44pt 高；编辑选择为 36pt 高 + 8pt 间距（辅助设置，主操作仍为 44pt）。
- [x] 按压反馈 <150ms，不改变布局；无无限装饰动画。
- [x] 浅/深双模式 token 化；主/次文字对比度 ≥4.5:1；状态同时用图标+文字。
- [x] 安全区：隐藏导航栏页面由 ScrollView 自动避让状态栏；底部滚动内容留 28pt，Toast 位于底部安全区上方。
- [x] 数字使用 monospacedDigit；长 VIN/地址有 lineLimit + minimumScaleFactor。
- [x] 保留 loading（ProgressView）、禁用（opacity/disabled）与错误状态。
- [ ] 真机 375pt 小屏与 Dynamic Type 最大号需在安装后目视复核；iPad/横屏不作为本包目标（TARGETED_DEVICE_FAMILY=1，竖屏）。
- [ ] VoiceOver 实机朗读顺序与 reduced-motion 需在真机复核（已加组合标签与 120ms 轻反馈）。
