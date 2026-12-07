<div align="center">

# 主持计时 · MeetingHostTimer

**macOS 原生网络会议主持流程提示与倒计时悬浮窗**  
**Native macOS floating cue & countdown timer for online and hybrid meeting hosts**

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-0071E3?logo=apple&logoColor=white)
![Universal Binary](https://img.shields.io/badge/Arch-arm64%20%2B%20x86__64-059669)
![SwiftUI](https://img.shields.io/badge/SwiftUI-Native-F05138?logo=swift&logoColor=white)
![Bilingual](https://img.shields.io/badge/UI-中文%20%2F%20English-8B5CF6)
![Release](https://img.shields.io/badge/Release-v2.2.0-6366F1)

[简体中文](#简体中文) · [English](#english) · [下载 v2.2.0 / Download](https://github.com/topbandmarketing/meeting-host-timer/releases/latest)

</div>

---

<a id="简体中文"></a>

## 简体中文

**主持计时**（`主持计时.app`）是一款轻量级的 macOS 原生**网络会议主持流程提示与倒计时悬浮窗**，适用于 **飞书、Zoom、腾讯会议、Microsoft Teams** 等线上及混合会议场景。让你在主持全程随时看到当前议程、倒计时、口播主持词与临场行动备忘，同时支持共享屏幕隐身，观众完全不可见。

<p align="center">
  <img src="docs/screenshots/hud-zh.png" alt="主持计时悬浮窗预览（中文）" width="900" />
</p>

### 核心功能

- **灵活的多阶段 / 单段流程控时**：每个环节支持单段倒计时或自定义拆分为多个子阶段（如汇报、问答、点评、换场等）；顶部进度条可点击跳转，到点分阶段响铃与边框高亮提醒。
- **悬浮窗内直接编辑主持词与备忘**：
  - **主持词区**随环节与子阶段自动切换，点击即可临场改字，并按子阶段实时自动保存；
  - **备忘 / 行动项区**紧贴下方，随时记录待办、会议室号或临时调整，重启 App 后依然保留；
  - **一键调字号**（`A-` / `A+`，`10–22 pt`），直接放在主持词栏右上角。
- **多场次 Markdown 一键导入与无损导出**：
  - 支持从剪贴板或 `.md` / `.json` 文件一次导入单个或多个场次（按一级标题 `# 场次名称` 自动拆分），支持「覆盖同名场次」原地更新；
  - 编辑器左下角支持「导出 Markdown…」（导出全部场次 `.md`、当前场次 `.md` 或复制到剪贴板）；
  - 内置一键复制 **Agent 转换 Prompt**，将任意原始日程、表格或截图交给 AI 助手即可生成标准 Markdown 粘贴导入。
- **专为共享屏幕设计的悬浮窗控制**：
  - **录屏 / 共享屏幕隐身**（调用原生 `NSWindow.sharingType = .none`），在飞书、Zoom、腾讯会议、Teams 共享屏幕与录屏中均不可见；
  - **中英双语界面**：默认自动跟随 macOS 系统语言，也可在外观面板或编辑器左下角一键切换 `中文 / English`；
  - **液态玻璃悬浮窗**：支持 `15%–100%` 不透明度调节、4 套玻璃风格、折叠单行精简条、顶部左 / 中 / 右快捷停靠，以及 `1x / 5x / 10x` 倍速演练。

### 议程定制编辑器

<p align="center">
  <img src="docs/screenshots/editor-zh.png" alt="主持计时议程定制编辑器（中文）" width="900" />
</p>

### 快速开始

1. 前往 [Releases](https://github.com/topbandmarketing/meeting-host-timer/releases/latest) 下载 `主持计时_v2.2.0.zip`，解压后将 `主持计时.app` 拖入 `/Applications`。
2. **macOS 15+ 首次打开放行**：由于本应用为自签名（未走 Apple 付费公证），拖进 `/Applications` 后在终端运行一次即可放行：
   ```bash
   xattr -cr /Applications/主持计时.app && open /Applications/主持计时.app
   ```
3. **悬浮窗快捷操作**：
   - `⌃` — 折叠为单行精简条
   - `🎨` — 语言切换、外观风格、不透明度、录屏隐身与顶部停靠
   - `⚙` — 打开议程定制编辑器（管理场次与子阶段、导入与导出 Markdown）

### Markdown 日程格式

每个一级标题 `# 场次名称` 对应一个独立场次（多个场次可直接写在同一个 `.md` 文件里一次导入）：

```markdown
# 产品评审会 · 线上示例
> 09:30–10:30 · 4 环节 · 汇报 + 问答
备忘录：开场前 1 分钟确认屏幕共享与麦克风正常。

| 时间 | 会场 | 环节 | 时长 / 阶段 | 主持词 |
| --- | --- | --- | --- | --- |
| 09:30 | 主会场 | 开场与议程同步 | 5m | 各位好，欢迎参加今天的线上评审会，下面先过一遍议程。 |
| 09:35 | 主会场 | 议题 1：核心方案演示 | 汇报 10m + 问答 10m | 汇报：请先给核心结论再展开细节。<br>问答：欢迎各位开麦或举手提问。 |
| 09:55 | 主会场 | 议题 2：里程碑与风险对齐 | 汇报 10m + 讨论 10m | 汇报：请重点说明关键依赖与时间节点。 |
| 10:15 | 主会场 | 行动项确认与总结 | 15m | 最后一起复核结论与责任人，会后纪要同步群里。 |
```

### CLI 与自动化接口

本地数据目录：`~/Library/Application Support/MeetingHostTimer/`（`state.json`、`sessions.json`、`notes.json`、`command.json`）。

```bash
MHT="./bin/mht"
$MHT launch
$MHT status
$MHT switch "团队周会"
$MHT start 1 --speed 5       # 从第 1 环节开始 5x 演练
$MHT stealth on              # 开启录屏 / 共享屏幕隐身
$MHT dock center             # 悬浮窗顶部居中停靠
```

### 从源码编译打包

需要 macOS 13+ 与 Xcode Command Line Tools（`swiftc`）：

```bash
./scripts/build_app.sh
```

---

<a id="english"></a>

## English

**MeetingHostTimer** (`主持计时.app`) is a lightweight native macOS floating HUD designed for hosts running online or hybrid meetings on **Zoom, Microsoft Teams, Feishu/Lark, and Tencent Meeting**. Keep your agenda, stage countdowns, spoken host scripts, and live action notes always in view — while staying completely invisible during screen sharing.

<p align="center">
  <img src="docs/screenshots/hud-en.png" alt="MeetingHostTimer Floating HUD (English)" width="900" />
</p>

### Key Features

- **Flexible Multi-Stage & Single-Stage Timing**: Set any agenda item as a single countdown or split it into custom sub-phases (e.g., presentation, Q&A, review, transition). Click any stage on the progress bar to jump, with audio alerts and border highlights at every cue.
- **Live Editable Host Scripts & Action Notes**:
  - **Host Scripts** switch automatically as you move through items and sub-phases; click inside the HUD to edit on the fly, with instant auto-save per sub-phase.
  - **Action Notes** sit right below the script for live follow-ups, links, or adjustments, persisted across app restarts.
  - **Quick Font Sizing** (`A-` / `A+`, `10–22 pt`) directly in the HUD header.
- **Multi-Session Markdown Import & Round-Trip Export**:
  - Import one or multiple sessions at once from clipboard or `.md` / `.json` files (split automatically by `# Session Name` H1 headers), with an option to update matching sessions in place.
  - Export all sessions or the active session back to `.md` (or copy to clipboard) from the Agenda Editor.
  - Built-in one-click **Agent Conversion Prompt** to turn any spreadsheet, doc, or screenshot into import-ready Markdown using your preferred AI assistant.
- **Built for Screen Sharing**:
  - **Stealth Mode** (`NSWindow.sharingType = .none`) hides the HUD from Zoom, Teams, Feishu, Tencent Meeting, and screen recordings.
  - **Bilingual UI (English / Chinese)**: Automatically follows your macOS system language, or switch live between `English` and `中文` in the Appearance popover or Editor sidebar.
  - **Liquid Glass HUD**: Adjustable opacity (`15%–100%`), 4 glass themes, compact single-line bar, top left/center/right docking, and `1x / 5x / 10x` rehearsal mode.

### Agenda Editor

<p align="center">
  <img src="docs/screenshots/editor-en.png" alt="MeetingHostTimer Agenda Editor (English)" width="900" />
</p>

### Quick Start

1. Download `主持计时_v2.2.0.zip` from [Releases](https://github.com/topbandmarketing/meeting-host-timer/releases/latest), unzip, and drag `主持计时.app` into `/Applications`.
2. **First Launch on macOS 15+ (Ad-hoc Signed)**: Because this build is self-signed (not notarized with a paid Apple Developer ID), run once in Terminal after moving it to `/Applications`:
   ```bash
   xattr -cr /Applications/主持计时.app && open /Applications/主持计时.app
   ```
3. **HUD Controls**:
   - `⌃` — Collapse to a compact single-line bar
   - `🎨` — Language switcher, appearance, opacity, stealth mode, and top docking
   - `⚙` — Open the Agenda Editor (edit sessions/stages, import & export Markdown)

### Markdown Format

Each `# Session Name` starts an independent session (multiple sessions can be placed in a single `.md` file):

```markdown
# Product Review · Online Demo
> 09:30–10:30 · 4 items · Presentation + Q&A
Memo: Check screen sharing and mic 1 minute before start.

| Time | Room | Topic | Duration / Stages | Host Script |
| --- | --- | --- | --- | --- |
| 09:30 | Main | Opening & Agenda | 5m | Welcome everyone, let's walk through today's agenda. |
| 09:35 | Main | Topic 1: Solution Demo | Presentation 10m + Q&A 10m | Presentation: Start with the core conclusion.<br>Q&A: Open for questions and feedback. |
| 09:55 | Main | Topic 2: Milestones & Risks | Presentation 10m + Discussion 10m | Presentation: Focus on key dependencies and dates. |
| 10:15 | Main | Action Items & Wrap-up | 15m | Let's confirm owners and next steps before closing. |
```

### CLI & Automation

Local data directory: `~/Library/Application Support/MeetingHostTimer/` (`state.json`, `sessions.json`, `notes.json`, `command.json`).

```bash
MHT="./bin/mht"
$MHT launch
$MHT status
$MHT switch "Weekly Team Sync"
$MHT start 1 --speed 5       # 5x rehearsal from item 1
$MHT stealth on              # Hide HUD from screen share / recording
$MHT dock center             # Dock HUD to top center
```

### Build from Source

Requires macOS 13+ with Xcode Command Line Tools (`swiftc`):

```bash
./scripts/build_app.sh
```
