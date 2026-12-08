import Foundation
import SwiftUI

enum PhaseKind: String, Codable, CaseIterable, Identifiable {
    case discuss = "讨论"
    case enter = "进场"
    case report = "汇报"
    case review = "点评"
    case exit = "离场"
    case flex = "弹性"
    case single = "单段"
    case custom = "自定义"

    var id: String { rawValue }

    func localizedName(_ lang: AppLanguage) -> String {
        if lang == .zh { return rawValue }
        switch self {
        case .discuss: return "Discussion"
        case .enter:   return "Enter"
        case .report:  return "Presentation"
        case .review:  return "Q&A / Review"
        case .exit:    return "Exit"
        case .flex:    return "Buffer"
        case .single:  return "Stage"
        case .custom:  return "Custom"
        }
    }

    var shortBadgeColorHex: String {
        switch self {
        case .discuss: return "#6366F1"
        case .enter:   return "#0284C7"
        case .report:  return "#2563EB"
        case .review:  return "#7C3AED"
        case .exit:    return "#EA580C"
        case .flex:    return "#F97316"
        case .single:  return "#0D9488"
        case .custom:  return "#475569"
        }
    }

    var isTransitionPhase: Bool {
        self == .enter || self == .exit || self == .flex
    }
}

enum HUDDockPosition: String, Codable, CaseIterable, Identifiable {
    case left = "靠左"
    case center = "居中"
    case right = "靠右"

    var id: String { rawValue }

    func localizedName(_ lang: AppLanguage) -> String {
        if lang == .zh { return rawValue }
        switch self {
        case .left:   return "Left"
        case .center: return "Center"
        case .right:  return "Right"
        }
    }
}

struct CustomHostScript: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var title: String
    var content: String

    static let defaults: [CustomHostScript] = [
        CustomHostScript(
            title: "开场欢迎词",
            content: "各位嘉宾、各位参会者大家好，欢迎来到本次会议。请各位按议程节奏把控发言与交流时间，下面正式开始。"
        ),
        CustomHostScript(
            title: "控时收尾提醒",
            content: "【控时提醒】本环节剩余最后 1 分钟，请发言人抓紧总结核心结论，准备进入下一阶段。"
        ),
        CustomHostScript(
            title: "中场/转场提示",
            content: "【转场提示】请点评团队稍作休整并前往下一会议室，下一环节将准时开始，请汇报团队提前投屏就绪。"
        )
    ]
}

struct HostNotesStore: Codable, Equatable {
    var scripts: [CustomHostScript]
    var generalNote: String
}

struct SubPhase: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var kind: PhaseKind
    var label: String
    var durationSeconds: Int
    var warningLeadSeconds: Int = 60
    var customNextHint: String = ""

    var durationMinutes: Double {
        get { Double(durationSeconds) / 60.0 }
        set { durationSeconds = max(10, Int((newValue * 60.0).rounded())) }
    }

    var compactDurationText: String {
        if durationSeconds < 60 {
            return "\(durationSeconds)\""
        } else if durationSeconds % 60 == 0 {
            return "\(durationSeconds / 60)'"
        } else {
            let mins = Double(durationSeconds) / 60.0
            return String(format: "%.1f'", mins)
        }
    }
}

struct AgendaItem: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var roomName: String
    var roomShortName: String
    var roomColorHex: String
    var title: String
    /// Minutes from midnight, e.g. 08:45 = 525
    var plannedStartMinutes: Int
    var phases: [SubPhase]
    var reviewers: [String] = []
    var hostScript: String = ""
    var actionNote: String = ""
    var customExitNote: String = ""
    var customEnterNote: String = ""

    enum CodingKeys: String, CodingKey {
        case id, roomName, roomShortName, roomColorHex, title
        case plannedStartMinutes, phases, reviewers, hostScript, actionNote, customExitNote, customEnterNote
    }

    init(
        id: UUID = UUID(),
        roomName: String,
        roomShortName: String,
        roomColorHex: String,
        title: String,
        plannedStartMinutes: Int,
        phases: [SubPhase],
        reviewers: [String] = [],
        hostScript: String = "",
        actionNote: String = "",
        customExitNote: String = "",
        customEnterNote: String = ""
    ) {
        self.id = id
        self.roomName = roomName
        self.roomShortName = roomShortName
        self.roomColorHex = roomColorHex
        self.title = title
        self.plannedStartMinutes = plannedStartMinutes
        self.phases = phases
        self.reviewers = reviewers
        self.hostScript = hostScript
        self.actionNote = actionNote
        self.customExitNote = customExitNote
        self.customEnterNote = customEnterNote
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.roomName = try c.decode(String.self, forKey: .roomName)
        self.roomShortName = try c.decodeIfPresent(String.self, forKey: .roomShortName) ?? String(roomName.prefix(1))
        self.roomColorHex = try c.decodeIfPresent(String.self, forKey: .roomColorHex) ?? "#2563EB"
        self.title = try c.decode(String.self, forKey: .title)
        self.plannedStartMinutes = try c.decode(Int.self, forKey: .plannedStartMinutes)
        self.phases = try c.decode([SubPhase].self, forKey: .phases)
        self.reviewers = try c.decodeIfPresent([String].self, forKey: .reviewers) ?? []
        self.hostScript = try c.decodeIfPresent(String.self, forKey: .hostScript) ?? ""
        self.actionNote = try c.decodeIfPresent(String.self, forKey: .actionNote) ?? ""
        self.customExitNote = try c.decodeIfPresent(String.self, forKey: .customExitNote) ?? ""
        self.customEnterNote = try c.decodeIfPresent(String.self, forKey: .customEnterNote) ?? ""
    }

    var totalDurationSeconds: Int {
        phases.reduce(0) { $0 + $1.durationSeconds }
    }

    var coreDurationSeconds: Int {
        phases.filter { $0.kind != .flex && $0.kind != .exit }.reduce(0) { $0 + $1.durationSeconds }
    }

    var flexDurationSeconds: Int {
        phases.filter { $0.kind == .flex || $0.kind == .exit }.reduce(0) { $0 + $1.durationSeconds }
    }

    var plannedStartSeconds: Int {
        plannedStartMinutes * 60
    }

    var plannedHardEndSeconds: Int {
        plannedStartSeconds + totalDurationSeconds
    }

    var plannedCoreEndSeconds: Int {
        plannedStartSeconds + coreDurationSeconds
    }

    var formattedStartTime: String {
        TimeFormatting.formatClock(secondsFromMidnight: plannedStartSeconds)
    }

    var formattedCoreEndTime: String {
        TimeFormatting.formatClock(secondsFromMidnight: plannedCoreEndSeconds)
    }

    var formattedHardEndTime: String {
        TimeFormatting.formatClock(secondsFromMidnight: plannedHardEndSeconds)
    }
}

