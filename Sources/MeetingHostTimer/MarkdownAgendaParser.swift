import Foundation

enum MarkdownAgendaParser {
    struct ParseResult {
        let sessions: [MeetingSession]
        let warnings: [String]
        let importedGeneralNote: String?

        var session: MeetingSession {
            sessions[0]
        }
    }

    static let sampleMarkdownTemplate: String = """
    # 产品评审会

    ## 上午场 · 线上示例
    > 09:30–10:30 · 4 环节 · 汇报 + 点评
    参与人：产品负责人、研发负责人、设计负责人
    备忘录：开场前 1 分钟确认屏幕共享与麦克风正常。

    | 时间 | 会场 | 环节 | 时长 / 阶段 | 主持词 | 备忘 |
    | --- | --- | --- | --- | --- | --- |
    | 09:30 | 主会场 | 开场与议程同步 | 5m | 各位好，欢迎参加今天的线上评审会，请发言人按倒计时把控节奏。 | 确认投屏与录音开启 |
    | 09:35 | 主会场 | 议题 1：核心方案演示 | 汇报 10m + 点评 10m | 汇报：请先给核心结论再展开细节。<br>点评：进入 10 分钟互动点评时间。 | 关注关键性能指标 |
    | 09:55 | 主会场 | 议题 2：里程碑与风险对齐 | 汇报 10m + 点评 10m | 汇报：请重点说明关键依赖与时间节点。<br>点评：请确认责任人与截止时间。 | 明确风险负责人 |
    | 10:15 | 主会场 | 行动项确认与总结 | 15m | 最后一起复核结论与行动项，会后纪要同步群里。 | 会后整理待办清单 |
    """

    static let agentConversionPrompt: String = """
    请把我下面提供的会议日程/Excel/截图整理成「主持计时.app」可直接粘贴导入的标准 Markdown 日程表。

    输出要求（只输出一个 Markdown 代码块，不要多余解释）：
    1. 按「会议 → 会议场次 → 环节 → 子环节」四层组织：
       - 一级标题 `# 会议名称`（整场大议题/会议名称，如 `# 季度战略评审会`）
       - 二级标题 `## 场次名称`（如 `## 上午场`、`## 下午场`；多个场次放在同一个 Markdown 里，App 会自动归到同一会议下一次导入）
    2. 每个场次标题下方紧跟元数据行：
       - `> 副标题`（时间范围与场次概要）
       - 可选：`参与人：姓名1、姓名2、...`（若原日程无统一参与人名单则省略）
       - 可选：`备忘录：...`（放本场通用注意事项、会议号、投屏/转场提醒等）
    3. 紧接着输出 Markdown 表格，使用以下列：
       `| 时间 | 会场 | 环节 | 时长 / 阶段 | 主持词 | 备忘 |`
    4. 填写规则：
       - `时间`：24 小时制 `HH:MM`（如 `09:30`）
       - `会场`：填会议室名或 `主会场`
       - `环节`：该环节的题目名称（如 `开场`、`议题1：xxx`、`总结`）
       - `时长 / 阶段`：单段环节直接填总时长（如 `5m`、`15m`）；多子环节用 `+` 拼接（如 `汇报 10m + 点评 5m`），时长支持 `m`（分钟）或 `s`（秒）；无需把进场、离场单独拆成子环节
       - `主持词`：填该环节的主持词（支持换行用 `<br>`，请勿在内容中使用竖线 `|`）；若多个子环节需分别写不同口播词，按 `汇报：...<br>点评：...` 格式填写，没有则填 `-`
       - `备忘`：填本环节对应的具体参与人、弹性时间、空档/转场提醒或待办事项（没有则填 `-`），切到该环节时悬浮窗会自动显示

    以下是我的原始日程内容：
    （在此粘贴你的会议议程/文字/表格）
    """

    static func parse(_ rawText: String, autoExpandFiveStep: Bool = false) -> ParseResult? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Strip enclosing markdown code fences if an agent wrapped the output in ```markdown ... ```
        let cleaned = stripCodeFences(trimmed)

        // 1. Direct JSON passthrough
        if cleaned.hasPrefix("{") || cleaned.hasPrefix("[") {
            if let data = cleaned.data(using: .utf8) {
                if let single = try? JSONDecoder().decode(MeetingSession.self, from: data) {
                    var s = single
                    s.id = UUID()
                    return ParseResult(sessions: [s], warnings: [], importedGeneralNote: nil)
                }
                if let list = try? JSONDecoder().decode([MeetingSession].self, from: data), !list.isEmpty {
                    let mapped: [MeetingSession] = list.map { item in
                        var s = item
                        s.id = UUID()
                        return s
                    }
                    return ParseResult(sessions: mapped, warnings: [], importedGeneralNote: nil)
                }
            }
        }

