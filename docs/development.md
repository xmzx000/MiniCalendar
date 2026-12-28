# 橘猫日历开发指南

[返回首页](../README.md) · [放假数据维护](holiday-data.md)

以下命令均在仓库根目录运行。

## 构建与运行

项目使用 SwiftUI 和 AppKit。当前源码版本为 1.7.0（构建号 170）。应用图标的母版和导出说明见[图标资源](../DesignAssets/AppIcon/README.md)。图标上的“31”为固定图案，菜单栏图标显示当天日期。

用 Xcode 打开 `MiniCalendar.xcodeproj`，选择 MiniCalendar / My Mac 后运行。

Release 配置固定生成 Universal 2 通用包，包含 `arm64`（Apple 芯片）和 `x86_64`（Intel），两种架构的最低系统目标均为 macOS 12。系统自动选择对应架构原生运行，主题和功能使用同一套实现。Debug 仍可只构建开发机器所需的架构。

```sh
xcodebuild -project MiniCalendar.xcodeproj -scheme MiniCalendar \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath .build CODE_SIGN_IDENTITY=- build
open .build/Build/Products/Release/MiniCalendar.app
```

源码仓库包含 Xcode 工程、本地 Swift 依赖、图标母版、测试和公开的节假日签名数据。克隆后可直接按上面的命令构建，无需签名私钥。发布应用更新和节假日数据各自使用独立的签名密钥。

本机交付目录 `output/` 和编译产物由 Git 忽略。运行新版本前应从旧版菜单退出，避免出现两个图标。开发构建不包含 Apple 公证。

## 应用更新与签名

应用使用 [Sparkle 2.11.1](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.1)。默认每 24 小时检查一次，右键菜单可关闭或手动检查。后台检查失败不弹窗，安装前需用户确认。菜单显示当前版本和已发现的可用版本。v1.6.4 及以前的用户需先手动升级。

应用先读取 EdgeOne 的 `/updates/appcast.xml`，再从同站点的版本目录下载 ZIP。主源请求失败或清单验签失败时，改用 GitHub 最新正式 Release。下载失败后，只有备用清单中的版本、构建号、长度和签名都与已确认的包一致，才沿用本次确认。两个来源均需提供签名清单和签名 ZIP。未发布清单时无法在线检查。

