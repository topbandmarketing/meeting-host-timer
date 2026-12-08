import AppKit
import Combine
import Foundation
import SwiftUI

enum HUDTheme: String, Codable, CaseIterable, Identifiable {
    case lightGlass = "浅色玻璃"
    case oceanGlass = "清透蓝"
    case warmGlass = "暖白玻璃"
    case darkGlass = "深色玻璃"

    var id: String { rawValue }

    var isLightText: Bool {
        self == .darkGlass
    }
}

enum AlertLevel: Equatable {
    case idle
    case normal
    case warning
    case flexTransition
    case overtime
    case finished
}

enum HostScriptKind {
    case contextual
    case enter
    case review
    case exit
    case roster
}

enum SlotKind: Equatable {
    case phase(itemIndex: Int, phaseIndex: Int, item: AgendaItem, phase: SubPhase)
    case gap(fromItem: AgendaItem?, toItem: AgendaItem, nextItemIndex: Int)
}

struct TimelineSlot: Identifiable, Equatable {
    let id: String
    let kind: SlotKind
    let plannedStartSeconds: Int
    let plannedEndSeconds: Int

    var plannedDurationSeconds: Int {
        max(1, plannedEndSeconds - plannedStartSeconds)
    }

    var isGap: Bool {
        if case .gap = kind { return true }
        return false
    }

    var isFlex: Bool {
        if case .phase(_, _, _, let phase) = kind {
            return phase.kind == .flex
        }
        return false
    }

    var phaseKind: PhaseKind? {
        if case .phase(_, _, _, let phase) = kind {
            return phase.kind
        }
        return nil
    }

    var itemIndex: Int? {
        switch kind {
        case .phase(let idx, _, _, _): return idx
        case .gap(_, _, let nextIdx): return nextIdx
        }
    }

    var phaseIndex: Int? {
        if case .phase(_, let pIdx, _, _) = kind { return pIdx }
        return nil
    }

    var agendaItem: AgendaItem {
        switch kind {
        case .phase(_, _, let item, _): return item
        case .gap(_, let toItem, _): return toItem
        }
    }

    var roomName: String {
        agendaItem.roomName
    }

    var roomShortName: String {
        agendaItem.roomShortName
    }

    var roomColorHex: String {
        agendaItem.roomColorHex
    }

    var title: String {
        switch kind {
        case .phase(_, _, let item, _):
            return item.title
        case .gap(_, let toItem, _):
            return "转场前往 \(toItem.roomName) · \(toItem.title)"
        }
    }

    var phaseLabel: String {
        switch kind {
        case .phase(_, _, _, let phase):
            return phase.label
        case .gap:
            return "转场间隙"
        }
    }

    var warningLeadSeconds: Int {
        switch kind {
        case .phase(_, _, _, let phase):
            return phase.warningLeadSeconds
        case .gap:
            return 60
        }
    }
}

struct NextStepInfo: Equatable {
    let badge: String          // e.g. "进场", "点评", "换场", "留守", "讨论", "结束"
    let headline: String       // Concise host instruction
    let targetRoom: String?    // Highlighted target room if switching
    let isUrgentAction: Bool   // True when guest needs to enter/exit room right now or immediately next
}

struct HUDPreviewTarget: Equatable {
    let sessionID: UUID
    let itemID: UUID
    let phaseID: UUID?
}

final class TimerEngine: ObservableObject {
    @Published var sessions: [MeetingSession] = []
    @Published var activeSessionID: UUID = UUID()

    // Runtime state
    @Published var isRunning: Bool = false
    @Published var isRehearsalMode: Bool = false
    @Published var speedMultiplier: Int = 1 // 1, 5, 10 (only in rehearsal mode)
    @Published var autoAdvance: Bool = true
    @Published var cascadeDelay: Bool = false // false = 守原定时间表, true = 顺延后续
    @Published var isMuted: Bool = false {
        didSet { SoundManager.shared.isMuted = isMuted }
    }

    @Published var currentSlotIndex: Int = 0
    @Published var remainingSeconds: Int = 0
    @Published var currentSlotEffectiveDuration: Int = 0
    @Published var cascadeShiftSeconds: Int = 0
    @Published var hasStarted: Bool = false
    @Published var isFinished: Bool = false
    @Published var preStartSeconds: Int? = nil // Countdown until first item in live-sync before start

    // Transient visual feedback
    @Published var phaseFlashActive: Bool = false
    @Published var lastCopiedFeedback: String? = nil
    @Published var lastHUDEditTick: Int = 0
    /// Non-nil when user previews another agenda item in the HUD without interrupting the active timer
    @Published var hudPreviewTarget: HUDPreviewTarget? = nil

    // Custom host scripts & general notes (persisted in notes.json)
    @Published var customScripts: [CustomHostScript] = []
    @Published var generalNoteText: String = "" {
        didSet { saveHostNotes() }
    }