struct MeetingSession: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var meetingName: String = ""
    var name: String
    var subtitle: String
    var reviewerTeam: [String] = []
    var items: [AgendaItem]

    enum CodingKeys: String, CodingKey {
        case id, meetingName, name, subtitle, reviewerTeam, items
    }

    init(
        id: UUID = UUID(),
        meetingName: String = "",
        name: String,
        subtitle: String,
        reviewerTeam: [String] = [],
        items: [AgendaItem]
    ) {
        self.id = id
        self.meetingName = meetingName
        self.name = name
        self.subtitle = subtitle
        self.reviewerTeam = reviewerTeam
        self.items = items
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.meetingName = try c.decodeIfPresent(String.self, forKey: .meetingName) ?? ""
        self.name = try c.decode(String.self, forKey: .name)
        self.subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        self.reviewerTeam = try c.decodeIfPresent([String].self, forKey: .reviewerTeam) ?? []
        self.items = try c.decode([AgendaItem].self, forKey: .items)
    }

    var resolvedMeetingName: String {
        let trimmed = meetingName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "我的会议" : trimmed
    }

    func effectiveReviewers(for item: AgendaItem) -> [String] {
        let itemList = item.reviewers.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if !itemList.isEmpty { return itemList }
        return reviewerTeam.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}

struct RoomPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let shortName: String
    let colorHex: String

    static let defaults: [RoomPreset] = [
        RoomPreset(id: "room_a", name: "A会议室", shortName: "A", colorHex: "#2563EB"),
        RoomPreset(id: "room_b", name: "B会议室", shortName: "B", colorHex: "#0D9488"),
        RoomPreset(id: "room_c", name: "C会议室", shortName: "C", colorHex: "#D97706"),
        RoomPreset(id: "main_hall", name: "主会场", shortName: "主", colorHex: "#059669"),
        RoomPreset(id: "sub_hall", name: "分会场", shortName: "分", colorHex: "#7C3AED")
    ]

    static let fallbackPalette: [String] = [
        "#2563EB", "#0D9488", "#D97706", "#059669", "#7C3AED", "#DC2626", "#0284C7", "#DB2777"
    ]

    static func resolve(name: String, fallbackIndex: Int = 0) -> (name: String, short: String, hex: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let preset = defaults.first(where: { $0.name == trimmed || trimmed.contains($0.name) }) {
            return (trimmed, preset.shortName, preset.colorHex)
        }
        let hex = fallbackPalette[abs(fallbackIndex) % fallbackPalette.count]
        let short = trimmed.isEmpty ? "会" : String(trimmed.prefix(1))
        return (trimmed.isEmpty ? "主会场" : trimmed, short, hex)
    }
}

enum TimeFormatting {
    static func formatClock(secondsFromMidnight: Int) -> String {
        let clamped = ((secondsFromMidnight % 86400) + 86400) % 86400
        let h = clamped / 3600
        let m = (clamped % 3600) / 60
        return String(format: "%02d:%02d", h, m)
    }

    static func formatCountdown(_ seconds: Int) -> String {
        let isNegative = seconds < 0
        let absVal = abs(seconds)
        let h = absVal / 3600
        let m = (absVal % 3600) / 60
        let s = absVal % 60
        let prefix = isNegative ? "+" : ""
        if h > 0 {
            return String(format: "%@%d:%02d:%02d", prefix, h, m, s)
        }
        return String(format: "%@%02d:%02d", prefix, m, s)
    }

    static func parseClockToMinutes(_ text: String) -> Int? {
        let cleaned = text
            .replacingOccurrences(of: "：", with: ":")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = cleaned.split(separator: ":")
        guard parts.count == 2,
              let h = Int(parts[0]),
              let m = Int(parts[1]),
              (0...23).contains(h),
              (0...59).contains(m) else {
            return nil
        }
        return h * 60 + m
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (37, 99, 235)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}
