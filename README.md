# <img src="MiniCalendar/Resources/Assets.xcassets/AppIcon.appiconset/icon_128x128.png" width="48" align="center" alt=""> 橘猫日历（MiniCalendar）

在 Mac 菜单栏点一下日期，查看农历、节气和放假调休安排。

**[下载橘猫日历 v1.7.0（DMG）](https://github.com/xmzx000/MiniCalendar/releases/download/v1.7.0/MiniCalendar-1.7.0-Universal.dmg)** · [备用下载（ZIP）](https://github.com/xmzx000/MiniCalendar/releases/download/v1.7.0/MiniCalendar-1.7.0-Universal.zip) · [版本说明](https://github.com/xmzx000/MiniCalendar/releases/tag/v1.7.0)

支持 macOS 12 及以上版本，Intel 和 Apple 芯片的 Mac 共用同一安装包。

<p align="center">
  <a href="docs/screenshots/paper-light.png"><img src="docs/screenshots/paper-light.png" width="46%" alt="浅色纸感主题，2027 年 2 月春节假期与补班标记"></a>
  &nbsp;
  <a href="docs/screenshots/graphite-dark.png"><img src="docs/screenshots/graphite-dark.png" width="46%" alt="深色石墨主题，2027 年 10 月国庆假期和当日宜忌"></a>
</p>

<p align="center">浅色纸感 · 2027 年春节　｜　深色石墨 · 2027 年国庆节</p>

## 安装与使用

双击 DMG，将左侧的日历图标拖到右侧的「应用程序」文件夹。若下载的是 ZIP，解压后将 `MiniCalendar.app` 拖入「应用程序」。

从「应用程序」打开橘猫日历。**点击菜单栏日期**打开月历，**右键点击日期**设置主题、提醒和每周起始日。

> v1.7.0 使用本地临时签名，未经 Apple 公证。首次打开时，macOS 可能提示无法验证开发者。

## 常用功能

- **浏览月历**　切换月份，一键回到今天。每周可从周日或周一开始。
- **查看农历**　选中日期，查看农历、节气、传统节日和当日宜忌。
- **放假与补班**　月历用「休」「班」标记放假和补班日。选中假期中的任意一天，即可看到起止日期和总天数。
- **直达假期**　在「假期」菜单中选择春节、国庆节等假期，即可跳到放假第一天。
- **设置提醒**　右键选择「节假日提醒」，可分别开启放假和补班提醒。开启后，默认在前一天 20:00 静默通知，点击通知即可查看对应日期。

## 外观主题

默认使用「纸感」主题，外观跟随系统。右键打开「主题风格」可更换配色，在「显示模式」中可固定为浅色或深色。两项设置都会自动保存。

| 主题 | 浅色 | 深色 |
| --- | --- | --- |
| 纸感 | 暖白纸面、陶土红 | 暖炭黑、赭橙 |
| 磨砂玻璃 | 冰白玻璃 | 烟灰玻璃 |
| 极简纯色 | 纯白、蓝色 | 近黑、柔和蓝 |
| 石墨 | 浅灰、灰蓝 | 深灰、冰蓝 |

## Token 用量

此功能默认关闭。右键勾选「显示 Token 用量」后，月历下方会显示已安装工具的用量。安装多个工具时，可在同一张卡片中切换。

| 工具 | 可以查看的用量 |
| --- | --- |
| Codex 桌面版 | 账户剩余额度和今日 Token 用量。当天统计尚未返回时，显示本机估算值。 |
| Claude Code 命令行工具 | 根据本机记录估算今日 Token 用量。订阅额度请在 Claude Code 中运行 `/usage` 查看。 |
| Antigravity 桌面版（v1.7.0 起） | 打开并登录 Antigravity，点击卡片中的模型名称切换模型，查看剩余额度和预计重置时间。 |

无需填写 API Key。日历不保存对话正文，本机估算不含其他设备的用量。关闭后停止刷新并隐藏卡片。

## 应用更新

从 v1.7.0 起，日历默认每天检查一次新版，安装前会请你确认。右键菜单会显示当前版本和已发现的新版，也可以手动「检查应用更新…」或关闭「自动检查应用更新」。v1.6.4 及更早版本需先手动升级。

## 节假日数据

内置 **2026、2027 年中国大陆放假和调休安排**，离线也能查看。在「假期 → 数据来源」中可查阅国务院办公厅的年度通知。未收录的年份不标注放假和补班日。

日历会自动检查更新，也可以右键选择「放假与调休数据 → 检查数据更新…」。新数据通过签名校验后即可使用，无需重新安装应用。

## 开发与致谢

[源码构建与测试](docs/development.md) · [节假日数据维护](docs/holiday-data.md)

感谢 [Tyme4Swift](https://github.com/6tail/tyme4swift/tree/1.5.0) 提供离线黄历计算。每日宜忌仅供民俗参考。