    // UI state & Appearance (persisted)
    @Published var isCompactHUD: Bool = false
    @Published var hudTheme: HUDTheme = .lightGlass {
        didSet { UserDefaults.standard.set(hudTheme.rawValue, forKey: "MeetingHostTimer.HUDTheme") }
    }
    @Published var hudOpacity: Double = 0.55 {
        didSet { UserDefaults.standard.set(hudOpacity, forKey: "MeetingHostTimer.HUDOpacity") }
    }
    /// Actual floating panel window opacity: 0.15 ... 1.00 (15% - 100%)
    @Published var hudWindowOpacity: Double = 1.0 {
        didSet { UserDefaults.standard.set(hudWindowOpacity, forKey: "MeetingHostTimer.HUDWindowOpacity") }
    }
    /// Exclude HUD from screen recording / Zoom / Feishu screen sharing
    @Published var isHiddenFromScreenCapture: Bool = false {
        didSet { UserDefaults.standard.set(isHiddenFromScreenCapture, forKey: "MeetingHostTimer.HideFromCapture") }
    }
    @Published var hudTintHex: String = "" {
        didSet { UserDefaults.standard.set(hudTintHex, forKey: "MeetingHostTimer.HUDTintHex") }
    }
    @Published var hudGlassClear: Bool = false {
        didSet { UserDefaults.standard.set(hudGlassClear, forKey: "MeetingHostTimer.HUDGlassClear") }
    }
    /// Adjustable font size (pt) for HUD host script & general note editors (10...22)
    @Published var hudScriptFontSize: Double = 13.0 {
        didSet { UserDefaults.standard.set(hudScriptFontSize, forKey: "MeetingHostTimer.HUDScriptFontSize") }
    }
    /// App UI language (auto-follows macOS system language by default; switchable live in HUD / Editor)
    @Published var language: AppLanguage = AppLanguage.systemDefault {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: "MeetingHostTimer.AppLanguage") }
    }

    func t(_ zh: String, _ en: String) -> String {
        language == .en ? en : zh
    }

    private var timerCancellable: AnyCancellable?
    private var playedWarningForSlotID: String?
    private var playedOvertimeForSlotID: String?
    private var tickAccumulator: Double = 0
    private var flashResetWorkItem: DispatchWorkItem?
    private var copyFeedbackWorkItem: DispatchWorkItem?

    private let storageURL: URL
    private let notesURL: URL
    private let presetVersionKey = "MeetingHostTimer.PresetVersion"
    private var isLoadingNotes = false

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("MeetingHostTimer", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.storageURL = dir.appendingPathComponent("sessions.json")
        self.notesURL = dir.appendingPathComponent("notes.json")

        if let savedTheme = UserDefaults.standard.string(forKey: "MeetingHostTimer.HUDTheme"),
           let parsed = HUDTheme(rawValue: savedTheme) {
            self.hudTheme = parsed
        }
        let savedOpacity = UserDefaults.standard.double(forKey: "MeetingHostTimer.HUDOpacity")
        if savedOpacity >= 0.10 && savedOpacity <= 1.0 {
            self.hudOpacity = savedOpacity
        }
        let savedWindowOpacity = UserDefaults.standard.double(forKey: "MeetingHostTimer.HUDWindowOpacity")
        if savedWindowOpacity >= 0.15 && savedWindowOpacity <= 1.0 {
            self.hudWindowOpacity = savedWindowOpacity
        }
        self.isHiddenFromScreenCapture = UserDefaults.standard.bool(forKey: "MeetingHostTimer.HideFromCapture")
        if let savedTint = UserDefaults.standard.string(forKey: "MeetingHostTimer.HUDTintHex") {
            self.hudTintHex = savedTint
        }
        self.hudGlassClear = UserDefaults.standard.bool(forKey: "MeetingHostTimer.HUDGlassClear")
        let savedFontSize = UserDefaults.standard.double(forKey: "MeetingHostTimer.HUDScriptFontSize")
        if savedFontSize >= 10.0 && savedFontSize <= 22.0 {
            self.hudScriptFontSize = savedFontSize
        }
        if let savedLang = UserDefaults.standard.string(forKey: "MeetingHostTimer.AppLanguage"),
           let parsedLang = AppLanguage(rawValue: savedLang) {
            self.language = parsedLang
        }

        loadSessions(migratePresetsIfNeeded: true)
        loadHostNotes()
        if let best = bestSessionForCurrentTime() ?? sessions.first {
            activeSessionID = best.id
        }
        prepareFirstSlot()
        startTicker()
    }

    /// Pick the most relevant session for the current wall clock time:
    /// 1) A session currently in progress
    /// 2) The earliest upcoming session today
    /// 3) Fallback to the first session
    func bestSessionForCurrentTime() -> MeetingSession? {
        guard !sessions.isEmpty else { return nil }
        let nowSec = currentSecondsFromMidnight()

        // 1. Currently in progress
        for session in sessions {
            let slots = buildTimeline(for: session)
            if let first = slots.first, let last = slots.last,
               nowSec >= first.plannedStartSeconds && nowSec < last.plannedEndSeconds {
                return session
            }
        }

        // 2. Earliest upcoming session today
        var bestUpcoming: (session: MeetingSession, start: Int)? = nil
        for session in sessions {
            let slots = buildTimeline(for: session)
            if let first = slots.first, nowSec < first.plannedStartSeconds {
                if bestUpcoming == nil || first.plannedStartSeconds < bestUpcoming!.start {
                    bestUpcoming = (session, first.plannedStartSeconds)
                }
            }
        }
        if let upcoming = bestUpcoming {
            return upcoming.session
        }

        return sessions.first
    }

    // MARK: - Custom Host Scripts & General Notes Persistence

    func loadHostNotes() {
        isLoadingNotes = true
        defer { isLoadingNotes = false }
        if let data = try? Data(contentsOf: notesURL),
           let store = try? JSONDecoder().decode(HostNotesStore.self, from: data) {
            customScripts = store.scripts
            generalNoteText = store.generalNote
        } else {
            customScripts = CustomHostScript.defaults
            generalNoteText = ""
            isLoadingNotes = false
            saveHostNotes()
        }
    }

    func saveHostNotes() {
        guard !isLoadingNotes else { return }
        let store = HostNotesStore(scripts: customScripts, generalNote: generalNoteText)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(store) {
            try? data.write(to: notesURL, options: .atomic)
        }
    }

    func addCustomScript(title: String, content: String) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedContent.isEmpty else { return }
        let finalTitle = trimmedTitle.isEmpty ? "自定义主持词 \(customScripts.count + 1)" : trimmedTitle
        customScripts.append(CustomHostScript(title: finalTitle, content: trimmedContent))
        saveHostNotes()
    }

    func updateCustomScript(_ updated: CustomHostScript) {
        if let idx = customScripts.firstIndex(where: { $0.id == updated.id }) {
            customScripts[idx] = updated
            saveHostNotes()
        }
    }

    func deleteCustomScript(_ id: UUID) {
        customScripts.removeAll { $0.id == id }
        saveHostNotes()
    }

    func copyTextToClipboard(_ text: String, feedbackLabel: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(trimmed, forType: .string)
        showCopiedFeedback(feedbackLabel)
    }

    // MARK: - Persistence

    func loadSessions(migratePresetsIfNeeded: Bool = false) {
        if let data = try? Data(contentsOf: storageURL),
           let decoded = try? JSONDecoder().decode([MeetingSession].self, from: data),
           !decoded.isEmpty {
            sessions = decoded
            // Auto-assign demo sessions with empty meetingName to the Demo group
            let demoNames: Set<String> = [
                "产品评审会 · 线上示例", "团队周会 · 同步示例",
                "Product Review · Online Demo", "Weekly Team Sync · Demo"
            ]
            var migratedMeetingName = false
            for idx in sessions.indices where sessions[idx].meetingName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if demoNames.contains(sessions[idx].name) {
                    sessions[idx].meetingName = sessions[idx].name.contains("Demo") ? "Demo Meetings" : "示例会议"
                    migratedMeetingName = true
                }
            }
            if migratedMeetingName {
                saveSessions()
            }
            if migratePresetsIfNeeded {
                let savedVersion = UserDefaults.standard.integer(forKey: presetVersionKey)
                if savedVersion < PresetSchedules.currentPresetVersion {
                    upgradeBuiltInPresetsPreservingCustom()
                    UserDefaults.standard.set(PresetSchedules.currentPresetVersion, forKey: presetVersionKey)
                }
            }
        } else {
            sessions = PresetSchedules.allDefaults
            UserDefaults.standard.set(PresetSchedules.currentPresetVersion, forKey: presetVersionKey)
            saveSessions()
        }
    }

    private func upgradeBuiltInPresetsPreservingCustom() {
        let defaults = PresetSchedules.allDefaults
        for def in defaults {
            if let idx = sessions.firstIndex(where: { $0.name == def.name }) {
                sessions[idx] = def
            } else {
                sessions.insert(def, at: 0)
            }
        }
        saveSessions()
    }

    func saveSessions() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(sessions) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }

    func resetDefaultPresets() {
        upgradeBuiltInPresetsPreservingCustom()
        UserDefaults.standard.set(PresetSchedules.currentPresetVersion, forKey: presetVersionKey)
        if !sessions.contains(where: { $0.id == activeSessionID }), let first = sessions.first {
            activeSessionID = first.id
        }
        prepareFirstSlot()
    }

    // MARK: - Active Session & Timeline

    var activeSession: MeetingSession {
        sessions.first(where: { $0.id == activeSessionID }) ?? sessions.first ?? PresetSchedules.morningSession
    }

    var activeSessionIndex: Int? {
        sessions.firstIndex(where: { $0.id == activeSessionID })
    }

    var timelineSlots: [TimelineSlot] {
        buildTimeline(for: activeSession)
    }

    func buildTimeline(for session: MeetingSession) -> [TimelineSlot] {
        var result: [TimelineSlot] = []
        let sortedItems = session.items

        for (i, item) in sortedItems.enumerated() {
            var cursor = item.plannedStartSeconds
            for (pIdx, phase) in item.phases.enumerated() {
                let end = cursor + phase.durationSeconds
                let slot = TimelineSlot(
                    id: "\(item.id.uuidString)_\(phase.id.uuidString)",
                    kind: .phase(itemIndex: i, phaseIndex: pIdx, item: item, phase: phase),
                    plannedStartSeconds: cursor,
                    plannedEndSeconds: end
                )
                result.append(slot)
                cursor = end
            }

            if i + 1 < sortedItems.count {
                let nextItem = sortedItems[i + 1]
                if nextItem.plannedStartSeconds > cursor {
                    let gapSlot = TimelineSlot(
                        id: "gap_\(item.id.uuidString)_\(nextItem.id.uuidString)",
                        kind: .gap(fromItem: item, toItem: nextItem, nextItemIndex: i + 1),
                        plannedStartSeconds: cursor,
                        plannedEndSeconds: nextItem.plannedStartSeconds
                    )
                    result.append(gapSlot)
                }
            }
        }
        return result
    }

    var currentSlot: TimelineSlot? {
        let slots = timelineSlots
        guard currentSlotIndex >= 0 && currentSlotIndex < slots.count else { return nil }
        return slots[currentSlotIndex]
    }

    var nextSlot: TimelineSlot? {
        let slots = timelineSlots
        let idx = currentSlotIndex + 1
        guard idx >= 0 && idx < slots.count else { return nil }
        return slots[idx]
    }

    /// Returns the current item's phases and the active phase index (for the 5-step pipeline UI)
    var currentItemPipeline: (itemIndex: Int, phases: [SubPhase], activePhaseIndex: Int)? {
        guard let slot = currentSlot else { return nil }
        if case .phase(let itemIdx, let pIdx, let item, _) = slot.kind, item.phases.count > 1 {
            return (itemIdx, item.phases, pIdx)
        }
        return nil
    }

    var progressFraction: Double {
        guard currentSlotEffectiveDuration > 0 else { return 0 }
        let elapsed = currentSlotEffectiveDuration - remainingSeconds
        return min(1.0, max(0.0, Double(elapsed) / Double(currentSlotEffectiveDuration)))
    }

    /// Relative drift vs original planned schedule (positive = behind schedule, negative = ahead)
    var scheduleDriftSeconds: Int? {
        guard !isRehearsalMode, hasStarted, !isFinished, let slot = currentSlot else { return nil }
        let nowSec = currentSecondsFromMidnight()
        let expectedEnd = slot.plannedEndSeconds
        let projectedEnd = nowSec + remainingSeconds
        return projectedEnd - expectedEnd
    }

    var alertLevel: AlertLevel {
        if isFinished { return .finished }
        if !hasStarted && preStartSeconds == nil { return .idle }
        if preStartSeconds != nil { return .normal }
        guard let slot = currentSlot else { return .idle }

        if remainingSeconds < 0 {
            return .overtime
        }
        if slot.isGap || slot.isFlex || slot.phaseKind == .exit {
            if remainingSeconds <= 15 {
                return .overtime
            }
            return .flexTransition
        }
        if slot.phaseKind == .enter {
            return .flexTransition
        }
        if remainingSeconds <= slot.warningLeadSeconds {
            return .warning
        }
        return .normal
    }

    // MARK: - Reviewer Roster & One-Click Host Scripts

    var currentEffectiveReviewers: [String] {
        if let slot = currentSlot {
            return activeSession.effectiveReviewers(for: slot.agendaItem)
        }
        if let first = activeSession.items.first {
            return activeSession.effectiveReviewers(for: first)
        }
        return activeSession.reviewerTeam
    }

    var currentReviewerDisplayText: String {
        let list = currentEffectiveReviewers
        return list.isEmpty ? "点评团队" : list.joined(separator: "、")
    }

    var contextualCopyButtonTitle: String {
        if preStartSeconds != nil { return "进场话术" }
        guard let slot = currentSlot else { return "复制话术" }
        switch slot.kind {
        case .gap:
            return "进场话术"
        case .phase(_, _, _, let phase):
            switch phase.kind {
            case .discuss: return "进场话术"
            case .enter:   return "进场话术"
            case .report:  return "点评话术"
            case .review:  return "点评话术"
            case .exit, .flex: return "离场话术"
            default:       return "提醒话术"
            }
        }
    }

    /// Spoken teleprompter script for the host to read aloud directly in the lower HUD panel.
    /// Prioritizes custom item.hostScript (from Editor or Markdown import); falls back to natural spoken cues.
    var liveTeleprompterInfo: (title: String, text: String, isCustom: Bool) {
        if isFinished {
            return (
                "结束口播词",
                "感谢各位点评嘉宾（\(currentReviewerDisplayText)）的全程指导，也感谢各团队的认真准备，本场会议圆满结束，辛苦大家！",
                false
            )
        }
        if let pre = preStartSeconds, let first = activeSession.items.first {
            let custom = first.hostScript.trimmingCharacters(in: .whitespacesAndNewlines)
            if !custom.isEmpty {
                return ("开场主持词", custom, true)
            }
            return (
                "开场口播参考",
                "各位嘉宾、各位参会者大家好！距离【\(first.roomName)】「\(first.title)」开始还有 \(TimeFormatting.formatCountdown(pre))，请大家就座并确认投屏就绪，马上正式开始。",
                false
            )
        }

        guard let slot = currentSlot else {
            return (
                "主持口播参考",
                "各位嘉宾、各位参会者大家好，欢迎来到「\(activeSession.name)」。点击「按当前时间同步」或「从头演练」后，这里会自动随环节切换提示口播主持词。",
                false
            )
        }

        let item = slot.agendaItem

        // Priority 1 & 2: Unified script resolution for single-phase vs multi-phase items
        if case .phase(_, _, _, let phase) = slot.kind {
            let phaseCustom = phase.customNextHint.trimmingCharacters(in: .whitespacesAndNewlines)
            let customItemScript = item.hostScript.trimmingCharacters(in: .whitespacesAndNewlines)

            if item.phases.count <= 1 {
                let effective = !customItemScript.isEmpty ? customItemScript : phaseCustom
                if !effective.isEmpty {
                    let badge = language == .en ? "\(phase.label) Script" : "\(phase.label)主持词"
                    return (badge, effective, true)
                }
            } else {
                if !phaseCustom.isEmpty {
                    let badge = language == .en ? "\(phase.label) Script" : "\(phase.label)主持词"
                    return (badge, phaseCustom, true)
                }
                if !customItemScript.isEmpty && (phase.kind == .report || phase.kind == .single) {
                    return (t("汇报主持词", "Presentation Script"), customItemScript, true)
                }
            }
        } else {
            let customItemScript = item.hostScript.trimmingCharacters(in: .whitespacesAndNewlines)
            if !customItemScript.isEmpty {
                return (t("本环节主持词", "Host Script"), customItemScript, true)
            }
        }

        let items = activeSession.items
        let itemIndex = slot.itemIndex ?? 0
        let nextItem = (itemIndex + 1 < items.count) ? items[itemIndex + 1] : nil
        let team = currentReviewerDisplayText

        switch slot.kind {
        case .gap(_, let toItem, _):
            return (
                "转场口播参考",
                "下面请点评团队（\(team)）移步【\(toItem.roomName)】会议室，即将进入「\(toItem.title)」，请【\(toItem.roomName)】团队提前打开汇报材料。",
                false
            )

        case .phase(_, _, _, let phase):
            switch phase.kind {
            case .discuss:
                return (
                    "讨论阶段口播",
                    "请【\(item.roomName)】团队抓紧最后时间凝聚「\(item.title)」核心结论，讨论结束后我们将立刻邀请点评团队进场。",
                    false
                )
            case .enter:
                return (
                    "进场邀请口播",
                    "欢迎点评团队（\(team)）进入【\(item.roomName)】会议室！下面即将开始「\(item.title)」，请【\(item.roomName)】汇报人准备就绪。",
                    false
                )
            case .report:
                return (
                    "汇报开场口播",
                    "下面有请【\(item.roomName)】团队就「\(item.title)」进行 \(phase.compactDurationText) 汇报，时间结束前我会提前提醒收尾，请开始。",
                    false
                )
            case .review:
                return (
                    "邀请点评口播",
                    "感谢【\(item.roomName)】团队的汇报！下面进入 \(phase.compactDurationText) 点评环节，有请点评嘉宾（\(team)）针对「\(item.title)」给出点评与建议。",
                    false
                )
            case .exit, .flex:
                if let nItem = nextItem, nItem.roomName != item.roomName {
                    return (
                        "离场换场口播",
                        "感谢各位嘉宾的精彩点评！时间关系，本环节先到这里，下面有请点评嘉宾（\(team)）移步【\(nItem.roomName)】，继续「\(nItem.title)」。",
                        false
                    )
                } else if let nItem = nextItem {
                    return (
                        "原室衔接口播",
                        "感谢各位嘉宾点评！请各位留在【\(item.roomName)】不用换场，下面我们直接进入「\(nItem.title)」。",
                        false
                    )
                } else {
                    return (
                        "收尾口播参考",
                        "感谢各位嘉宾（\(team)）的精彩点评与指导，也感谢【\(item.roomName)】团队的分享，本场会议圆满结束！",
                        false
                    )
                }
            default:
                if item.title.contains("开场") {
                    return (
                        "开场口播参考",
                        "各位嘉宾、各位参会者大家好！欢迎来到【\(item.roomName)】，请大家按既定议程节奏推进，下面正式开场。",
                        false
                    )
                } else if item.title.contains("总结") {
                    return (
                        "总结口播参考",
                        "感谢【\(item.roomName)】团队的全程参与，下面进入总结环节，有请各位嘉宾对核心结论与后续行动做总结。",
                        false
                    )
                }
                return (
                    "环节口播参考",
                    "现在进入【\(item.roomName)】「\(item.title)」（\(phase.compactDurationText)），请相关负责人按节奏推进。",
                    false
                )
            }
        }
    }

    /// Index of the agenda item whose host script is currently shown/edited in the floating HUD.
    var activeHostScriptItemIndex: Int? {
        let items = activeSession.items
        guard !items.isEmpty else { return nil }
        if let slot = currentSlot {
            if let idx = slot.itemIndex, items.indices.contains(idx) {
                return idx
            }
            if case .gap(_, let toItem, _) = slot.kind,
               let idx = items.firstIndex(where: { $0.id == toItem.id }) {
                return idx
            }
        }
        return 0
    }

    /// The actual running/current item ID on the active timer timeline (ignoring HUD preview)
    var liveRunningItemID: UUID? {
        guard let idx = activeHostScriptItemIndex, activeSession.items.indices.contains(idx) else { return nil }
        return activeSession.items[idx].id
    }

    /// Resolved preview target when inspecting another item in the HUD without interrupting the active timer
    var previewedSessionAndItem: (session: MeetingSession, sessionIndex: Int, item: AgendaItem, itemIndex: Int, phaseIndex: Int?)? {
        guard let target = hudPreviewTarget,
              let sIdx = sessions.firstIndex(where: { $0.id == target.sessionID }),
              let iIdx = sessions[sIdx].items.firstIndex(where: { $0.id == target.itemID }) else {
            return nil
        }
        let session = sessions[sIdx]
        let item = session.items[iIdx]
        let resolvedPhaseIdx: Int?
        if item.phases.count > 1 {
            if let pid = target.phaseID, let pIdx = item.phases.firstIndex(where: { $0.id == pid }) {
                resolvedPhaseIdx = pIdx
            } else {
                resolvedPhaseIdx = 0
            }
        } else {
            resolvedPhaseIdx = nil
        }
        return (session, sIdx, item, iIdx, resolvedPhaseIdx)
    }

    var isPreviewingOtherItem: Bool {
        previewedSessionAndItem != nil
    }

    /// Preview an item (or sub-phase) in the Floating HUD without interrupting the running countdown timer.
    func previewInHUD(sessionID: UUID, itemID: UUID, phaseID: UUID? = nil) {
        if sessionID == activeSessionID && itemID == liveRunningItemID {
            if let slot = currentSlot, case .phase(_, let pIdx, let item, _) = slot.kind {
                if phaseID == nil || (item.phases.indices.contains(pIdx) && item.phases[pIdx].id == phaseID) {
                    hudPreviewTarget = nil
                    return
                }
            } else if phaseID == nil {
                hudPreviewTarget = nil
                return
            }
        }
        hudPreviewTarget = HUDPreviewTarget(sessionID: sessionID, itemID: itemID, phaseID: phaseID)
    }

    func clearHUDPreview() {
        hudPreviewTarget = nil
    }

    var activeHostScriptItemID: UUID? {
        if let preview = previewedSessionAndItem {
            return preview.item.id
        }
        return liveRunningItemID
    }

    var activeHostScriptSessionID: UUID {
        if let preview = previewedSessionAndItem {
            return preview.session.id
        }
        return activeSessionID
    }

    var currentHostScriptEditorKey: String {
        if let preview = previewedSessionAndItem {
            let phaseKey = preview.phaseIndex.map { preview.item.phases[$0].id.uuidString } ?? "single"
            return "preview-\(preview.session.id.uuidString)-\(preview.item.id.uuidString)-\(phaseKey)"
        }
        let slotKey = currentSlot?.id ?? "idle-\(activeHostScriptItemIndex ?? -1)"
        return "\(activeSessionID.uuidString)-\(slotKey)"
    }

    var currentActionNoteEditorKey: String {
        if let preview = previewedSessionAndItem {
            return "preview-note-\(preview.session.id.uuidString)-\(preview.item.id.uuidString)"
        }
        let itemKey: String
        if let idx = activeHostScriptItemIndex, activeSession.items.indices.contains(idx) {
            itemKey = activeSession.items[idx].id.uuidString
        } else {
            itemKey = "none"
        }
        return "note-\(activeSessionID.uuidString)-\(itemKey)"
    }

    var currentEditableHostScript: String {
        if let preview = previewedSessionAndItem {
            let item = preview.item
            if let pIdx = preview.phaseIndex, item.phases.indices.contains(pIdx), item.phases.count > 1 {
                let phase = item.phases[pIdx]
                if !phase.customNextHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return phase.customNextHint
                }
                if (phase.kind == .report || phase.kind == .single) &&
                   !item.hostScript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return item.hostScript
                }
                return ""
            } else {
                if !item.hostScript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return item.hostScript
                }
                if let firstHint = item.phases.first?.customNextHint,
                   !firstHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return firstHint
                }
                return ""
            }
        }
        if let slot = currentSlot,
           case .phase(let itemIdx, let phaseIdx, _, _) = slot.kind,
           activeSession.items.indices.contains(itemIdx),
           activeSession.items[itemIdx].phases.indices.contains(phaseIdx) {
            let item = activeSession.items[itemIdx]
            let phase = item.phases[phaseIdx]
            if item.phases.count <= 1 {
                if !item.hostScript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return item.hostScript
                }
                if !phase.customNextHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return phase.customNextHint
                }
            } else {
                if !phase.customNextHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return phase.customNextHint
                }
                if (phase.kind == .report || phase.kind == .single) &&
                   !item.hostScript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return item.hostScript
                }
            }
            return liveTeleprompterInfo.text
        }
        if let idx = activeHostScriptItemIndex, activeSession.items.indices.contains(idx) {
            let custom = activeSession.items[idx].hostScript
            if !custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return custom
            }
        }
        return liveTeleprompterInfo.text
    }

    func updateCurrentHostScript(_ newText: String) {
        if let preview = previewedSessionAndItem {
            let sIdx = preview.sessionIndex
            let iIdx = preview.itemIndex
            if let pIdx = preview.phaseIndex,
               sessions[sIdx].items[iIdx].phases.indices.contains(pIdx),
               sessions[sIdx].items[iIdx].phases.count > 1 {
                if sessions[sIdx].items[iIdx].phases[pIdx].customNextHint != newText {
                    sessions[sIdx].items[iIdx].phases[pIdx].customNextHint = newText
                    lastHUDEditTick += 1
                    saveSessions()
                }
                return
            }
            var changed = false
            if sessions[sIdx].items[iIdx].hostScript != newText {
                sessions[sIdx].items[iIdx].hostScript = newText
                changed = true
            }
            if sessions[sIdx].items[iIdx].phases.count == 1,
               !sessions[sIdx].items[iIdx].phases[0].customNextHint.isEmpty {
                sessions[sIdx].items[iIdx].phases[0].customNextHint = ""
                changed = true
            }
            if changed {
                lastHUDEditTick += 1
                saveSessions()
            }
            return
        }

        guard let sIdx = sessions.firstIndex(where: { $0.id == activeSessionID }) else { return }

        // Multi-phase item: save edits to the active sub-phase so each sub-phase keeps its own script
        if let slot = currentSlot,
           case .phase(let itemIdx, let phaseIdx, _, _) = slot.kind,
           sessions[sIdx].items.indices.contains(itemIdx),
           sessions[sIdx].items[itemIdx].phases.indices.contains(phaseIdx),
           sessions[sIdx].items[itemIdx].phases.count > 1 {
            if sessions[sIdx].items[itemIdx].phases[phaseIdx].customNextHint != newText {
                sessions[sIdx].items[itemIdx].phases[phaseIdx].customNextHint = newText
                lastHUDEditTick += 1
                saveSessions()
            }
            return
        }

        // Single-phase item or gap: save to item.hostScript and clear legacy phase[0].customNextHint to avoid conflicts
        guard let iIdx = activeHostScriptItemIndex,
              sessions[sIdx].items.indices.contains(iIdx) else {
            return
        }
        var changed = false
        if sessions[sIdx].items[iIdx].hostScript != newText {
            sessions[sIdx].items[iIdx].hostScript = newText
            changed = true
        }
        if sessions[sIdx].items[iIdx].phases.count == 1,
           !sessions[sIdx].items[iIdx].phases[0].customNextHint.isEmpty {
            sessions[sIdx].items[iIdx].phases[0].customNextHint = ""
            changed = true
        }
        if changed {
            lastHUDEditTick += 1
            saveSessions()
        }
    }

    var currentEditableActionNote: String {
        if let preview = previewedSessionAndItem {
            return preview.item.actionNote
        }
        guard let idx = activeHostScriptItemIndex,
              activeSession.items.indices.contains(idx) else {
            return generalNoteText
        }
        return activeSession.items[idx].actionNote
    }

    func updateCurrentActionNote(_ newText: String) {
        if let preview = previewedSessionAndItem {
            let sIdx = preview.sessionIndex
            let iIdx = preview.itemIndex
            if sessions[sIdx].items[iIdx].actionNote != newText {
                sessions[sIdx].items[iIdx].actionNote = newText
                lastHUDEditTick += 1
                saveSessions()
            }
            return
        }
        guard let sIdx = sessions.firstIndex(where: { $0.id == activeSessionID }),
              let iIdx = activeHostScriptItemIndex,
              sessions[sIdx].items.indices.contains(iIdx) else {
            if generalNoteText != newText {
                generalNoteText = newText
            }
            return
        }
        if sessions[sIdx].items[iIdx].actionNote != newText {
            sessions[sIdx].items[iIdx].actionNote = newText
            lastHUDEditTick += 1
            saveSessions()
        }
    }

    func generateHostScript(kind: HostScriptKind = .contextual, for itemOverride: AgendaItem? = nil) -> String {
        let items = activeSession.items
        let targetItem: AgendaItem? = itemOverride ?? currentSlot?.agendaItem ?? items.first
        guard let item = targetItem else {
            return "【主持提醒】当前暂无议程。"
        }

        let itemIndex = items.firstIndex(where: { $0.id == item.id }) ?? 0
        let nextItem = (itemIndex + 1 < items.count) ? items[itemIndex + 1] : nil
        let reviewers = activeSession.effectiveReviewers(for: item)
        let teamText = reviewers.isEmpty ? "点评团队" : "点评团队（\(reviewers.joined(separator: "、"))）"

        if kind == .contextual,
           itemOverride == nil,
           let slot = currentSlot,
           case .phase(_, _, _, let phase) = slot.kind {
            let customHint = phase.customNextHint.trimmingCharacters(in: .whitespacesAndNewlines)
            if !customHint.isEmpty {
                return customHint
            }
        }

        let resolvedKind: HostScriptKind = {
            if kind != .contextual { return kind }
            if preStartSeconds != nil { return .enter }
            guard let slot = currentSlot else { return .enter }
            switch slot.kind {
            case .gap:
                return .enter
            case .phase(_, _, _, let phase):
                switch phase.kind {
                case .discuss, .enter: return .enter
                case .report, .review: return .review
                case .exit, .flex:     return .exit
                default:               return .enter
                }
            }
        }()

        switch resolvedKind {
        case .roster:
            return reviewers.isEmpty ? PresetSchedules.defaultReviewerTeamDisplay : reviewers.joined(separator: "、")

        case .enter:
            let custom = item.customEnterNote.trimmingCharacters(in: .whitespacesAndNewlines)
            if !custom.isEmpty {
                return "【进场提醒】\(custom)｜\(teamText)"
            }
            let shiftedStart = TimeFormatting.formatClock(secondsFromMidnight: item.plannedStartSeconds + cascadeShiftSeconds)
            return "【进场提醒】请\(teamText)进入【\(item.roomName)】会议室，准备听取「\(item.title)」（计划 \(shiftedStart) 开始）。"

        case .review:
            let reviewPhase = item.phases.first(where: { $0.kind == .review })
            let durationNote = reviewPhase.map { "，本段点评约 \($0.compactDurationText)" } ?? ""
            return "【点评提醒】【\(item.roomName)】「\(item.title)」进入点评环节，请\(teamText)进行点评指导\(durationNote)。"

        case .exit:
            let custom = item.customExitNote.trimmingCharacters(in: .whitespacesAndNewlines)
            if !custom.isEmpty {
                return "【离场提醒】\(custom)｜\(teamText)"
            }
            guard let nItem = nextItem else {
                return "【结束提醒】【\(item.roomName)】「\(item.title)」即将结束，感谢\(teamText)全程指导，本场会议圆满完成！"
            }
            if nItem.roomName == item.roomName {
                return "【留守提醒】请\(teamText)留在【\(item.roomName)】会议室，无需换场，直接进入下一环节「\(nItem.title)」。"
            } else {
                let nextStart = TimeFormatting.formatClock(secondsFromMidnight: nItem.plannedStartSeconds + cascadeShiftSeconds)
                return "【离场换场提醒】请\(teamText)离开【\(item.roomName)】会议室，前往【\(nItem.roomName)】会议室，下一环节「\(nItem.title)」（计划 \(nextStart) 开始）。"
            }

        case .contextual:
            return generateHostScript(kind: .enter, for: item)
        }
    }

    func copyScriptToClipboard(_ kind: HostScriptKind = .contextual, for itemOverride: AgendaItem? = nil) {
        let text = generateHostScript(kind: kind, for: itemOverride)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)

        let label: String
        switch kind {
        case .contextual: label = "已复制\(contextualCopyButtonTitle)"
        case .enter:      label = "已复制进场话术"
        case .review:     label = "已复制点评话术"
        case .exit:       label = "已复制离场话术"
        case .roster:     label = "已复制嘉宾名单"
        }
        showCopiedFeedback(label)
    }

    func showCopiedFeedback(_ message: String) {
        copyFeedbackWorkItem?.cancel()
        lastCopiedFeedback = message
        let work = DispatchWorkItem { [weak self] in
            self?.lastCopiedFeedback = nil
        }
        copyFeedbackWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }

    private func triggerPhaseFlash() {
        flashResetWorkItem?.cancel()
        phaseFlashActive = true
        let work = DispatchWorkItem { [weak self] in
            self?.phaseFlashActive = false
        }
        flashResetWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    // MARK: - Intelligent Next Step Computation

    var nextStepInfo: NextStepInfo {
        if isFinished {
            return NextStepInfo(badge: "完成", headline: "本场全部环节已结束", targetRoom: nil, isUrgentAction: false)
        }
        if let pre = preStartSeconds, let firstItem = activeSession.items.first {
            let note = firstItem.customEnterNote.isEmpty
                ? "请引导点评团队进入【\(firstItem.roomName)】准备「\(firstItem.title)」"
                : firstItem.customEnterNote
            return NextStepInfo(
                badge: "即将开场",
                headline: "\(note)（距开始 \(TimeFormatting.formatCountdown(pre))）",
                targetRoom: firstItem.roomName,
                isUrgentAction: pre <= 120
            )
        }

        guard let current = currentSlot else {
            return NextStepInfo(badge: "待机", headline: "点击「同步当前时间」或「从头演练」开始", targetRoom: nil, isUrgentAction: false)
        }

        switch current.kind {
        case .gap(_, let toItem, _):
            let custom = toItem.customEnterNote.trimmingCharacters(in: .whitespacesAndNewlines)
            let text = custom.isEmpty
                ? "请带点评团队进入【\(toItem.roomName)】会议室，准备「\(toItem.title)」"
                : custom
            return NextStepInfo(badge: "引导进场", headline: text, targetRoom: toItem.roomName, isUrgentAction: true)

        case .phase(let itemIndex, let phaseIndex, let item, let phase):
            let customHint = phase.customNextHint.trimmingCharacters(in: .whitespacesAndNewlines)
            if !customHint.isEmpty {
                return NextStepInfo(badge: t("自定义提醒", "Custom Cue"), headline: customHint, targetRoom: nil, isUrgentAction: phase.kind.isTransitionPhase)
            }

            let items = activeSession.items
            let nextItem = (itemIndex + 1 < items.count) ? items[itemIndex + 1] : nil
            let hasNextPhaseInSameItem = (phaseIndex + 1 < item.phases.count)

            // 1. Inside 5-step pipeline or multi-phase item
            if hasNextPhaseInSameItem {
                let nextPhase = item.phases[phaseIndex + 1]
                switch phase.kind {
                case .discuss:
                    return NextStepInfo(
                        badge: "准备进场",
                        headline: "讨论收尾 → 随后进入「\(nextPhase.label)」（\(nextPhase.compactDurationText)），邀请点评团队进入【\(item.roomName)】",
                        targetRoom: item.roomName,
                        isUrgentAction: remainingSeconds <= phase.warningLeadSeconds
                    )
                case .enter:
                    return NextStepInfo(
                        badge: "引导进场",
                        headline: "请点评团队进入【\(item.roomName)】就座 → 随后开始「\(nextPhase.label)」（\(nextPhase.compactDurationText)）",
                        targetRoom: item.roomName,
                        isUrgentAction: true
                    )
                case .report:
                    return NextStepInfo(
                        badge: "准备点评",
                        headline: "汇报进行中 → 随后进入「\(nextPhase.label)」（\(nextPhase.compactDurationText)），提醒发言人控时收尾",
                        targetRoom: nil,
                        isUrgentAction: remainingSeconds <= phase.warningLeadSeconds
                    )
                case .review:
                    if nextPhase.kind == .exit || nextPhase.kind == .flex {
                        if let nItem = nextItem, nItem.roomName != item.roomName {
                            return NextStepInfo(
                                badge: "准备离场",
                                headline: "点评收尾 → 随后「\(nextPhase.label)」(\(nextPhase.compactDurationText))，请点评团队转场前往【\(nItem.roomName)】",
                                targetRoom: nItem.roomName,
                                isUrgentAction: remainingSeconds <= phase.warningLeadSeconds
                            )
                        } else if let nItem = nextItem {
                            return NextStepInfo(
                                badge: "留守衔接",
                                headline: "点评收尾 → 随后留在【\(item.roomName)】直接进入「\(nItem.title)」",
                                targetRoom: item.roomName,
                                isUrgentAction: false
                            )
                        }
                    }
                    return NextStepInfo(
                        badge: "下阶段",
                        headline: "随后进入「\(nextPhase.label)」（\(nextPhase.compactDurationText)）",
                        targetRoom: nil,
                        isUrgentAction: false
                    )
                default:
                    return NextStepInfo(
                        badge: "下阶段",
                        headline: "随后进入「\(nextPhase.label)」（\(nextPhase.compactDurationText)）· 提醒发言人收尾",
                        targetRoom: nil,
                        isUrgentAction: false
                    )
                }
            }

            // 2. Last phase of current item (typically .exit, .flex, or .single)
            guard let nItem = nextItem else {
                return NextStepInfo(badge: "收尾", headline: "本环节为最后一项，结束后本场会议圆满完成", targetRoom: nil, isUrgentAction: false)
            }

            let customExit = item.customExitNote.trimmingCharacters(in: .whitespacesAndNewlines)
            if !customExit.isEmpty {
                return NextStepInfo(badge: "离场提示", headline: customExit, targetRoom: nItem.roomName, isUrgentAction: true)
            }

            if nItem.roomName == item.roomName {
                return NextStepInfo(
                    badge: "留守原室",
                    headline: "点评团队留在【\(item.roomName)】，无需转场，直接进入「\(nItem.title)」",
                    targetRoom: item.roomName,
                    isUrgentAction: false
                )
            } else {
                let gapSec = max(0, nItem.plannedStartSeconds - item.plannedHardEndSeconds)
                if phase.kind == .exit || phase.kind == .flex {
                    if gapSec == 0 {
                        return NextStepInfo(
                            badge: "立即离场",
                            headline: "请点评团队离开【\(item.roomName)】，立刻前往【\(nItem.roomName)】听取「\(nItem.title)」",
                            targetRoom: nItem.roomName,
                            isUrgentAction: true
                        )
                    } else {
                        return NextStepInfo(
                            badge: "引导离场",
                            headline: "请点评团队离开【\(item.roomName)】，\(gapSec / 60) 分钟后在【\(nItem.roomName)】开始「\(nItem.title)」",
                            targetRoom: nItem.roomName,
                            isUrgentAction: true
                        )
                    }
                } else {
                    if gapSec == 0 {
                        return NextStepInfo(
                            badge: "零间隙换场",
                            headline: "结束后立刻请点评团队离开【\(item.roomName)】，转去【\(nItem.roomName)】听取「\(nItem.title)」",
                            targetRoom: nItem.roomName,
                            isUrgentAction: true
                        )
                    } else {
                        return NextStepInfo(
                            badge: "随后换场",
                            headline: "结束后请点评团队离场，\(gapSec / 60) 分钟转场至【\(nItem.roomName)】「\(nItem.title)」",
                            targetRoom: nItem.roomName,
                            isUrgentAction: remainingSeconds <= phase.warningLeadSeconds
                        )
                    }
                }
            }
        }
    }

    // MARK: - Menu Bar Summary

    var menuBarTitle: String {
        if isFinished {
            return "✓ 会议已结束"
        }
        if let pre = preStartSeconds, let first = activeSession.items.first {
            return "距\(first.roomShortName)·\(first.title) \(TimeFormatting.formatCountdown(pre))"
        }
        guard hasStarted, let slot = currentSlot else {
            return "主持计时"
        }
        let countdown = TimeFormatting.formatCountdown(remainingSeconds)
        let prefix: String
        if alertLevel == .overtime {
            prefix = "🔴 "
        } else if alertLevel == .flexTransition {
            prefix = "🟠 "
        } else if alertLevel == .warning {
            prefix = "🟡 "
        } else {
            prefix = ""
        }

        if slot.isGap {
            return "\(prefix)转→\(slot.roomShortName) \(countdown)"
        }
        let shortTitle = slot.title.count > 4 ? String(slot.title.prefix(2)) : slot.title
        return "\(prefix)\(slot.roomShortName)·\(shortTitle) \(slot.phaseLabel) \(countdown)"
    }

    // MARK: - Controls

    func selectSession(_ id: UUID) {
        guard sessions.contains(where: { $0.id == id }) else { return }
        hudPreviewTarget = nil
        activeSessionID = id
        isRunning = false
        hasStarted = false
        isFinished = false
        preStartSeconds = nil
        cascadeShiftSeconds = 0
        prepareFirstSlot()
    }

    func prepareFirstSlot() {
        let slots = timelineSlots
        currentSlotIndex = 0
        playedWarningForSlotID = nil
        playedOvertimeForSlotID = nil
        if let first = slots.first {
            currentSlotEffectiveDuration = first.plannedDurationSeconds
            remainingSeconds = first.plannedDurationSeconds
        } else {
            currentSlotEffectiveDuration = 0
            remainingSeconds = 0
        }
    }

    /// Sync immediately to real wall clock (auto-switches to an active/upcoming session if current one already ended)
    func startLiveSync() {
        hudPreviewTarget = nil
        isRehearsalMode = false
        speedMultiplier = 1
        isFinished = false
        preStartSeconds = nil
        cascadeShiftSeconds = 0

        let nowSec = currentSecondsFromMidnight()

        // If the currently selected session has already ended today, auto-switch to an active or upcoming session
        let currentSlots = timelineSlots
        if let currentLast = currentSlots.last, nowSec >= currentLast.plannedEndSeconds {
            if let better = bestSessionForCurrentTime(), better.id != activeSessionID {
                let betterSlots = buildTimeline(for: better)
                if let betterLast = betterSlots.last, nowSec < betterLast.plannedEndSeconds {
                    activeSessionID = better.id
                }
            }
        }

        let slots = timelineSlots
        guard let first = slots.first, let last = slots.last else { return }

        if nowSec < first.plannedStartSeconds {
            hasStarted = true
            preStartSeconds = first.plannedStartSeconds - nowSec
            currentSlotIndex = 0
            currentSlotEffectiveDuration = first.plannedDurationSeconds
            remainingSeconds = first.plannedDurationSeconds
            isRunning = true
            return
        }

        if nowSec >= last.plannedEndSeconds {
            hasStarted = true
            isFinished = true
            isRunning = false
            return
        }

        for (idx, slot) in slots.enumerated() {
            if nowSec >= slot.plannedStartSeconds && nowSec < slot.plannedEndSeconds {
                currentSlotIndex = idx
                currentSlotEffectiveDuration = slot.plannedDurationSeconds
                remainingSeconds = slot.plannedEndSeconds - nowSec
                hasStarted = true
                isRunning = true
                playedWarningForSlotID = nil
                playedOvertimeForSlotID = nil
                return
            }
        }
    }

    /// Start rehearsal from slot 0 (or any chosen item index)
    func startFromItem(itemIndex: Int, rehearsal: Bool = true) {
        hudPreviewTarget = nil
        let slots = timelineSlots
        if let slotIdx = slots.firstIndex(where: {
            if case .phase(let idx, let pIdx, _, _) = $0.kind {
                return idx == itemIndex && pIdx == 0
            }
            return false
        }) {
            isRehearsalMode = rehearsal
            if !rehearsal { speedMultiplier = 1 }
            preStartSeconds = nil
            isFinished = false
            hasStarted = true
            jumpToSlot(slotIdx, playSound: false)
            isRunning = true
        }
    }

    /// Jump directly to a specific sub-phase inside an item (used by 5-step pipeline stepper clicks)
    func jumpToPhase(itemIndex: Int, phaseIndex: Int) {
        hudPreviewTarget = nil
        let slots = timelineSlots
        if let slotIdx = slots.firstIndex(where: {
            if case .phase(let idx, let pIdx, _, _) = $0.kind {
                return idx == itemIndex && pIdx == phaseIndex
            }
            return false
        }) {
            preStartSeconds = nil
            jumpToSlot(slotIdx, playSound: true)
        }
    }

    func togglePlayPause() {
        if isFinished {
            startFromItem(itemIndex: 0, rehearsal: isRehearsalMode)
            return
        }
        if !hasStarted {
            hasStarted = true
            isRehearsalMode = true
            isRunning = true
            return
        }
        isRunning.toggle()
    }

    func addTime(seconds: Int) {
        guard hasStarted, !isFinished else { return }
        if let pre = preStartSeconds {
            preStartSeconds = max(0, pre + seconds)
            return
        }
        remainingSeconds += seconds
        currentSlotEffectiveDuration = max(currentSlotEffectiveDuration, remainingSeconds)
        if cascadeDelay {
            cascadeShiftSeconds += seconds
        }
        if remainingSeconds > (currentSlot?.warningLeadSeconds ?? 60) {
            playedWarningForSlotID = nil
        }
        if remainingSeconds > 0 {
            playedOvertimeForSlotID = nil
        }
    }

    func resetCascadeShift() {
        cascadeShiftSeconds = 0
    }

    func nextStage() {
        hudPreviewTarget = nil
        if preStartSeconds != nil {
            preStartSeconds = nil
            jumpToSlot(0, playSound: true)
            return
        }
        let slots = timelineSlots
        let nextIdx = currentSlotIndex + 1
        if nextIdx < slots.count {
            jumpToSlot(nextIdx, playSound: true)
        } else {
            isFinished = true
            isRunning = false
            SoundManager.shared.play(.roomSwitch)
        }
    }

    func previousStage() {
        hudPreviewTarget = nil
        if isFinished {
            isFinished = false
            let lastIdx = max(0, timelineSlots.count - 1)
            jumpToSlot(lastIdx, playSound: false)
            return
        }
        let prevIdx = max(0, currentSlotIndex - 1)
        jumpToSlot(prevIdx, playSound: false)
    }

    func jumpToSlot(_ index: Int, playSound: Bool) {
        let slots = timelineSlots
        guard index >= 0 && index < slots.count else { return }
        let slot = slots[index]
        currentSlotIndex = index
        currentSlotEffectiveDuration = slot.plannedDurationSeconds
        remainingSeconds = slot.plannedDurationSeconds
        playedWarningForSlotID = nil
        playedOvertimeForSlotID = nil
        isFinished = false
        hasStarted = true

        if playSound {
            triggerPhaseFlash()
            if slot.isGap || slot.isFlex || slot.phaseKind == .exit {
                SoundManager.shared.play(.roomSwitch)
            } else if slot.phaseKind == .enter {
                SoundManager.shared.play(.enterRoom)
            } else {
                SoundManager.shared.play(.phaseChange)
            }
        }
    }

    // MARK: - Ticker

    private func startTicker() {
        timerCancellable = Timer.publish(every: 0.25, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.tick(dt: 0.25)
            }
    }

    private func tick(dt: Double) {
        guard isRunning, !isFinished else { return }
        let effectiveSpeed = isRehearsalMode ? Double(speedMultiplier) : 1.0
        tickAccumulator += dt * effectiveSpeed

        while tickAccumulator >= 1.0 {
            tickAccumulator -= 1.0
            advanceOneSecond()
        }
    }

    private func advanceOneSecond() {
        if let pre = preStartSeconds {
            if pre <= 1 {
                preStartSeconds = nil
                jumpToSlot(0, playSound: true)
            } else {
                preStartSeconds = pre - 1
                if pre - 1 == 120 || pre - 1 == 60 {
                    SoundManager.shared.play(.warning)
                }
            }
            return
        }

        guard let slot = currentSlot else { return }
        remainingSeconds -= 1

        // Warning chime when crossing warning threshold
        if remainingSeconds == slot.warningLeadSeconds && playedWarningForSlotID != slot.id {
            playedWarningForSlotID = slot.id
            SoundManager.shared.play(.warning)
        }

        // Reaching zero
        if remainingSeconds == 0 {
            if autoAdvance {
                let slots = timelineSlots
                if currentSlotIndex + 1 < slots.count {
                    jumpToSlot(currentSlotIndex + 1, playSound: true)
                } else {
                    isFinished = true
                    isRunning = false
                    SoundManager.shared.play(.roomSwitch)
                }
            } else {
                if playedOvertimeForSlotID != slot.id {
                    playedOvertimeForSlotID = slot.id
                    SoundManager.shared.play(.overtime)
                }
            }
        } else if remainingSeconds < 0 && remainingSeconds % 30 == 0 {
            // Gentle reminder every 30s of overtime
            SoundManager.shared.play(.overtime)
        }
    }

    private func currentSecondsFromMidnight() -> Int {
        let comps = Calendar.current.dateComponents([.hour, .minute, .second], from: Date())
        return (comps.hour ?? 0) * 3600 + (comps.minute ?? 0) * 60 + (comps.second ?? 0)
    }

    // MARK: - Meeting & Session CRUD & Import/Export

    var meetingNames: [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for s in sessions {
            let m = s.resolvedMeetingName
            if !seen.contains(m) {
                seen.insert(m)
                result.append(m)
            }
        }
        return result
    }

    func sessions(inMeeting meetingName: String) -> [MeetingSession] {
        sessions.filter { $0.resolvedMeetingName == meetingName }
    }

    func addNewMeeting(name: String? = nil, firstSessionName: String? = nil) -> MeetingSession {
        let baseName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let meetingTitle: String = {
            if let b = baseName, !b.isEmpty { return b }
            var idx = meetingNames.count + 1
            var candidate = t("新会议 \(idx)", "New Meeting \(idx)")
            while meetingNames.contains(candidate) {
                idx += 1
                candidate = t("新会议 \(idx)", "New Meeting \(idx)")
            }
            return candidate
        }()
        let sessionTitle = firstSessionName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? firstSessionName!
            : t("主会场 / 第一场", "Session 1")
        let newSession = MeetingSession(
            meetingName: meetingTitle,
            name: sessionTitle,
            subtitle: t("自定义议程", "Custom Agenda"),
            reviewerTeam: [],
            items: [
                AgendaItem(
                    roomName: t("主会场", "Main"),
                    roomShortName: t("主", "M"),
                    roomColorHex: "#059669",
                    title: t("开场 / 议题 1", "Opening / Topic 1"),
                    plannedStartMinutes: 9 * 60,
                    phases: [
                        SubPhase(kind: .single, label: t("开场", "Opening"), durationSeconds: 300, warningLeadSeconds: 60)
                    ]
                )
            ]
        )
        sessions.append(newSession)
        saveSessions()
        return newSession
    }

    func addNewSession(toMeeting meetingName: String? = nil) -> MeetingSession {
        let targetMeeting = meetingName ?? activeSession.resolvedMeetingName
        let countInMeeting = sessions(inMeeting: targetMeeting).count
        let newSession = MeetingSession(
            meetingName: targetMeeting,
            name: t("场次 \(countInMeeting + 1)", "Session \(countInMeeting + 1)"),
            subtitle: t("自定义议程", "Custom Agenda"),
            reviewerTeam: [],
            items: [
                AgendaItem(
                    roomName: t("主会场", "Main"),
                    roomShortName: t("主", "M"),
                    roomColorHex: "#059669",
                    title: t("议题 1", "Topic 1"),
                    plannedStartMinutes: 9 * 60,
                    phases: [
                        SubPhase(kind: .single, label: t("环节", "Stage"), durationSeconds: 600, warningLeadSeconds: 60)
                    ]
                )
            ]
        )
        sessions.append(newSession)
        saveSessions()
        return newSession
    }

    func renameMeeting(from oldName: String, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != oldName else { return }
        for idx in sessions.indices where sessions[idx].resolvedMeetingName == oldName {
            sessions[idx].meetingName = trimmed
        }
        saveSessions()
    }

    func deleteMeeting(named meetingName: String) {
        let remaining = sessions.filter { $0.resolvedMeetingName != meetingName }
        if remaining.isEmpty {
            return
        }
        sessions = remaining
        if !sessions.contains(where: { $0.id == activeSessionID }), let first = sessions.first {
            activeSessionID = first.id
            prepareFirstSlot()
        }
        saveSessions()
    }

    func updateSession(_ updated: MeetingSession) {
        if let idx = sessions.firstIndex(where: { $0.id == updated.id }) {
            sessions[idx] = updated
            saveSessions()
            if updated.id == activeSessionID {
                let slots = timelineSlots
                if currentSlotIndex >= slots.count {
                    prepareFirstSlot()
                }
            }
        }
    }

    func duplicateSession(_ session: MeetingSession) -> MeetingSession {
        var copy = session
        copy.id = UUID()
        copy.name = "\(session.name) (副本)"
        copy.items = session.items.map { item in
            var newItem = item
            newItem.id = UUID()
            newItem.phases = item.phases.map { p in
                var np = p
                np.id = UUID()
                return np
            }
            return newItem
        }
        sessions.append(copy)
        saveSessions()
        return copy
    }

    func deleteSession(_ id: UUID) {
        guard sessions.count > 1 else { return }
        sessions.removeAll { $0.id == id }
        if activeSessionID == id, let first = sessions.first {
            activeSessionID = first.id
            prepareFirstSlot()
        }
        saveSessions()
    }

    func exportJSON(session: MeetingSession) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(session)
    }

    func importJSON(data: Data) -> MeetingSession? {
        if let decoded = try? JSONDecoder().decode(MeetingSession.self, from: data) {
            var imported = decoded
            imported.id = UUID()
            sessions.append(imported)
            saveSessions()
            return imported
        }
        return nil
    }

    func importMarkdown(
        _ text: String,
        autoExpandFiveStep: Bool = false,
        activate: Bool = true,
        replaceMatchingNames: Bool = true
    ) -> MarkdownAgendaParser.ParseResult? {
        guard let result = MarkdownAgendaParser.parse(text, autoExpandFiveStep: autoExpandFiveStep) else {
            return nil
        }

        var importedSessions: [MeetingSession] = []
        for parsed in result.sessions {
            let normalizedName = parsed.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if replaceMatchingNames,
               let existingIdx = sessions.firstIndex(where: {
                   $0.name.trimmingCharacters(in: .whitespacesAndNewlines) == normalizedName
               }) {
                var updated = parsed
                updated.id = sessions[existingIdx].id
                sessions[existingIdx] = updated
                importedSessions.append(updated)
            } else {
                sessions.append(parsed)
                importedSessions.append(parsed)
            }
        }

        saveSessions()
        if let note = result.importedGeneralNote, !note.isEmpty {
            if generalNoteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                generalNoteText = note
            } else if !generalNoteText.contains(note) {
                generalNoteText += "\n\n" + note
            }
        }
        if activate, let first = importedSessions.first {
            selectSession(first.id)
        }
        return MarkdownAgendaParser.ParseResult(
            sessions: importedSessions,
            warnings: result.warnings,
            importedGeneralNote: result.importedGeneralNote
        )
    }

    func importFromClipboard(
        autoExpandFiveStep: Bool = false,
        activate: Bool = true,
        replaceMatchingNames: Bool = true
    ) -> MarkdownAgendaParser.ParseResult? {
        guard let str = NSPasteboard.general.string(forType: .string), !str.isEmpty else {
            return nil
        }
        return importMarkdown(
            str,
            autoExpandFiveStep: autoExpandFiveStep,
            activate: activate,
            replaceMatchingNames: replaceMatchingNames
        )
    }
}
