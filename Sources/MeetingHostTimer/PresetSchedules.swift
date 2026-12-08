import Foundation

enum PresetSchedules {
    static let currentPresetVersion = 4

    /// 默认嘉宾名单（留空，按需在编辑器或 Markdown 中填写）
    static let defaultReviewerTeam: [String] = []

    static var defaultReviewerTeamDisplay: String {
        defaultReviewerTeam.joined(separator: "、")
    }

    private static func makeRoom(_ name: String) -> (name: String, short: String, hex: String) {
        RoomPreset.resolve(name: name)
    }

    /// 兼容 5 步多阶段拆分的辅助方法（用于 9 列 Markdown 导入）
    static func makeFiveStepPhases(
        discussSec: Int,
        enterSec: Int,
        reportSec: Int,
        reviewSec: Int,
        exitSec: Int
    ) -> [SubPhase] {
        [
            SubPhase(kind: .discuss, label: "讨论", durationSeconds: max(10, discussSec), warningLeadSeconds: min(30, max(10, discussSec / 3))),
            SubPhase(kind: .enter,   label: "进场", durationSeconds: max(10, enterSec),   warningLeadSeconds: min(15, max(5, enterSec / 3))),
            SubPhase(kind: .report,  label: "汇报", durationSeconds: max(10, reportSec),  warningLeadSeconds: min(45, max(15, reportSec / 4))),
            SubPhase(kind: .review,  label: "点评", durationSeconds: max(10, reviewSec),  warningLeadSeconds: min(60, max(15, reviewSec / 4))),
            SubPhase(kind: .exit,    label: "离场", durationSeconds: max(10, exitSec),    warningLeadSeconds: min(15, max(5, exitSec / 3)))
        ]
    }

    /// 通用两阶段模板（汇报 + 点评 / Presentation + Review）
    static func makeReportAndQAPhases(
        reportSec: Int = 600,
        qaSec: Int = 300,
        reportScript: String = "",
        qaScript: String = "",
        language: AppLanguage = .zh
    ) -> [SubPhase] {
        [
            SubPhase(
                kind: .report,
                label: language == .en ? "Presentation" : "汇报",
                durationSeconds: max(30, reportSec),
                warningLeadSeconds: min(60, max(15, reportSec / 4)),
                customNextHint: reportScript
            ),
            SubPhase(
                kind: .review,
                label: language == .en ? "Review" : "点评",
                durationSeconds: max(30, qaSec),
                warningLeadSeconds: min(60, max(15, qaSec / 4)),
                customNextHint: qaScript
            )
        ]
    }

    private static func singleItem(
        room: String,
        shortOverride: String? = nil,
        colorOverride: String? = nil,
        title: String,
        startHHMM: String,
        minutes: Int,
        label: String,
        hostScript: String = ""
    ) -> AgendaItem {
        let r = makeRoom(room)
        let start = TimeFormatting.parseClockToMinutes(startHHMM) ?? 540
        return AgendaItem(
            roomName: r.name,
            roomShortName: shortOverride ?? r.short,
            roomColorHex: colorOverride ?? r.hex,
            title: title,
            plannedStartMinutes: start,
            phases: [
                SubPhase(kind: .single, label: label, durationSeconds: minutes * 60, warningLeadSeconds: 60)
            ],
            hostScript: hostScript
        )
    }

    static var morningSession: MeetingSession {
        let mainRoom = makeRoom("主会场")
        return MeetingSession(
            meetingName: "示例会议",
            name: "产品评审会 · 线上示例",
            subtitle: "09:30–10:30 · 4 环节 · 汇报 + 点评",
            reviewerTeam: [],
            items: [
                singleItem(
                    room: "主会场",
                    title: "开场与议程同步",
                    startHHMM: "09:30",
                    minutes: 5,
                    label: "开场",
                    hostScript: "各位好，欢迎参加今天的线上评审会。本次会议共两个核心议题，请发言人按倒计时把控节奏，每题结束后留出集中点评时间。"
                ),
                AgendaItem(
                    roomName: mainRoom.name,
                    roomShortName: mainRoom.short,
                    roomColorHex: mainRoom.hex,
                    title: "议题 1：核心方案演示",
                    plannedStartMinutes: TimeFormatting.parseClockToMinutes("09:35") ?? 575,
                    phases: makeReportAndQAPhases(
                        reportSec: 600,
                        qaSec: 600,
                        reportScript: "下面进入议题 1「核心方案演示」，汇报时长 10 分钟，请先给核心结论再展开细节。",
                        qaScript: "感谢演示，下面进入 10 分钟点评与讨论，欢迎各位嘉宾发表意见。",
                        language: .zh
                    )
                ),
                AgendaItem(
                    roomName: mainRoom.name,
                    roomShortName: mainRoom.short,
                    roomColorHex: mainRoom.hex,
                    title: "议题 2：里程碑与风险对齐",
                    plannedStartMinutes: TimeFormatting.parseClockToMinutes("09:55") ?? 595,
                    phases: makeReportAndQAPhases(
                        reportSec: 600,
                        qaSec: 600,
                        reportScript: "进入议题 2「里程碑与风险对齐」，汇报 10 分钟，请重点说明关键依赖与时间节点。",
                        qaScript: "进入 10 分钟点评与对齐，请确认各项风险的责任人与截止时间。",
                        language: .zh
                    )
                ),
                singleItem(
                    room: "主会场",
                    title: "行动项确认与总结",
                    startHHMM: "10:15",
                    minutes: 15,
                    label: "总结",
                    hostScript: "最后 15 分钟我们一起复核今天的结论与行动项，确认无误后会议结束，会后纪要同步群里。"
                )
            ]
        )
    }

