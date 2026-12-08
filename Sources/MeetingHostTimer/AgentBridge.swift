import AppKit
import Combine
import Foundation

struct RuntimeStateSnapshot: Codable {
    let appVersion: String
    let updatedAt: String
    let activeSessionId: String
    let activeSessionName: String
    let hasStarted: Bool
    let isRunning: Bool
    let isRehearsalMode: Bool
    let speedMultiplier: Int
    let isFinished: Bool
    let isMuted: Bool
    let autoAdvance: Bool
    let cascadeDelay: Bool
    let cascadeShiftSeconds: Int
    let isHiddenFromScreenCapture: Bool
    let hudWindowOpacity: Double
    let alertLevel: String
    let slotIndex: Int
    let totalSlots: Int
    let currentRoom: String?
    let currentTitle: String?
    let currentPhase: String?
    let currentReviewers: [String]
    let currentHostScript: String
    let remainingSeconds: Int
    let preStartSeconds: Int?
    let nextStepBadge: String
    let nextStepHeadline: String
    let targetRoom: String?
    let isUrgentAction: Bool
    let menuBarTitle: String
}

struct AgentCommand: Codable {
    let action: String
    let sessionName: String?
    let sessionId: String?
    let itemIndex: Int?
    let seconds: Int?
    let enabled: Bool?
    let mode: String?
    let speed: Int?
    let rehearsal: Bool?
    let theme: String?
    let opacity: Double?
    let windowOpacity: Double?
    let tint: String?
    let dock: String?
    let scriptKind: String?
}

final class AgentBridge {
    private weak var engine: TimerEngine?
    private weak var appDelegate: AppDelegate?
    private var cancellables = Set<AnyCancellable>()
    private var pollTimer: Timer?

    let baseDir: URL
    let stateURL: URL
    let commandURL: URL
    let sessionsURL: URL

    private var lastSessionsModDate: Date?
    private let isoFormatter = ISO8601DateFormatter()

    init(engine: TimerEngine, appDelegate: AppDelegate) {
        self.engine = engine
        self.appDelegate = appDelegate

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.baseDir = appSupport.appendingPathComponent("MeetingHostTimer", isDirectory: true)
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)

        self.stateURL = baseDir.appendingPathComponent("state.json")
        self.commandURL = baseDir.appendingPathComponent("command.json")
        self.sessionsURL = baseDir.appendingPathComponent("sessions.json")
        self.lastSessionsModDate = fileModDate(sessionsURL)

