<div align="center">

# 主持计时 · MeetingHostTimer

**macOS 原生网络会议主持流程提示与倒计时悬浮窗**  
**Native macOS floating cue & countdown timer for online and hybrid meeting hosts**

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-0071E3?logo=apple&logoColor=white)
![Universal Binary](https://img.shields.io/badge/Arch-arm64%20%2B%20x86__64-059669)
![SwiftUI](https://img.shields.io/badge/SwiftUI-Native-F05138?logo=swift&logoColor=white)
![Bilingual](https://img.shields.io/badge/UI-中文%20%2F%20English-8B5CF6)
[![Release](https://img.shields.io/github/v/release/topbandmarketing/meeting-host-timer?color=6366F1&label=Release)](https://github.com/topbandmarketing/meeting-host-timer/releases/latest)

[简体中文](#简体中文) · [English](#english) · [下载 v2.3.0 / Download](https://github.com/topbandmarketing/meeting-host-timer/releases/latest)

</div>

---

<a id="简体中文"></a>

## 简体中文

**主持计时**（`主持计时.app`）是一款轻量级的 macOS 原生**网络会议主持流程提示与倒计时悬浮窗**，适用于 **飞书、Zoom、腾讯会议、Microsoft Teams** 等线上及混合会议场景。让你在主持全程随时看到当前议程、倒计时、口播主持词与临场行动备忘，同时支持共享屏幕隐身，观众完全不可见。

<p align="center">
  <img src="docs/screenshots/hud-zh.png" alt="主持计时悬浮窗预览（中文）" width="900" />
</p>

### 核心功能

- **清晰的四层结构（`会议 → 会议场次 → 环节 → 子环节`）**：左侧会议栏支持一键收起/展开，顶部面包屑随时切换或新建会议与场次，通用「参与人」字段适配各类会议场景。
- **不打断计时的环节预览 + 一键返回**：在大编辑器点击任意环节，悬浮窗即时预览该环节主持词与备忘，同时顶部倒计时继续精准走秒不受影响；点击「返回当前」一键回到正在计时的环节。
- **悬浮窗与编辑器双向「确认同步」+ 可拖动/折叠分栏**：
  - **主持词区**与**本环节备忘 / 行动项区**按环节与子阶段 1:1 对应，支持长文本自由滚动，修改后点击「确认同步」即可双向生效；
  - 悬浮窗内主持词与备忘录之间支持**上下拖动调节高度**（双击还原）以及**各自一键折叠/展开**，并支持 `A-` / `A+`（`10–22 pt`）即时调字号。
- **四层 Markdown 一键导入与无损导出**：
  - 支持 `# 会议名称` + `## 场次名称` 四层格式（同时兼容旧版 `# 场次名称`）及可选 `备忘` 列，一次导入多个场次并归到同一会议下；
  - 内置一键复制最新版 **Agent 转换 Prompt**，将任意原始日程、Excel 或截图交给 AI 助手即可生成标准 Markdown 粘贴导入。
- **专为共享屏幕设计的悬浮窗控制**：
  - **录屏 / 共享屏幕隐身**（`NSWindow.sharingType = .none`），在飞书、Zoom、腾讯会议、Teams 共享屏幕与录屏中均不可见；
  - **中英双语界面**：默认跟随 macOS 系统语言，支持一键切换 `中文 / English`；
  - **液态玻璃悬浮窗**：`15%–100%` 不透明度调节、4 套玻璃风格、折叠单行精简条、顶部左 / 中 / 右停靠，以及 `1x / 5x / 10x` 倍速演练。

### 议程定制编辑器

<p align="center">
  <img src="docs/screenshots/editor-zh.png" alt="主持计时议程定制编辑器（中文）" width="900" />
</p>

### 快速开始

1. 前往 [Releases](https://github.com/topbandmarketing/meeting-host-timer/releases/latest) 下载 `主持计时_v2.3.0.zip`，解压后将 `主持计时.app` 拖入 `/Applications`。
2. **macOS 15+ 首次打开放行**：由于本应用为自签名（未走 Apple 付费公证），拖进 `/Applications` 后在终端运行一次即可放行：
   ```bash
   xattr -cr /Applications/主持计时.app && open /Applications/主持计时.app
   ```
3. **悬浮窗快捷操作**：
   - `⌃` — 折叠为单行精简条
   - `🎨` — 语言切换、外观风格、不透明度、录屏隐身与顶部停靠
   - `⚙` — 打开议程定制编辑器（管理会议、场次与子阶段，导入与导出 Markdown）

### Markdown 日程格式

使用 `# 会议名称` 与 `## 场次名称` 组织多场次日程（可直接写在同一个 `.md` 文件里一次导入，也向下兼容仅使用 `# 场次名称` 的格式）：

```markdown
# 产品评审会

## 上午场 · 线上示例
> 09:30–10:30 · 4 环节 · 汇报 + 点评
参与人：产品负责人、研发负责人、设计负责人
备忘录：开场前 1 分钟确认屏幕共享与麦克风正常。

| 时间 | 会场 | 环节 | 时长 / 阶段 | 主持词 | 备忘 |
| --- | --- | --- | --- | --- | --- |
| 09:30 | 主会场 | 开场与议程同步 | 5m | 各位好，欢迎参加今天的线上评审会，下面先过一遍议程。 | 确认投屏与录音开启 |
| 09:35 | 主会场 | 议题 1：核心方案演示 | 汇报 10m + 点评 10m | 汇报：请先给核心结论再展开细节。<br>点评：欢迎各位发表点评意见。 | 关注关键性能指标 |
| 09:55 | 主会场 | 议题 2：里程碑与风险对齐 | 汇报 10m + 点评 10m | 汇报：请重点说明关键依赖与时间节点。<br>点评：请确认责任人与截止时间。 | 明确风险负责人 |
| 10:15 | 主会场 | 行动项确认与总结 | 15m | 最后一起复核结论与责任人，会后纪要同步群里。 | 会后整理待办清单 |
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

- **4-Level Hierarchy (`Meeting → Session → Item → Stage`)**: Collapsible left meetings sidebar + top breadcrumb switcher to create or switch meetings & sessions cleanly, with a general-purpose `Participants` field.
- **Non-Interrupting Item Preview + Back to Live**: Click any item in the Agenda Editor to preview its host script and notes in the Floating HUD while the live countdown continues uninterrupted; click **Back to Live** anytime.
- **Explicit Confirm-Sync + Draggable & Collapsible HUD Split**:
  - **Host Scripts** and **Item Notes / Actions** map 1:1 to each item/stage with unlimited long-text scrolling and an explicit **Confirm Sync** action across HUD and Editor;
  - Drag the vertical split handle inside the HUD to resize Script vs. Notes (double-click to reset) or collapse/expand either pane independently, plus `A-` / `A+` (`10–22 pt`) quick font sizing.
- **4-Level Markdown Import & Round-Trip Export**:
  - Supports `# Meeting` + `## Session` hierarchy (backward-compatible with `# Session`) and an optional `Notes` column;
  - Built-in one-click **Agent Conversion Prompt** to turn any spreadsheet, doc, or screenshot into import-ready Markdown.
- **Built for Screen Sharing**:
  - **Stealth Mode** (`NSWindow.sharingType = .none`) hides the HUD from Zoom, Teams, Feishu, Tencent Meeting, and screen recordings;
  - **Bilingual UI (English / Chinese)** + **Liquid Glass HUD** (`15%–100%` opacity, 4 glass themes, compact single-line bar, top docking, and `1x / 5x / 10x` rehearsal mode).

### Agenda Editor

<p align="center">
  <img src="docs/screenshots/editor-en.png" alt="MeetingHostTimer Agenda Editor (English)" width="900" />
</p>

### Quick Start

1. Download `主持计时_v2.3.0.zip` from [Releases](https://github.com/topbandmarketing/meeting-host-timer/releases/latest), unzip, and drag `主持计时.app` into `/Applications`.
2. **First Launch on macOS 15+ (Ad-hoc Signed)**: Because this build is self-signed (not notarized with a paid Apple Developer ID), run once in Terminal after moving it to `/Applications`:
   ```bash
   xattr -cr /Applications/主持计时.app && open /Applications/主持计时.app
   ```
3. **HUD Controls**:
   - `⌃` — Collapse to a compact single-line bar
   - `🎨` — Language switcher, appearance, opacity, stealth mode, and top docking
   - `⚙` — Open the Agenda Editor (manage meetings/sessions/stages, import & export Markdown)

### Markdown Format

Use `# Meeting Name` and `## Session Name` to group multiple sessions under one meeting (also backward-compatible with `# Session Name` only):

```markdown
# Product Review

## Morning · Online Demo
> 09:30–10:30 · 4 items · Presentation + Q&A
Participants: Product Lead, Eng Lead, Design Lead
Memo: Check screen sharing and mic 1 minute before start.

| Time | Room | Topic | Duration / Stages | Host Script | Notes |
| --- | --- | --- | --- | --- | --- |
| 09:30 | Main | Opening & Agenda | 5m | Welcome everyone, let's walk through today's agenda. | Check slides & audio |
| 09:35 | Main | Topic 1: Solution Demo | Presentation 10m + Q&A 10m | Presentation: Start with the core conclusion.<br>Q&A: Open for questions and feedback. | Track key metrics |
| 09:55 | Main | Topic 2: Milestones & Risks | Presentation 10m + Discussion 10m | Presentation: Focus on key dependencies and dates. | Confirm risk owners |
| 10:15 | Main | Action Items & Wrap-up | 15m | Let's confirm owners and next steps before closing. | Share follow-up notes |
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