    static var afternoonSession: MeetingSession {
        MeetingSession(
            meetingName: "示例会议",
            name: "团队周会 · 同步示例",
            subtitle: "14:00–14:45 · 4 环节 · 单段控时",
            reviewerTeam: [],
            items: [
                singleItem(
                    room: "主会场",
                    title: "开场同步",
                    startHHMM: "14:00",
                    minutes: 5,
                    label: "开场",
                    hostScript: "大家下午好，周会准时开始。今天 45 分钟，按上周进展、本周重点、卡点协同三个部分快速过一遍。"
                ),
                singleItem(room: "主会场", title: "上周进展回顾", startHHMM: "14:05", minutes: 15, label: "回顾"),
                singleItem(room: "主会场", title: "本周重点与卡点协同", startHHMM: "14:20", minutes: 15, label: "同步"),
                singleItem(room: "主会场", title: "Q&A 与收尾", startHHMM: "14:35", minutes: 10, label: "收尾")
            ]
        )
    }

    static var englishMorningSession: MeetingSession {
        MeetingSession(
            meetingName: "Demo Meetings",
            name: "Product Review · Online Demo",
            subtitle: "09:30–10:30 · 4 items · Presentation + Q&A",
            reviewerTeam: [],
            items: [
                singleItem(
                    room: "Main",
                    shortOverride: "M",
                    colorOverride: "#059669",
                    title: "Opening & Agenda",
                    startHHMM: "09:30",
                    minutes: 5,
                    label: "Opening",
                    hostScript: "Welcome everyone to today's product review. We have two core topics, each with 10 minutes for presentation and 10 minutes for Q&A."
                ),
                AgendaItem(
                    roomName: "Main",
                    roomShortName: "M",
                    roomColorHex: "#059669",
                    title: "Topic 1: Solution Demo",
                    plannedStartMinutes: TimeFormatting.parseClockToMinutes("09:35") ?? 575,
                    phases: makeReportAndQAPhases(
                        reportSec: 600,
                        qaSec: 600,
                        reportScript: "Moving into Topic 1: Solution Demo. You have 10 minutes — please lead with the core conclusion before diving into details.",
                        qaScript: "Thanks for the demo. We now have 10 minutes for Q&A — feel free to unmute or raise your hand.",
                        language: .en
                    )
                ),
                AgendaItem(
                    roomName: "Main",
                    roomShortName: "M",
                    roomColorHex: "#059669",
                    title: "Topic 2: Milestones & Risks",
                    plannedStartMinutes: TimeFormatting.parseClockToMinutes("09:55") ?? 595,
                    phases: makeReportAndQAPhases(
                        reportSec: 600,
                        qaSec: 600,
                        reportScript: "Next is Topic 2: Milestones & Risks. Please highlight key dependencies and target dates within 10 minutes.",
                        qaScript: "Let's spend 10 minutes aligning on owners and deadlines for the top risks.",
                        language: .en
                    )
                ),
                singleItem(
                    room: "Main",
                    shortOverride: "M",
                    colorOverride: "#059669",
                    title: "Action Items & Wrap-up",
                    startHHMM: "10:15",
                    minutes: 15,
                    label: "Wrap-up",
                    hostScript: "In the final 15 minutes, let's confirm key decisions and action owners before closing. Notes will be shared right after."
                )
            ]
        )
    }

    static var englishAfternoonSession: MeetingSession {
        MeetingSession(
            meetingName: "Demo Meetings",
            name: "Weekly Team Sync · Demo",
            subtitle: "14:00–14:45 · 4 items · Single Stage",
            reviewerTeam: [],
            items: [
                singleItem(
                    room: "Main",
                    shortOverride: "M",
                    colorOverride: "#059669",
                    title: "Kickoff",
                    startHHMM: "14:00",
                    minutes: 5,
                    label: "Kickoff",
                    hostScript: "Good afternoon everyone. Let's run through last week's progress, this week's priorities, and blockers in 45 minutes."
                ),
                singleItem(room: "Main", shortOverride: "M", colorOverride: "#059669", title: "Last Week's Progress", startHHMM: "14:05", minutes: 15, label: "Review"),
                singleItem(room: "Main", shortOverride: "M", colorOverride: "#059669", title: "This Week's Priorities", startHHMM: "14:20", minutes: 15, label: "Sync"),
                singleItem(room: "Main", shortOverride: "M", colorOverride: "#059669", title: "Q&A & Wrap-up", startHHMM: "14:35", minutes: 10, label: "Wrap-up")
            ]
        )
    }

    static func allDefaults(for language: AppLanguage) -> [MeetingSession] {
        language == .en ? [englishMorningSession, englishAfternoonSession] : [morningSession, afternoonSession]
    }

    static var allDefaults: [MeetingSession] {
        allDefaults(for: AppLanguage.systemDefault)
    }
}