        bindStateExport()
        startCommandWatcher()
        writeStateSnapshot()
    }

    deinit {
        pollTimer?.invalidate()
    }

    private func bindStateExport() {
        engine?.objectWillChange
            .throttle(for: .milliseconds(500), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] _ in
                self?.writeStateSnapshot()
            }
            .store(in: &cancellables)
    }

    private func startCommandWatcher() {
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            self?.checkCommandFile()
            self?.checkExternalSessionsUpdate()
        }
    }

    func writeStateSnapshot() {
        guard let engine = engine else { return }
        let slot = engine.currentSlot
        let next = engine.nextStepInfo

        let alertStr: String
        switch engine.alertLevel {
        case .idle: alertStr = "idle"
        case .normal: alertStr = "normal"
        case .warning: alertStr = "warning"
        case .flexTransition: alertStr = "flex_transition"
        case .overtime: alertStr = "overtime"
        case .finished: alertStr = "finished"
        }

        let snapshot = RuntimeStateSnapshot(
            appVersion: "2.3.0",
            updatedAt: isoFormatter.string(from: Date()),
            activeSessionId: engine.activeSession.id.uuidString,
            activeSessionName: engine.activeSession.name,
            hasStarted: engine.hasStarted,
            isRunning: engine.isRunning,
            isRehearsalMode: engine.isRehearsalMode,
            speedMultiplier: engine.speedMultiplier,
            isFinished: engine.isFinished,
            isMuted: engine.isMuted,
            autoAdvance: engine.autoAdvance,
            cascadeDelay: engine.cascadeDelay,
            cascadeShiftSeconds: engine.cascadeShiftSeconds,
            isHiddenFromScreenCapture: engine.isHiddenFromScreenCapture,
            hudWindowOpacity: engine.hudWindowOpacity,
            alertLevel: alertStr,
            slotIndex: engine.currentSlotIndex,
            totalSlots: engine.timelineSlots.count,
            currentRoom: slot?.roomName,
            currentTitle: slot?.title,
            currentPhase: slot?.phaseLabel,
            currentReviewers: engine.currentEffectiveReviewers,
            currentHostScript: engine.generateHostScript(kind: .contextual),
            remainingSeconds: engine.remainingSeconds,
            preStartSeconds: engine.preStartSeconds,
            nextStepBadge: next.badge,
            nextStepHeadline: next.headline,
            targetRoom: next.targetRoom,
            isUrgentAction: next.isUrgentAction,
            menuBarTitle: engine.menuBarTitle
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: stateURL, options: .atomic)
        }
    }

    private func checkCommandFile() {
        guard FileManager.default.fileExists(atPath: commandURL.path) else { return }
        guard let data = try? Data(contentsOf: commandURL) else {
            try? FileManager.default.removeItem(at: commandURL)
            return
        }
        try? FileManager.default.removeItem(at: commandURL)

        if let cmd = try? JSONDecoder().decode(AgentCommand.self, from: data) {
            DispatchQueue.main.async { [weak self] in
                self?.execute(cmd)
            }
        }
    }

    private func checkExternalSessionsUpdate() {
        guard let mod = fileModDate(sessionsURL) else { return }
        if let prev = lastSessionsModDate, mod > prev.addingTimeInterval(0.5) {
            lastSessionsModDate = mod
            DispatchQueue.main.async { [weak self] in
                self?.engine?.loadSessions()
                self?.writeStateSnapshot()
            }
        } else if lastSessionsModDate == nil {
            lastSessionsModDate = mod
        }
    }

    private func fileModDate(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    // MARK: - URL Scheme Handler (mht://<action>?...)

    func handleURL(_ url: URL) {
        guard url.scheme?.lowercased() == "mht" else { return }
        let action = (url.host ?? "").lowercased()
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var params: [String: String] = [:]
        for item in comps?.queryItems ?? [] {
            if let v = item.value {
                params[item.name] = v
            }
        }

        let cmd = AgentCommand(
            action: action,
            sessionName: params["name"],
            sessionId: params["id"],
            itemIndex: params["item"].flatMap(Int.init),
            seconds: params["seconds"].flatMap(Int.init),
            enabled: params["enabled"].map { $0 == "true" || $0 == "1" || $0 == "on" },
            mode: params["mode"],
            speed: params["speed"].flatMap(Int.init),
            rehearsal: params["rehearsal"].map { $0 == "true" || $0 == "1" },
            theme: params["theme"],
            opacity: params["opacity"].flatMap(Double.init),
            windowOpacity: params["windowOpacity"].flatMap(Double.init),
            tint: params["tint"],
            dock: params["dock"],
            scriptKind: params["kind"]
        )
        execute(cmd)
    }

    // MARK: - Command Execution

    func execute(_ cmd: AgentCommand) {
        guard let engine = engine else { return }

        switch cmd.action.lowercased() {
        case "sync":
            engine.startLiveSync()
            appDelegate?.showHUD()

        case "start":
            let idx = max(0, (cmd.itemIndex ?? 1) - 1) // 1-based for human/agent friendliness
            engine.startFromItem(itemIndex: idx, rehearsal: cmd.rehearsal ?? true)
            if let spd = cmd.speed, [1, 5, 10].contains(spd) {
                engine.speedMultiplier = spd
            }
            appDelegate?.showHUD()

        case "play":
            if !engine.hasStarted {
                engine.startFromItem(itemIndex: 0, rehearsal: true)
            } else {
                engine.isRunning = true
            }

        case "pause":
            engine.isRunning = false

        case "toggle":
            engine.togglePlayPause()

        case "next":
            engine.nextStage()

        case "prev":
            engine.previousStage()

        case "add":
            engine.addTime(seconds: cmd.seconds ?? 60)

        case "cascade":
            if let enabled = cmd.enabled {
                engine.cascadeDelay = enabled
            } else {
                engine.cascadeDelay.toggle()
            }

        case "reset_shift":
            engine.resetCascadeShift()

        case "mute":
            if let enabled = cmd.enabled {
                engine.isMuted = enabled
            } else {
                engine.isMuted.toggle()
            }

        case "stealth":
            if let enabled = cmd.enabled {
                engine.isHiddenFromScreenCapture = enabled
            } else {
                engine.isHiddenFromScreenCapture.toggle()
            }

        case "dock":
            switch cmd.dock?.lowercased() {
            case "left", "靠左": appDelegate?.dockHUD(to: .left)
            case "center", "居中": appDelegate?.dockHUD(to: .center)
            case "right", "靠右": appDelegate?.dockHUD(to: .right)
            default: break
            }

        case "copy_script":
            switch cmd.scriptKind?.lowercased() {
            case "enter", "进场": engine.copyScriptToClipboard(.enter)
            case "review", "点评": engine.copyScriptToClipboard(.review)
            case "exit", "离场": engine.copyScriptToClipboard(.exit)
            case "roster", "名单": engine.copyScriptToClipboard(.roster)
            default: engine.copyScriptToClipboard(.contextual)
            }

        case "session", "switch":
            if let sidStr = cmd.sessionId, let uuid = UUID(uuidString: sidStr) {
                engine.selectSession(uuid)
            } else if let query = cmd.sessionName, !query.isEmpty {
                if let match = engine.sessions.first(where: { $0.name.localizedCaseInsensitiveContains(query) }) {
                    engine.selectSession(match.id)
                }
            }
            appDelegate?.showHUD()

        case "reload":
            engine.loadSessions()
            lastSessionsModDate = fileModDate(sessionsURL)

        case "hud":
            switch cmd.mode?.lowercased() {
            case "compact":
                engine.isCompactHUD = true
                appDelegate?.showHUD()
            case "expanded":
                engine.isCompactHUD = false
                appDelegate?.showHUD()
            case "hide":
                appDelegate?.hideHUD()
            default:
                appDelegate?.showHUD()
            }

        case "editor":
            appDelegate?.openEditor()

        case "theme":
            if let t = cmd.theme?.lowercased() {
                switch t {
                case "light", "lightglass", "浅色玻璃": engine.hudTheme = .lightGlass
                case "ocean", "oceanglass", "清透蓝": engine.hudTheme = .oceanGlass
                case "warm", "warmglass", "暖白玻璃": engine.hudTheme = .warmGlass
                case "dark", "darkglass", "深色玻璃": engine.hudTheme = .darkGlass
                default: break
                }
            }
            if let op = cmd.opacity {
                engine.hudOpacity = min(0.90, max(0.10, op))
            }
            if let wop = cmd.windowOpacity {
                engine.hudWindowOpacity = min(1.0, max(0.15, wop))
            }
            if let tint = cmd.tint {
                engine.hudTintHex = tint == "none" ? "" : tint
            }
            appDelegate?.showHUD()

        default:
            break
        }

        writeStateSnapshot()
    }
}