应用和节假日数据共用 [DistributionHost.root](../MiniCalendar/Services/DistributionHost.swift)。正式使用前建议在现有 Pages 项目绑定自有域名，确认节假日和更新路径均可访问，再修改此处的 HTTPS 根地址并重新构建。已装版本仍使用原地址。平台域名受[访问区域和预览链接时效](https://edgeone.ai/zh/document/160427672892563456)限制。

使用 `CODE_SIGN_IDENTITY=-` 时，本机临时签名没有 Team ID。仅此配置通过 `Config/AdHoc.entitlements` 放宽库验证以加载 Sparkle。公开分发建议使用 Developer ID Application 为应用和嵌入框架签名并完成 Apple 公证。Sparkle 签名只用于更新校验。

1. 在 `MiniCalendar/Info.plist` 中递增版本号和构建号，按上文构建 Release。
2. 使用 [Sparkle 官方发行包](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.1) 中的工具，将 `SPARKLE_BIN` 设为解压后的 `bin` 绝对路径。执行 `bash scripts/package_update.sh`。工具从本机钥匙串使用账户 `MiniCalendar-xmzx000` 的密钥，核对应用公钥、签名与双架构，生成并验证 ZIP 和清单。脚本不会发布文件。
3. 运行 `bash test_app_update.sh output/updates/对应目录/appcast.xml`，在回环地址验证版本判断、401、损坏清单、双源离线、下载回退和备用 ZIP 签名。测试程序不执行安装。
4. 发布时把同一次生成的 ZIP 和 `appcast.xml` 一并添加到对应的 `v版本号` GitHub Release，再设为最新正式版。签名后不得修改文件或重新压缩 ZIP。
5. 将同一输出目录内的 `edgeone/` 内容合并到已有 Pages 数据仓库根目录，保留节假日文件、旧版本包和已有站点配置。可将手动安装用的 DMG 放入同一版本目录。`edgeone.json` 将清单边缘缓存设为 5 分钟，`/updates/v*` 下的版本文件设为 30 天。已发布的版本路径不能复用。发布后核对两处的清单和 ZIP 字节一致。

签名私钥需由维护者单独安全备份，不能提交到仓库。其他人编译和接收更新不需要私钥。独立发行的分支应更换更新地址、签名账户、公钥和应用标识。

## 项目结构

- `AppDelegate.swift`：菜单栏、面板生命周期、外观菜单、自启动。
- `Views/`：月历、日期格、详情、玻璃背景、Codex / Claude Code / Antigravity 用量卡片。
- `Services/`：日历生成、农历、节气、节假日、Codex 接口，Antigravity 本机额度查询，以及 Codex / Claude Code 本机统计。
- `Models/`：月历、单日与用量数据。
- `Utilities/`：外观选项、颜色和日期工具。
- `project.yml`：XcodeGen 项目描述；已有 Xcode 工程可直接使用。

## 日期与界面

- 基础日期始终使用公历，日期、今日标记和菜单栏图标跟随系统时区；运行中切换时区或睡眠唤醒后刷新。农历和节气映射到当前系统时区的日期，节假日按本地公历日期匹配。
- 固定日期格式使用公历和 `en_US_POSIX`，日期格式化器缓存复用并在时区变化后更新。底部显示“第 N 周”，悬停说明 ISO 8601 规则（周一开始，首周至少四天），独立于月历起始日选项。
- 日历和宜忌详情在显示前设置中性初始焦点，避免打开动画中闪出蓝框及关闭详情后自动聚焦“假期”；Tab / Shift+Tab 仍可进入控件，键盘导航保留焦点提示。
- 原生背景模糊、冰白 / 烟灰渐变与细边框组成的磨砂玻璃面板；系统启用“减少透明度”时改用不透明背景。
- 纸感主题使用米白 / 暖炭黑背景、陶土 / 赭橙强调与灰绿进度条，附静态极细纸纹；极简纯色和石墨使用不透明底色。除磨砂玻璃主题外，其他主题均不模糊或透出桌面壁纸。

所有主题均保留相同的日历和用量布局。主题与显示模式独立持久化；“跟随系统”模式下，根据当前系统外观自动选用同一主题的浅深色配色。主题实现集中在 `Utilities/CalendarTheme.swift`，视图通过环境读取配色，切换时不重置日期选择。

## 验证

黄历依赖以本地 Swift Package 随源码保存，构建无需下载黄历库，黄历查询不联网、不需要 API Key。Codex 只查询统计，Claude Code 只读取本机用量记录。

```sh
bash test_calendar.sh
bash test_usage.sh
bash test_notifications.sh
bash test_holiday_updates.sh
```

日历验证覆盖公历与固定格式、闰年、跨年、夏令时、进程内时区切换、ISO 周数，以及周日/周一两种网格的对齐和日期连续性。

同一脚本也运行黄历验证：上游公开样例、空列表与无数据、三个时区、春节/闰月/节气交界、支持范围、366 天连续查询和缓存并发。在公历和佛历系统设置下各执行一次。上游库可单独验证：`swift test --package-path Vendor/Tyme4Swift --scratch-path .build/tyme-tests`。

放假验证独立依据官方通知核对 2026 全年 365 天（33 个放假日、6 个补班日），覆盖三个时区、两种每周起始日、跨年网格、节日与假期区分、未收录年份，以及缺失、损坏、冲突的年度文件。日历测试会把与应用相同的年度资源复制进测试运行目录。

用量验证覆盖 Codex 额度选择、空值与零值、跨日、重复事件、计数重置、分支继承、归档去重及接口分片、并发、错误、超时、进程退出；Claude Code 验证日期边界、请求去重、缓存 Token 和损坏记录。`Tests/VisualQA.swift` 还验证开关默认关闭、持久化状态、单来源、双来源及三来源布局与面板高度；`Tests/CalendarVisualQA.swift` 验证每周起始日菜单、保存的选项和浅色/深色月历；两者均不属于应用构建目标。

`Tests/HuangLiVisualQA.swift` 验证完整宜忌、空列表、无数据及各主题的详情展示，并实际触发详情按钮。

`Tests/HolidayVisualQA.swift` 验证各主题下的已收录/未收录月历、今日与休/班并存、真实假期菜单内容与跳转，以及跨年、切换放假/补班/普通日期时弹窗高度的自动调整；不属于应用构建目标。

通知测试使用可注入的通知中心替身，不弹系统授权框、不发送真实通知。覆盖授权/拒绝、重复启动去重、修改时间替换、旧通知撤销、关闭与异步操作竞争、测试通知、数据范围、时区/夏令时、固定公历触发器、失败降级和通知点击路由。`Tests/HolidayNotificationVisualQA.swift` 验证原生设置菜单与通知日期的日历展示。

`Tests/PopoverFocusQA.swift` 在原生父子弹窗中持续采样动画期间的焦点，验证点击父弹窗空白处关闭详情后的焦点恢复、浅深色下重复打开，以及 Tab / Shift+Tab 导航。

## 节假日通知

- 首次默认关闭。右键菜单 → **节假日提醒 → 启用节假日提醒**，按 macOS 提示允许通知。权限拒绝后不会反复请求，可通过菜单打开系统通知设置，在 MiniCalendar 下允许通知。
- 每段假期只在开始前一天提醒一次；每个调休补班日在前一天提醒，不对普通周末或整个假期逐日提醒。默认 20:00、无声；可分别开关放假/补班，选择 09:00、18:00、20:00，并开启声音。
- 提醒菜单保留开关、单条状态、提醒类型、时间和声音；测试通知、重新检查、下一条提醒和数据说明收在“更多”中。系统拒绝通知时，直接显示系统设置入口。
- **更多 → 发送测试通知（3 秒后）**只在已开启且系统允许通知时可用；“已提交”表示系统接受了请求，不等同于横幅已经显示。横幅、声音、专注模式和系统休眠均可能影响实际呈现或送达时间，本功能不是精确闹钟。
- 使用 Apple `UserNotifications` 本地排期，无服务器、推送令牌、API Key 或日程访问权限。系统已接受的通知可在日历应用退出后继续处理；不需要为通知开启应用的“开机启动”。参见 [Apple 本地通知文档](https://developer.apple.com/documentation/usernotifications/scheduling-a-notification-locally-from-your-app)。
- 按系统当前时区设置明确的公历触发时间；在启动、唤醒、跨日、时区变化、回到应用或“重新检查提醒”时同步。应用完全退出期间若切换时区，请重新打开应用校正排期。不补发开启功能前已错过的提醒时间。
- 仅从已经核验的年度放假文件生成提醒；当前收录 2026、2027 年。应用通过签名数据包获取新年度安排。只保留最近 60 条未来提醒，运行时滚动补充；默认 2026 全年共 7 条放假提醒、6 条补班提醒。
- 使用稳定标识对比系统队列，重启不重复添加；调整时间/类型或更新年度数据时替换、撤销旧请求。关闭提醒会移除本功能的待发送及已送达通知，不清除其他类型的应用通知。设置和排期在主线程串行协调，晚到的旧请求也会清理。
- 点击通知打开所提醒的放假开始日或补班日；仅打开日历，不创建或修改任何日程。

## Token 用量口径

总开关默认关闭。关闭时不刷新用量，也不占用日历空间；重新打开应用后沿用上次选择。

### Codex

通过已安装 Codex 的官方 app-server 协议查询，不需要在日历内填写 API Key，也不读取登录密钥。

- **额度剩余**：读取 `account/rateLimits/read` 的主 `codex` 额度，显示 `100 − usedPercent`；根据接口显示周额度、5 小时额度等实际周期，不把独立模型额度冒充主额度。悬停可查看重置时间。
- **今日 Token**：优先使用 `account/usage/read` 中与当前本地日期标签匹配的官方日统计。日统计的分桶时区由服务端决定，可能延迟，并不保证是本地零点起算。
- **本机估算**：官方尚无当天数据时，按系统时区，从本机 `.codex/sessions` 和 `archived_sessions` 的 Token 计数增量估算。尊重 `CODEX_HOME`，处理跨日、重复计数和已归档会话；不包括其他设备、云端或尚未写入日志的消耗。不会存储对话内容。
- 剩余百分比是账户配额，不是模型上下文容量，也不能直接换算成剩余 Token 数量。
- 缺失数据显示 `—`，不伪造为 0 或 100%；缺少登录、网络或接口支持时明确提示。
- 打开面板时刷新，面板可见时每分钟刷新，也支持点击卡片右上角手动刷新。只查询统计，不创建任务、不调用模型、不兑换额度。
- 支持标准 Codex 桌面版，以及应用标识为 `com.openai.codex` 的 ChatGPT 命名版本。经典 ChatGPT 单独安装、仅安装 CLI 或 VS Code 扩展不触发显示。

接口依据：[OpenAI App Server 文档](https://learn.chatgpt.com/docs/app-server)。接口会随 Codex 版本变化；旧版不支持时可显示本机估算，主额度保持不可用状态。

### Claude Code

- 检测本机 Claude Code 命令行程序；只安装 Claude 桌面版不会触发 Claude Code 用量显示。
- **今日 Token**：按系统时区，从本机 `~/.claude/projects`（或 `CLAUDE_CONFIG_DIR`）的 JSONL 记录汇总输入、输出、缓存写入和缓存读取 Token。按请求去重，不解析、保存或显示对话正文，也不读取登录凭据。
- 该数值只是本机估算，不包含其他设备，记录也可能延迟。缺少当天有效记录时显示 `—`，不把缺失数据当成 0。
- **计划额度**：Claude Code 当前通过交互命令 `/usage` 展示订阅计划用量，但没有供本应用安全静默调用的公开额度接口，因此卡片不伪造剩余百分比，并提示在 Claude Code 内运行 `/usage` 查看。刷新卡片不会启动 Claude 会话或消耗 Token。

接口与口径依据：[Claude Code 成本与用量文档](https://code.claude.com/docs/en/costs)、[Claude Code 状态栏文档](https://code.claude.com/docs/en/statusline)。

### Antigravity

已验证 macOS 桌面版 2.43.1（`com.google.antigravity`）。仅在开启用量功能后查询。应用通过 `~/.gemini/antigravity/daemon/hub_*.json` 匹配当前用户的运行实例，核对进程路径后向本机回环地址发送 `GetUserStatus` 请求，禁止重定向。连接令牌仅在内存中使用，不记录状态响应、凭据或个人信息。日历不启动 Antigravity，不读取对话数据库。

卡片使用 `clientModelConfigs[].quotaInfo` 中的剩余比例和重置时间。同一模型的不同推理档位仅在两项数据均相同时合并。该本地接口可能随桌面版变化，缺失数据时不推算用量或今日 Token。工具与模型选择保存在本机。

## 黄历来源与规则

- 来源：[Tyme4Swift 1.5.0](https://github.com/6tail/tyme4swift/tree/1.5.0)，固定提交 `97f6ab433571a3fc7221f07b0857b71dd819316a`。未修改的源码及上游测试位于 `Vendor/Tyme4Swift`，文件 SHA-256 和下载信息记录在 `UPSTREAM.json`。
- 按日历选中的公历年月日查询，调用 Tyme 的干支日每日宜忌（与其农历日宜忌接口一致）。使用库的节令换月规则，不将选中的本地日期再次按 UTC 转换，不提供时辰宜忌。
- 当前应用明确支持 1900–2100 年；超出范围或计算失败显示“暂无数据”，不会生成替代文案。来源返回空列表时显示“无列出事项”，与查询失败区分。
- 保留来源内容和顺序，不混合其他流派或供应商的数据。不同黄历版本可能存在差异，固定版本便于复核，不保证与某一本通胜完全一致。
- 唯一查询入口为 `HuangLiService`，按需计算并缓存最近 256 个日期；月历重绘不再预先生成整月黄历。
- MIT 许可证保留于依赖目录和应用内的 `ThirdPartyNotices.txt`。升级依赖时需同时更新来源标识、校验信息和许可证副本，并重新运行上游测试及应用测试，不自动追踪仓库主分支。

## 现有数据限制

放假调休仅显示已收录的官方年度安排，目前为 2026、2027 年。农历使用系统中国历法，月历中的节气使用原有近似天文计算；黄历的内部节令计算由 Tyme 独立负责。宜忌属于传统民俗，不能作为重要决策的可靠依据。macOS 12 的旧自启动实现尚未完善。