        let allLines = cleaned.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }

        // Support both 4-level (`# Meeting` -> `## Session`) and legacy 3-level (`# Session`)
        let hasH2Sessions = allLines.contains { raw in
            let t = raw.trimmingCharacters(in: .whitespaces)
            return t.hasPrefix("## ") || (t.hasPrefix("##") && !t.hasPrefix("###") && t.count > 2)
        }

        var chunks: [(meetingName: String, lines: [String])] = []
        var currentMeetingName = ""
        var currentChunk: [String] = []
        var seenSplitHeading = false

        for rawLine in allLines {
            let trimmedLine = rawLine.trimmingCharacters(in: .whitespaces)
            let isH1 = trimmedLine.hasPrefix("# ") || (trimmedLine.hasPrefix("#") && !trimmedLine.hasPrefix("##") && trimmedLine.count > 1)
            let isH2 = trimmedLine.hasPrefix("## ") || (trimmedLine.hasPrefix("##") && !trimmedLine.hasPrefix("###") && trimmedLine.count > 2)

            if hasH2Sessions {
                if isH1 {
                    if seenSplitHeading && !currentChunk.isEmpty {
                        chunks.append((currentMeetingName, currentChunk))
                        currentChunk = []
                        seenSplitHeading = false
                    }
                    let title = String(trimmedLine.drop(while: { $0 == "#" || $0 == " " })).trimmingCharacters(in: .whitespaces)
                    if !title.isEmpty { currentMeetingName = title }
                    continue
                }
                if isH2 {
                    if seenSplitHeading && !currentChunk.isEmpty {
                        chunks.append((currentMeetingName, currentChunk))
                        currentChunk = []
                    }
                    seenSplitHeading = true
                }
                currentChunk.append(rawLine)
            } else {
                if isH1 {
                    if seenSplitHeading && !currentChunk.isEmpty {
                        chunks.append((currentMeetingName, currentChunk))
                        currentChunk = []
                    }
                    seenSplitHeading = true
                }
                currentChunk.append(rawLine)
            }
        }
        if !currentChunk.isEmpty {
            chunks.append((currentMeetingName, currentChunk))
        }

        var parsedSessions: [MeetingSession] = []
        var allWarnings: [String] = []
        var allNotes: [String] = []

        for chunk in chunks {
            if let single = parseSingleSession(lines: chunk.lines, defaultMeetingName: chunk.meetingName, autoExpandFiveStep: autoExpandFiveStep) {
                parsedSessions.append(single.session)
                allWarnings.append(contentsOf: single.warnings)
                if let note = single.note, !note.isEmpty, !allNotes.contains(note) {
                    allNotes.append(note)
                }
            }
        }

        guard !parsedSessions.isEmpty else { return nil }
        let joinedNote = allNotes.isEmpty ? nil : allNotes.joined(separator: "\n\n")
        return ParseResult(sessions: parsedSessions, warnings: allWarnings, importedGeneralNote: joinedNote)
    }

    private static func parseSingleSession(
        lines: [String],
        defaultMeetingName: String = "",
        autoExpandFiveStep: Bool
    ) -> (session: MeetingSession, warnings: [String], note: String?)? {
        var meetingName = defaultMeetingName
        var sessionName = "导入的会议场次"
        var subtitle = ""
        var reviewerTeam: [String] = []
        var importedNoteLines: [String] = []
        var warnings: [String] = []
        var items: [AgendaItem] = []

        var roomColorIndexMap: [String: Int] = [:]
        var nextRoomColorIdx = 0

        func resolveRoom(_ rawRoom: String) -> (name: String, short: String, hex: String) {
            let r = rawRoom.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = r.isEmpty ? "主会场" : r
            if roomColorIndexMap[key] == nil {
                roomColorIndexMap[key] = nextRoomColorIdx
                nextRoomColorIdx += 1
            }
            return RoomPreset.resolve(name: key, fallbackIndex: roomColorIndexMap[key] ?? 0)
        }

        // First pass: metadata lines
        var tableLines: [String] = []
        var bulletLines: [String] = []

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line == "---" || line == "***" { continue }

            if line.hasPrefix("#") && sessionName == "导入的会议场次" {
                let title = line.drop(while: { $0 == "#" || $0 == " " })
                if !title.isEmpty {
                    sessionName = String(title).trimmingCharacters(in: .whitespaces)
                }
                continue
            }

            if line.hasPrefix(">") && subtitle.isEmpty {
                subtitle = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
                continue
            }

            if let metaMeeting = extractMetadataValue(line, prefixes: ["会议", "会议名称", "所属会议", "Meeting"]) {
                if !metaMeeting.isEmpty { meetingName = metaMeeting }
                continue
            }

            if let metaReviewers = extractMetadataValue(line, prefixes: ["参与人", "参会人", "参会人员", "点评团队", "嘉宾名单", "评审团队", "嘉宾", "点评嘉宾", "Participants", "Attendees", "Guests", "Reviewers", "Speakers"]) {
                reviewerTeam = splitReviewers(metaReviewers)
                continue
            }

            if let metaNote = extractMetadataValue(line, prefixes: ["备忘录", "通用备忘", "主持备忘", "备注", "Memo", "Notes", "Note", "General Note"]) {
                if !metaNote.isEmpty && metaNote != "-" {
                    importedNoteLines.append(metaNote.replacingOccurrences(of: "<br>", with: "\n"))
                }
                continue
            }

            if let metaSub = extractMetadataValue(line, prefixes: ["副标题", "说明", "简介"]) {
                if subtitle.isEmpty { subtitle = metaSub }
                continue
            }

            if line.contains("|") {
                tableLines.append(line)
            } else if line.hasPrefix("-") || line.hasPrefix("*") || line.hasPrefix("•") || extractFirstClock(in: line) != nil {
                bulletLines.append(line)
            }
        }

        // Second pass: try Markdown table parsing
        if tableLines.count >= 2 {
            let parsedTableItems = parseMarkdownTable(
                tableLines,
                resolveRoom: resolveRoom,
                autoExpandFiveStep: autoExpandFiveStep,
                warnings: &warnings
            )
            items.append(contentsOf: parsedTableItems)
        }

        // Third pass: fallback to bullet/line parsing if no table items found
        if items.isEmpty && !bulletLines.isEmpty {
            let parsedBulletItems = parseBulletLines(
                bulletLines,
                resolveRoom: resolveRoom,
                autoExpandFiveStep: autoExpandFiveStep
            )
            items.append(contentsOf: parsedBulletItems)
        }

        guard !items.isEmpty else { return nil }

        if subtitle.isEmpty {
            let startStr = items.first?.formattedStartTime ?? ""
            let endStr = items.last?.formattedHardEndTime ?? ""
            let teamNote = reviewerTeam.isEmpty ? "" : " · 参与人\(reviewerTeam.count)人"
            subtitle = "\(startStr)–\(endStr) · \(items.count) 环节\(teamNote)"
        }

        let session = MeetingSession(
            meetingName: meetingName,
            name: sessionName,
            subtitle: subtitle,
            reviewerTeam: reviewerTeam,
            items: items
        )
        let joinedNote = importedNoteLines.isEmpty ? nil : importedNoteLines.joined(separator: "\n")
        return (session, warnings, joinedNote)
    }

    // MARK: - Markdown Table Parser

    private enum ColumnRole {
        case time, room, title, discuss, enter, report, review, exit, flex, duration, reviewers, hostScript, actionNote, unknown
    }

    private static func parseMarkdownTable(
        _ lines: [String],
        resolveRoom: (String) -> (name: String, short: String, hex: String),
        autoExpandFiveStep: Bool,
        warnings: inout [String]
    ) -> [AgendaItem] {
        var rows: [[String]] = []
        for line in lines {
            let cells = splitTableRow(line)
            if cells.isEmpty { continue }
            // Skip separator rows like | --- | :---: |
            if cells.allSatisfy({ $0.replacingOccurrences(of: "-", with: "").replacingOccurrences(of: ":", with: "").trimmingCharacters(in: .whitespaces).isEmpty }) {
                continue
            }
            rows.append(cells)
        }

        guard !rows.isEmpty else { return [] }

        // Detect whether row 0 is a header
        var roles: [ColumnRole] = []
        var dataStartIdx = 0

        if let firstRow = rows.first, extractFirstClock(in: firstRow.first ?? "") == nil {
            roles = firstRow.map(classifyHeader)
            dataStartIdx = 1
        } else {
            // Headerless table: assume [time, room, title, duration/phases...]
            roles = [.time, .room, .title, .duration, .reviewers]
            dataStartIdx = 0
        }

        var items: [AgendaItem] = []
        var lastEndMinutes = 9 * 60

        for rowIdx in dataStartIdx..<rows.count {
            let cells = rows[rowIdx]
            func cell(_ role: ColumnRole) -> String? {
                guard let idx = roles.firstIndex(of: role), idx < cells.count else { return nil }
                let val = cells[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                return val.isEmpty ? nil : val
            }

            let rawTime = cell(.time) ?? cells.first ?? ""
            let (startMin, rangeTotalSec) = parseTimeRange(rawTime)
            let plannedStart = startMin ?? lastEndMinutes

            let rawRoom = cell(.room) ?? (cells.count > 1 ? cells[1] : "主会场")
            let roomInfo = resolveRoom(rawRoom)

            let title = cell(.title) ?? (cells.count > 2 ? cells[2] : "环节 \(items.count + 1)")
            if title.isEmpty || title == "-" { continue }

            let itemReviewers = cell(.reviewers).map(splitReviewers) ?? []

            var phases: [SubPhase] = []

            // Check explicit 5-step columns
            let dSec = cell(.discuss).flatMap(parseDurationSeconds)
            let eSec = cell(.enter).flatMap(parseDurationSeconds)
            let rSec = cell(.report).flatMap(parseDurationSeconds)
            let revSec = cell(.review).flatMap(parseDurationSeconds)
            let exSec = cell(.exit).flatMap(parseDurationSeconds)
            let flSec = cell(.flex).flatMap(parseDurationSeconds)

            let hasExplicitPhaseCols = (dSec != nil || eSec != nil || rSec != nil || revSec != nil || exSec != nil || flSec != nil)

            if hasExplicitPhaseCols {
                if let s = dSec { phases.append(SubPhase(kind: .discuss, label: "讨论", durationSeconds: s, warningLeadSeconds: min(30, max(10, s / 3)))) }
                if let s = eSec { phases.append(SubPhase(kind: .enter,   label: "进场", durationSeconds: s, warningLeadSeconds: min(15, max(5, s / 3)))) }
                if let s = rSec {
                    let isSingleOnly = (dSec == nil && eSec == nil && revSec == nil && exSec == nil && flSec == nil)
                    phases.append(SubPhase(kind: isSingleOnly ? .single : .report, label: isSingleOnly ? titleShortLabel(title) : "汇报", durationSeconds: s, warningLeadSeconds: min(45, max(15, s / 4))))
                }
                if let s = revSec { phases.append(SubPhase(kind: .review, label: "点评", durationSeconds: s, warningLeadSeconds: min(60, max(15, s / 4)))) }
                if let s = exSec  { phases.append(SubPhase(kind: .exit,   label: "离场", durationSeconds: s, warningLeadSeconds: min(15, max(5, s / 3)))) }
                if let s = flSec  { phases.append(SubPhase(kind: .flex,   label: "弹性", durationSeconds: s, warningLeadSeconds: min(30, max(10, s / 3)))) }
            } else if let durText = cell(.duration) {
                phases = parsePhaseExpression(durText, fallbackTitle: title, autoExpandFiveStep: autoExpandFiveStep)
            } else if let totalSec = rangeTotalSec {
                phases = expandDuration(totalSec, title: title, autoExpandFiveStep: autoExpandFiveStep)
            }

            if phases.isEmpty {
                let fallbackSec = rangeTotalSec ?? 600
                phases = expandDuration(fallbackSec, title: title, autoExpandFiveStep: autoExpandFiveStep)
                warnings.append("环节「\(title)」未指定时长，已默认设为 \(fallbackSec / 60) 分钟。")
            }

            var itemHostScript = ""
            if let rawScript = cell(.hostScript), rawScript != "-", rawScript != "—" {
                let normalized = rawScript
                    .replacingOccurrences(of: "<br>", with: "\n")
                    .replacingOccurrences(of: "<br/>", with: "\n")
                    .replacingOccurrences(of: "\\n", with: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)

                // Support optional per-sub-phase prefixes in Chinese or English
                let phasePrefixMap: [(prefixes: [String], kind: PhaseKind)] = [
                    (["讨论：", "讨论:", "Discussion:", "discussion:"], .discuss),
                    (["进场：", "进场:"], .enter),
                    (["汇报：", "汇报:", "演示：", "演示:", "Presentation:", "presentation:"], .report),
                    (["点评：", "点评:", "问答：", "问答:", "Q&A:", "q&a:", "Review:", "review:"], .review),
                    (["离场：", "离场:", "换场：", "换场:"], .exit),
                    (["弹性：", "弹性:"], .flex)
                ]
                var leftoverLines: [String] = []
                var matchedAnyPhase = false

                for line in normalized.components(separatedBy: .newlines) {
                    let t = line.trimmingCharacters(in: .whitespaces)
                    if t.isEmpty { continue }
                    var matched = false
                    for entry in phasePrefixMap {
                        for p in entry.prefixes {
                            if t.hasPrefix(p) {
                                let content = String(t.dropFirst(p.count)).trimmingCharacters(in: .whitespaces)
                                if let pIdx = phases.firstIndex(where: { $0.kind == entry.kind }), !content.isEmpty {
                                    phases[pIdx].customNextHint = content
                                    matched = true
                                    matchedAnyPhase = true
                                }
                                break
                            }
                        }
                        if matched { break }
                    }
                    if !matched {
                        leftoverLines.append(t)
                    }
                }
                if matchedAnyPhase {
                    itemHostScript = leftoverLines.joined(separator: "\n")
                } else if phases.count > 1 {
                    let targetIdx = phases.firstIndex(where: { $0.kind == .report || $0.kind == .single }) ?? 0
                    phases[targetIdx].customNextHint = normalized
                    itemHostScript = ""
                } else {
                    itemHostScript = normalized
                }
            }

            var itemActionNote = ""
            if let rawNote = cell(.actionNote), rawNote != "-", rawNote != "—" {
                itemActionNote = rawNote
                    .replacingOccurrences(of: "<br>", with: "\n")
                    .replacingOccurrences(of: "<br/>", with: "\n")
                    .replacingOccurrences(of: "\\n", with: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }

            let item = AgendaItem(
                roomName: roomInfo.name,
                roomShortName: roomInfo.short,
                roomColorHex: roomInfo.hex,
                title: title,
                plannedStartMinutes: plannedStart,
                phases: phases,
                reviewers: itemReviewers,
                hostScript: itemHostScript,
                actionNote: itemActionNote
            )
            items.append(item)
            lastEndMinutes = (item.plannedHardEndSeconds + 59) / 60
        }

        return items
    }

    // MARK: - Bullet List Parser

    private static func parseBulletLines(
        _ lines: [String],
        resolveRoom: (String) -> (name: String, short: String, hex: String),
        autoExpandFiveStep: Bool
    ) -> [AgendaItem] {
        var items: [AgendaItem] = []
        var lastEndMinutes = 9 * 60

        for raw in lines {
            var line = raw.trimmingCharacters(in: .whitespaces)
            while line.hasPrefix("-") || line.hasPrefix("*") || line.hasPrefix("•") || line.hasPrefix(" ") {
                line.removeFirst()
            }
            guard let (startMin, rangeSec) = parseTimeRange(line).0 != nil ? parseTimeRange(line) : nil else {
                continue
            }
            let plannedStart = startMin ?? lastEndMinutes

            // Extract optional [Room] or 【Room】
            var roomName = "主会场"
            var rest = line
            if let timeRange = firstClockTokenRange(in: rest) {
                rest = String(rest[timeRange.upperBound...]).trimmingCharacters(in: .whitespaces)
            }

            if let bracketRoom = extractBracketed(in: rest) {
                roomName = bracketRoom.content
                rest = bracketRoom.remainder
            }

            // Extract trailing (...) or （...） for phases/duration
            var phaseExpr = ""
            if let paren = extractParenthesized(in: rest) {
                phaseExpr = paren.content
                rest = paren.remainder
            }

            let title = rest.trimmingCharacters(in: CharacterSet(charactersIn: " -–—:：|"))
            guard !title.isEmpty else { continue }

            let roomInfo = resolveRoom(roomName)
            var phases = phaseExpr.isEmpty ? [] : parsePhaseExpression(phaseExpr, fallbackTitle: title, autoExpandFiveStep: autoExpandFiveStep)
            if phases.isEmpty {
                phases = expandDuration(rangeSec ?? 600, title: title, autoExpandFiveStep: autoExpandFiveStep)
            }

            let item = AgendaItem(
                roomName: roomInfo.name,
                roomShortName: roomInfo.short,
                roomColorHex: roomInfo.hex,
                title: title,
                plannedStartMinutes: plannedStart,
                phases: phases
            )
            items.append(item)
            lastEndMinutes = (item.plannedHardEndSeconds + 59) / 60
        }
        return items
    }

    // MARK: - Helpers

    private static func stripCodeFences(_ text: String) -> String {
        let lines = text.components(separatedBy: .newlines)
        if let first = lines.first?.trimmingCharacters(in: .whitespaces), first.hasPrefix("```"),
           let last = lines.last?.trimmingCharacters(in: .whitespaces), last.hasPrefix("```"),
           lines.count >= 3 {
            return lines[1..<(lines.count - 1)].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") { s.removeLast() }
        return s.split(separator: "|", omittingEmptySubsequences: false).map {
            String($0).trimmingCharacters(in: .whitespaces)
        }
    }

    private static func classifyHeader(_ header: String) -> ColumnRole {
        let h = header.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if h.contains("时间") || h.contains("开始") || h == "time" { return .time }
        if h.contains("会议室") || h.contains("会场") || h.contains("基地") || h.contains("房间") || h == "room" || h.contains("room") { return .room }
        if h.contains("环节") || h.contains("议题") || h.contains("主题") || h.contains("内容") || h == "title" || h.contains("topic") || h.contains("agenda") { return .title }
        if h.contains("时长") || h.contains("阶段") || h.contains("分钟") || h.contains("duration") || h.contains("stage") { return .duration }
        if h.contains("讨论") || h == "discussion" { return .discuss }
        if h.contains("进场") { return .enter }
        if h.contains("汇报") || h.contains("发言") || h.contains("演讲") || h == "presentation" { return .report }
        if h.contains("点评") || h.contains("问答") || h.contains("q&a") || h == "review" { return .review }
        if h.contains("离场") || h.contains("退场") || h.contains("换场") { return .exit }
        if h.contains("弹性") || h.contains("缓冲") { return .flex }
        if h.contains("嘉宾") || h.contains("点评人") || h.contains("团队") || h.contains("人员") || h.contains("guest") || h.contains("speaker") { return .reviewers }
        if h.contains("备忘") || h.contains("行动项") || h == "memo" || h == "notes" || h == "action" || h.contains("action") { return .actionNote }
        if h.contains("主持词") || h.contains("串词") || h.contains("话术") || h.contains("备注") || h.contains("提醒") || h.contains("script") || h.contains("note") { return .hostScript }
        return .unknown
    }

    private static func extractMetadataValue(_ line: String, prefixes: [String]) -> String? {
        let clean = line.replacingOccurrences(of: "**", with: "")
        for p in prefixes {
            for sep in ["：", ":"] {
                if clean.hasPrefix(p + sep) {
                    return String(clean.dropFirst((p + sep).count)).trimmingCharacters(in: .whitespaces)
                }
            }
        }
        return nil
    }

    static func splitReviewers(_ raw: String) -> [String] {
        let seps = CharacterSet(charactersIn: "、,，;；")
        return raw
            .components(separatedBy: seps)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != "-" && $0 != "无" }
    }

    private static func parseTimeRange(_ text: String) -> (startMinutes: Int?, durationSeconds: Int?) {
        let pattern = #"(\d{1,2}[:：]\d{2})"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return (nil, nil) }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard let firstMatch = matches.first else { return (nil, nil) }
        let firstStr = ns.substring(with: firstMatch.range(at: 1))
        guard let startMin = TimeFormatting.parseClockToMinutes(firstStr) else { return (nil, nil) }
        if matches.count >= 2 {
            let secondStr = ns.substring(with: matches[1].range(at: 1))
            if let endMin = TimeFormatting.parseClockToMinutes(secondStr), endMin > startMin {
                return (startMin, (endMin - startMin) * 60)
            }
        }
        return (startMin, nil)
    }

    private static func extractFirstClock(in text: String) -> Int? {
        parseTimeRange(text).startMinutes
    }

    private static func firstClockTokenRange(in text: String) -> Range<String.Index>? {
        let pattern = #"\d{1,2}[:：]\d{2}(?:\s*[-–—~至]\s*\d{1,2}[:：]\d{2})?"#
        return text.range(of: pattern, options: .regularExpression)
    }

    private static func extractBracketed(in text: String) -> (content: String, remainder: String)? {
        let pairs: [(Character, Character)] = [("[", "]"), ("【", "】")]
        for (open, close) in pairs {
            if let start = text.firstIndex(of: open), let end = text.firstIndex(of: close), start < end {
                let inner = String(text[text.index(after: start)..<end]).trimmingCharacters(in: .whitespaces)
                var rem = text
                rem.removeSubrange(start...end)
                return (inner, rem.trimmingCharacters(in: .whitespaces))
            }
        }
        return nil
    }

    private static func extractParenthesized(in text: String) -> (content: String, remainder: String)? {
        let pairs: [(Character, Character)] = [("(", ")"), ("（", "）")]
        for (open, close) in pairs {
            if let start = text.lastIndex(of: open), let end = text.lastIndex(of: close), start < end {
                let inner = String(text[text.index(after: start)..<end]).trimmingCharacters(in: .whitespaces)
                var rem = text
                rem.removeSubrange(start...end)
                return (inner, rem.trimmingCharacters(in: .whitespaces))
            }
        }
        return nil
    }

    static func parseDurationSeconds(_ raw: String) -> Int? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.isEmpty || s == "-" || s == "—" || s == "无" || s == "0" { return nil }

        // Handle explicit seconds: 30s, 30秒, 30"
        if s.hasSuffix("s") || s.hasSuffix("秒") || s.hasSuffix("\"") {
            let numStr = s.trimmingCharacters(in: CharacterSet(charactersIn: "s秒\" "))
            if let val = Double(numStr), val > 0 {
                return max(10, Int(val.rounded()))
            }
        }

        // Handle minutes: 3m, 3min, 3分, 3分钟, 3', or bare number
        let numStr = s
            .replacingOccurrences(of: "分钟", with: "")
            .replacingOccurrences(of: "min", with: "")
            .replacingOccurrences(of: "分", with: "")
            .replacingOccurrences(of: "m", with: "")
            .replacingOccurrences(of: "'", with: "")
            .trimmingCharacters(in: .whitespaces)
        if let val = Double(numStr), val > 0 {
            return max(10, Int((val * 60.0).rounded()))
        }
        return nil
    }

    private static func parsePhaseExpression(_ expr: String, fallbackTitle: String, autoExpandFiveStep: Bool) -> [SubPhase] {
        let parts = expr.split(whereSeparator: { "/+、,，;；".contains($0) }).map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var phases: [SubPhase] = []

        for part in parts {
            let low = part.lowercased()
            let kindAndLabel: (PhaseKind, String)? = {
                if part.contains("讨论") || low.contains("discuss") { return (.discuss, part.contains("讨论") ? "讨论" : "Discussion") }
                if part.contains("进场") { return (.enter, "进场") }
                if part.contains("汇报") || part.contains("演示") || low.contains("present") || low.contains("demo") { return (.report, part.contains("演示") ? "演示" : (part.contains("汇报") ? "汇报" : "Presentation")) }
                if part.contains("点评") || part.contains("问答") || low.contains("q&a") || low.contains("review") { return (.review, part.contains("问答") ? "问答" : (part.contains("点评") ? "点评" : "Q&A")) }
                if part.contains("离场") || part.contains("退场") { return (.exit, "离场") }
                if part.contains("弹性") || part.contains("转场") || low.contains("buffer") { return (.flex, "弹性") }
                return nil
            }()

            // Extract number+unit from part
            let pattern = #"(\d+(?:\.\d+)?)\s*(分钟|分|min|m|秒|s|'|")?"#
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                let ns = part as NSString
                if let match = regex.firstMatch(in: part, range: NSRange(location: 0, length: ns.length)) {
                    let token = ns.substring(with: match.range)
                    if let sec = parseDurationSeconds(token) {
                        let (kind, label) = kindAndLabel ?? (.single, titleShortLabel(fallbackTitle))
                        phases.append(SubPhase(kind: kind, label: label, durationSeconds: sec, warningLeadSeconds: min(45, max(10, sec / 4))))
                    }
                }
            }
        }

        if phases.count == 1 && autoExpandFiveStep && phases[0].kind == .single {
            return expandDuration(phases[0].durationSeconds, title: fallbackTitle, autoExpandFiveStep: true)
        }
        return phases
    }

    private static func expandDuration(_ totalSec: Int, title: String, autoExpandFiveStep: Bool) -> [SubPhase] {
        let isSimpleTitle = title.contains("开场") || title.contains("总结") || title.contains("茶歇") || title.contains("休息")
        if autoExpandFiveStep && !isSimpleTitle && totalSec >= 300 {
            let reportSec = max(60, Int((Double(totalSec) * 0.45 / 30.0).rounded()) * 30)
            let reviewSec = max(60, totalSec - reportSec)
            return PresetSchedules.makeReportAndQAPhases(
                reportSec: reportSec,
                qaSec: reviewSec,
                language: .zh
            )
        }
        return [
            SubPhase(kind: .single, label: titleShortLabel(title), durationSeconds: max(60, totalSec), warningLeadSeconds: 60)
        ]
    }

    private static func titleShortLabel(_ title: String) -> String {
        if title.contains("开场") { return "开场" }
        if title.contains("总结") { return "总结" }
        return "进行中"
    }

    // MARK: - Markdown Exporter (Round-trip compatible with parse())

    static func exportMarkdown(sessions: [MeetingSession], generalNote: String = "") -> String {
        let trimmedNote = generalNote.trimmingCharacters(in: .whitespacesAndNewlines)
        var blocks: [String] = []

        var lastMeetingName: String? = nil
        for (idx, session) in sessions.enumerated() {
            var lines: [String] = []
            let mName = session.resolvedMeetingName
            if mName != lastMeetingName {
                lines.append("# \(mName)")
                lines.append("")
                lastMeetingName = mName
            }
            lines.append("## \(session.name)")
            if !session.subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append("> \(session.subtitle)")
            }
            if !session.reviewerTeam.isEmpty {
                lines.append("参与人：\(session.reviewerTeam.joined(separator: "、"))")
            }
            if idx == 0 && !trimmedNote.isEmpty {
                let singleLineNote = trimmedNote
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\n", with: "<br>")
                lines.append("备忘录：\(singleLineNote)")
            }
            lines.append("")
            let hasActionNotes = session.items.contains { !$0.actionNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            if hasActionNotes {
                lines.append("| 时间 | 会场 | 环节 | 时长 / 阶段 | 主持词 | 备忘 |")
                lines.append("| --- | --- | --- | --- | --- | --- |")
            } else {
                lines.append("| 时间 | 会场 | 环节 | 时长 / 阶段 | 主持词 |")
                lines.append("| --- | --- | --- | --- | --- |")
            }

            for item in session.items {
                let timeStr = item.formattedStartTime
                let roomStr = escapeCell(item.roomName)
                let titleStr = escapeCell(item.title)

                let stageStr: String
                if item.phases.count <= 1 {
                    stageStr = formatExportDuration(item.phases.first?.durationSeconds ?? 600)
                } else {
                    stageStr = item.phases.map { "\($0.label) \(formatExportDuration($0.durationSeconds))" }.joined(separator: " + ")
                }

                let scriptStr = formatExportHostScript(for: item)
                if hasActionNotes {
                    let noteCell = item.actionNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "-" : escapeCell(item.actionNote)
                    lines.append("| \(timeStr) | \(roomStr) | \(titleStr) | \(stageStr) | \(scriptStr) | \(noteCell) |")
                } else {
                    lines.append("| \(timeStr) | \(roomStr) | \(titleStr) | \(stageStr) | \(scriptStr) |")
                }
            }

            blocks.append(lines.joined(separator: "\n"))
        }

        return blocks.joined(separator: "\n\n") + "\n"
    }

    private static func escapeCell(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "|", with: "｜")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: "<br>")
    }

    private static func formatExportDuration(_ seconds: Int) -> String {
        if seconds < 60 {
            return "\(seconds)s"
        }
        if seconds % 60 == 0 {
            return "\(seconds / 60)m"
        }
        if seconds % 30 == 0 {
            let mins = Double(seconds) / 60.0
            return String(format: "%.1fm", mins)
        }
        return "\(seconds)s"
    }

    private static func formatExportHostScript(for item: AgendaItem) -> String {
        let itemScript = item.hostScript.trimmingCharacters(in: .whitespacesAndNewlines)
        if item.phases.count <= 1 {
            let singlePhaseCustom = item.phases.first?.customNextHint.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let effective = !singlePhaseCustom.isEmpty ? singlePhaseCustom : itemScript
            return effective.isEmpty ? "-" : escapeCell(effective)
        }

        var parts: [String] = []
        var hasReportSubScript = false
        for p in item.phases {
            let custom = p.customNextHint.trimmingCharacters(in: .whitespacesAndNewlines)
            if !custom.isEmpty {
                let prefix: String
                switch p.kind {
                case .discuss: prefix = "讨论"
                case .enter:   prefix = "进场"
                case .report:  prefix = "汇报"; hasReportSubScript = true
                case .review:  prefix = "点评"
                case .exit:    prefix = "离场"
                case .flex:    prefix = "弹性"
                default:       prefix = p.label
                }
                parts.append("\(prefix)：\(escapeCell(custom))")
            } else if p.kind == .report && !itemScript.isEmpty {
                parts.append("汇报：\(escapeCell(itemScript))")
                hasReportSubScript = true
            }
        }

        if !parts.isEmpty {
            return parts.joined(separator: "<br>")
        }
        if !hasReportSubScript && !itemScript.isEmpty {
            return escapeCell(itemScript)
        }
        return "-"
    }
}
