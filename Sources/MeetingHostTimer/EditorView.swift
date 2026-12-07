import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class EditorViewModel: ObservableObject {
    @Published var selectedSessionID: UUID?
    @Published var selectedItemID: UUID?
    @Published var startTimeInput: String = ""
    @Published var importError: String?
    @Published var showMarkdownImportSheet: Bool = false
    let markdownImportVM = MarkdownImportViewModel()
}

final class MarkdownImportViewModel: ObservableObject {
    @Published var rawText: String = ""
    @Published var autoExpandFiveStep: Bool = false
    @Published var activateImmediately: Bool = true
    @Published var replaceMatchingNames: Bool = true
    @Published var promptCopied: Bool = false
    @Published var errorMessage: String? = nil
}

struct EditorView: View {
    @ObservedObject var engine: TimerEngine
    @ObservedObject var vm: EditorViewModel
    var onShowHUD: () -> Void

    private var currentSessionIndex: Int? {
        guard let sid = vm.selectedSessionID else { return nil }
        return engine.sessions.firstIndex(where: { $0.id == sid })
    }

    var body: some View {
        HSplitView {
            sessionSidebar
                .frame(minWidth: 225, maxWidth: 260)

            agendaListPane
                .frame(minWidth: 360, maxWidth: 480)

            itemInspectorPane
                .frame(minWidth: 340, maxWidth: .infinity)
        }
        .frame(minWidth: 960, minHeight: 640)
        .onAppear {
            if vm.selectedSessionID == nil {
                vm.selectedSessionID = engine.activeSessionID
            }
            syncSelection()
        }
        .onChange(of: vm.selectedSessionID) { _ in
            syncSelection()
        }
        .onChange(of: vm.selectedItemID) { _ in
            loadStartTimeInput()
        }
        .sheet(isPresented: $vm.showMarkdownImportSheet) {
            MarkdownImportSheet(
                engine: engine,
                importVM: vm.markdownImportVM,
                onDismiss: { vm.showMarkdownImportSheet = false },
                onImported: { session, activated in
                    vm.selectedSessionID = session.id
                    vm.selectedItemID = session.items.first?.id
                    vm.showMarkdownImportSheet = false
                    if activated {
                        onShowHUD()
                    }
                }
            )
        }
        .alert("导入失败", isPresented: Binding(get: { vm.importError != nil }, set: { if !$0 { vm.importError = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(vm.importError ?? "")
        }
    }

    // MARK: - Left Sidebar: Sessions

    private var sessionSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(engine.t("会议场次", "Sessions"))
                    .font(.headline)
                Spacer()
                Button(action: {
                    let s = engine.addNewSession()
                    vm.selectedSessionID = s.id
                }) {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderless)
                .help(engine.t("新建自定义场次", "New Session"))
            }
            .padding(12)

            Divider()

            List(selection: $vm.selectedSessionID) {
                ForEach(engine.sessions) { session in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            if session.id == engine.activeSessionID {
                                Circle()
                                    .fill(Color.accentColor)
                                    .frame(width: 7, height: 7)
                            }
                            Text(session.name)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                        }
                        Text(engine.t("\(session.items.count) 环节 · \(session.subtitle)", "\(session.items.count) items · \(session.subtitle)"))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 4)
                    .tag(session.id)
                }
            }
            .listStyle(.inset)

            Divider()

            VStack(spacing: 6) {
                Button(action: { vm.showMarkdownImportSheet = true }) {
                    Label(engine.t("Markdown / 剪贴板导入…", "Import Markdown…"), systemImage: "doc.text.magnifyingglass")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Menu {
                    Button(engine.t("导出全部场次为 .md 文件…", "Export All Sessions (.md)…")) {
                        exportMarkdownFile(sessions: engine.sessions, defaultName: engine.t("会议日程_全部场次", "MeetingAgenda_All"))
                    }
                    if let idx = currentSessionIndex, engine.sessions.indices.contains(idx) {
                        Button(engine.t("仅导出当前场次为 .md 文件…", "Export Current Session (.md)…")) {
                            let s = engine.sessions[idx]
                            exportMarkdownFile(sessions: [s], defaultName: s.name)
                        }
                    }
                    Divider()
                    Button(engine.t("复制全部场次 Markdown 到剪贴板", "Copy All Sessions as Markdown")) {
                        let md = MarkdownAgendaParser.exportMarkdown(sessions: engine.sessions, generalNote: engine.generalNoteText)
                        engine.copyTextToClipboard(md, feedbackLabel: engine.t("已复制全部场次 Markdown", "Copied Markdown"))
                    }
                } label: {
                    Label(engine.t("导出 Markdown…", "Export Markdown…"), systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.small)

                if let idx = currentSessionIndex {
                    Button(action: {
                        engine.selectSession(engine.sessions[idx].id)
                        onShowHUD()
                    }) {
                        Label(engine.t("切换到悬浮窗使用此场次", "Use in Floating HUD"), systemImage: "macwindow.on.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    HStack(spacing: 6) {
                        Button(engine.t("复制", "Duplicate")) {
                            let copy = engine.duplicateSession(engine.sessions[idx])
                            vm.selectedSessionID = copy.id
                        }
                        .controlSize(.small)

                        Button(engine.t("导出", "JSON")) {
                            exportCurrentSession(engine.sessions[idx])
                        }
                        .controlSize(.small)

                        Button(engine.t("JSON导入", "Load JSON")) {
                            importSessionFromFile()
                        }
                        .controlSize(.small)

                        Spacer()

                        if engine.sessions.count > 1 {
                            Button(role: .destructive) {
                                engine.deleteSession(engine.sessions[idx].id)
                                vm.selectedSessionID = engine.sessions.first?.id
                            } label: {
                                Image(systemName: "trash")
                            }
                            .controlSize(.small)
                        }
                    }
                }

                Divider()

                HStack {
                    Button(engine.t("恢复默认示例", "Reset Demos")) {
                        engine.resetDefaultPresets()
                        vm.selectedSessionID = engine.activeSessionID
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
                    Spacer()
                    Picker("", selection: $engine.language) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 96)
                    .controlSize(.mini)
                }
            }
            .padding(10)
        }
    }

    // MARK: - Middle Column: Agenda Items

    private var agendaListPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let sIdx = currentSessionIndex {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        TextField(engine.t("场次名称", "Session Name"), text: sessionNameBinding(sIdx))
                            .textFieldStyle(.plain)
                            .font(.system(size: 16, weight: .bold))
                        Spacer()
                        Button(action: { addItem(to: sIdx) }) {
                            Label(engine.t("新增环节", "Add Item"), systemImage: "plus")
                        }
                        .controlSize(.small)
                    }
                    TextField(engine.t("副标题说明", "Subtitle"), text: sessionSubtitleBinding(sIdx))
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)

                    // Optional guests / speakers roster editor
                    HStack(spacing: 6) {
                        Text(engine.t("嘉宾名单:", "Guests:"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.secondary)
                        TextField(engine.t("可选：嘉宾A、嘉宾B、嘉宾C…（用顿号或逗号分隔）", "Optional: Guest A, Guest B, Guest C…"), text: sessionReviewersBinding(sIdx))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))
                    }
                }
                .padding(12)

                Divider()

                let items = engine.sessions[sIdx].items
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            agendaRow(item: item, index: index, sessionIndex: sIdx)
                                .background(vm.selectedItemID == item.id ? Color.accentColor.opacity(0.14) : Color.clear)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    vm.selectedItemID = item.id
                                }

                            if index + 1 < items.count {
                                transitionDivider(from: item, to: items[index + 1])
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }

                Divider()

                // Global playback & sound preview bar
                HStack(spacing: 8) {
                    Toggle(engine.t("到达0秒自动进入下一段", "Auto-advance at 0:00"), isOn: $engine.autoAdvance)
                        .font(.system(size: 11))

                    Spacer()

                    Text(engine.t("试听:", "Sound:"))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    Button(engine.t("预警", "Warn")) { SoundManager.shared.play(.warning) }.controlSize(.mini)
                    Button(engine.t("切段", "Stage")) { SoundManager.shared.play(.phaseChange) }.controlSize(.mini)
                    Button(engine.t("换场", "Switch")) { SoundManager.shared.play(.roomSwitch) }.controlSize(.mini)
                    Button(engine.t("超时", "Overtime")) { SoundManager.shared.play(.overtime) }.controlSize(.mini)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            } else {
                Text("请选择一个会议场次")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func agendaRow(item: AgendaItem, index: Int, sessionIndex: Int) -> some View {
        HStack(spacing: 10) {
            Text("\(index + 1)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary)
                .frame(width: 20, alignment: .trailing)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.formattedStartTime)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                Text(item.formattedHardEndTime)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.secondary)
            }
            .frame(width: 44, alignment: .leading)

            Text(item.roomName)
                .font(.system(size: 11, weight: .bold))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color(hex: item.roomColorHex))
                .foregroundColor(.white)
                .cornerRadius(5)
                .frame(minWidth: 54)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Text(item.phases.map { "\($0.label)\($0.compactDurationText)" }.joined(separator: " ▸ "))
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Button(action: {
                engine.selectSession(engine.sessions[sessionIndex].id)
                engine.startFromItem(itemIndex: index, rehearsal: true)
                onShowHUD()
            }) {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 16))
                    .foregroundColor(.accentColor)
            }
            .buttonStyle(.plain)
            .help("从本环节开始计时/演练")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func transitionDivider(from: AgendaItem, to: AgendaItem) -> some View {
        let gapMin = (to.plannedStartSeconds - from.plannedHardEndSeconds) / 60
        let sameRoom = from.roomName == to.roomName

        let text: String
        let color: Color
        if sameRoom {
            text = engine.t("留守【\(from.roomName)】不换场", "Stay in \(from.roomName)")
            color = Color(hex: "#10B981")
        } else if gapMin <= 0 {
            text = engine.t("零间隙换场：\(from.roomName) → \(to.roomName)", "Direct switch: \(from.roomName) → \(to.roomName)")
            color = Color(hex: "#F97316")
        } else {
            text = engine.t("转场间隙 \(gapMin) 分钟：\(from.roomName) → \(to.roomName)", "Break \(gapMin)m: \(from.roomName) → \(to.roomName)")
            color = Color.secondary
        }

        return HStack(spacing: 6) {
            Rectangle().fill(color.opacity(0.25)).frame(height: 1)
            Text(text)
                .font(.system(size: 10, weight: sameRoom || gapMin <= 0 ? .semibold : .regular))
                .foregroundColor(color)
                .fixedSize()
            Rectangle().fill(color.opacity(0.25)).frame(height: 1)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 3)
    }

    // MARK: - Right Inspector: Customize Selected Item

    private var itemInspectorPane: some View {
        Group {
            if let sIdx = currentSessionIndex,
               let itemID = vm.selectedItemID,
               let iIdx = engine.sessions[sIdx].items.firstIndex(where: { $0.id == itemID }) {
                let currentItem = engine.sessions[sIdx].items[iIdx]
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text(engine.t("定制环节 #\(iIdx + 1)", "Edit Item #\(iIdx + 1)"))
                                .font(.headline)
                            Spacer()
                            Button(action: { moveItem(sessionIndex: sIdx, from: iIdx, delta: -1) }) {
                                Image(systemName: "arrow.up")
                            }
                            .disabled(iIdx == 0)
                            .controlSize(.small)

                            Button(action: { moveItem(sessionIndex: sIdx, from: iIdx, delta: 1) }) {
                                Image(systemName: "arrow.down")
                            }
                            .disabled(iIdx >= engine.sessions[sIdx].items.count - 1)
                            .controlSize(.small)

                            Button(role: .destructive) {
                                deleteItem(sessionIndex: sIdx, itemIndex: iIdx)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .controlSize(.small)
                        }

                        // Basic Info
                        GroupBox(engine.t("基本信息与会议室", "Basic Info & Room")) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(engine.t("快速选室:", "Presets:"))
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary)
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 6) {
                                            ForEach(RoomPreset.defaults) { preset in
                                                let displayRoom = engine.language == .en ? preset.id.replacingOccurrences(of: "_", with: " ").capitalized : preset.name
                                                Button(displayRoom) {
                                                    var session = engine.sessions[sIdx]
                                                    session.items[iIdx].roomName = displayRoom
                                                    session.items[iIdx].roomShortName = engine.language == .en ? String(displayRoom.prefix(1)) : preset.shortName
                                                    session.items[iIdx].roomColorHex = preset.colorHex
                                                    engine.updateSession(session)
                                                }
                                                .buttonStyle(.bordered)
                                                .controlSize(.mini)
                                            }
                                        }
                                    }
                                }

                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(engine.t("会议室名", "Room")).font(.caption).foregroundColor(.secondary)
                                        TextField(engine.t("例如：主会场", "e.g., Main"), text: itemBinding(sIdx, iIdx, \.roomName))
                                            .textFieldStyle(.roundedBorder)
                                    }
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(engine.t("菜单栏简称", "Badge")).font(.caption).foregroundColor(.secondary)
                                        TextField(engine.t("主", "M"), text: itemBinding(sIdx, iIdx, \.roomShortName))
                                            .textFieldStyle(.roundedBorder)
                                            .frame(width: 64)
                                    }
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(engine.t("色标 Hex", "Color Hex")).font(.caption).foregroundColor(.secondary)
                                        HStack(spacing: 6) {
                                            Circle()
                                                .fill(Color(hex: currentItem.roomColorHex))
                                                .frame(width: 14, height: 14)
                                            TextField("#2563EB", text: itemBinding(sIdx, iIdx, \.roomColorHex))
                                                .textFieldStyle(.roundedBorder)
                                                .frame(width: 82)
                                        }
                                    }
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(engine.t("环节题目", "Topic Title")).font(.caption).foregroundColor(.secondary)
                                    TextField(engine.t("例如：核心方案演示", "e.g., Solution Demo"), text: itemBinding(sIdx, iIdx, \.title))
                                        .textFieldStyle(.roundedBorder)
                                }

                                HStack(spacing: 10) {
                                    Text(engine.t("计划开始时间 (HH:MM):", "Start Time (HH:MM):"))
                                        .font(.system(size: 12))
                                    TextField("09:30", text: $vm.startTimeInput)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 72)
                                        .onSubmit { applyStartTime(sIdx, iIdx) }
                                    Button(engine.t("应用", "Apply")) { applyStartTime(sIdx, iIdx) }
                                        .controlSize(.small)
                                    Button("-5m") { shiftItemStart(sIdx, iIdx, deltaMinutes: -5) }.controlSize(.small)
                                    Button("+5m") { shiftItemStart(sIdx, iIdx, deltaMinutes: 5) }.controlSize(.small)
                                }
                            }
                            .padding(8)
                        }

                        // Sub-Phases Editor
                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(engine.t("子阶段计时（按顺序倒计时）", "Stages (Sequential Countdown)"))
                                        .font(.system(size: 12, weight: .semibold))
                                    Spacer()
                                    Button(engine.t("套用 汇报+问答", "Presentation + Q&A")) {
                                        var s = engine.sessions[sIdx]
                                        s.items[iIdx].phases = PresetSchedules.makeReportAndQAPhases(
                                            reportSec: 600,
                                            qaSec: 300,
                                            language: engine.language
                                        )
                                        engine.updateSession(s)
                                    }
                                    .controlSize(.small)

                                    Button(action: { addSubPhase(sIdx, iIdx) }) {
                                        Label(engine.t("添加阶段", "Add Stage"), systemImage: "plus")
                                    }
                                    .controlSize(.small)
                                }

                                let phases = currentItem.phases
                                ForEach(Array(phases.enumerated()), id: \.element.id) { pIdx, phase in
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack(spacing: 6) {
                                            Picker("", selection: phaseKindBinding(sIdx, iIdx, pIdx)) {
                                                ForEach(PhaseKind.allCases) { kind in
                                                    Text(kind.localizedName(engine.language)).tag(kind)
                                                }
                                            }
                                            .labelsHidden()
                                            .frame(width: engine.language == .en ? 102 : 74)

                                            TextField(engine.t("阶段名称", "Stage Label"), text: phaseStringBinding(sIdx, iIdx, pIdx, \.label))
                                                .textFieldStyle(.roundedBorder)
                                                .frame(minWidth: 56)

                                            HStack(spacing: 2) {
                                                TextField(
                                                    engine.t("分", "m"),
                                                    value: phaseDecimalMinutesBinding(sIdx, iIdx, pIdx),
                                                    format: .number.precision(.fractionLength(0...1))
                                                )
                                                .textFieldStyle(.roundedBorder)
                                                .frame(width: 44)
                                                Text(engine.t("分", "m")).font(.caption).fixedSize()
                                            }

                                            HStack(spacing: 2) {
                                                Text(engine.t("预警", "Warn")).font(.caption).foregroundColor(.secondary).fixedSize()
                                                TextField(
                                                    engine.t("秒", "s"),
                                                    value: phaseWarningBinding(sIdx, iIdx, pIdx),
                                                    format: .number
                                                )
                                                .textFieldStyle(.roundedBorder)
                                                .frame(width: 42)
                                                Text(engine.t("秒", "s")).font(.caption).fixedSize()
                                            }

                                            if phases.count > 1 {
                                                Button(role: .destructive) {
                                                    removeSubPhase(sIdx, iIdx, pIdx)
                                                } label: {
                                                    Image(systemName: "minus.circle")
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(engine.t("本段主持词 / 提醒（可选，留空自动生成）", "Stage Host Script (optional, auto-generated if empty)"))
                                                .font(.system(size: 10.5))
                                                .foregroundColor(.secondary)
                                            NativeTextEditor(
                                                text: phaseStringBinding(sIdx, iIdx, pIdx, \.customNextHint),
                                                fontSize: 11.5
                                            )
                                            .frame(height: 44)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 5)
                                                    .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                                            )
                                        }
                                    }
                                    .padding(8)
                                    .background(Color.secondary.opacity(0.08))
                                    .cornerRadius(6)
                                }
                            }
                            .padding(6)
                        }

                        // Item Host Script (bound to this agenda item, shown directly in HUD)
                        GroupBox(engine.t("本环节主持词 / 流程介绍（随环节显示在悬浮窗下方）", "Item Host Script (shown in HUD)")) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(engine.t("可填写开场介绍、串词或本环节注意事项；Markdown 导入的「主持词」列也会自动填到这里。", "Optional opening cue or notes for this item; also populated from Markdown import."))
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                                NativeTextEditor(
                                    text: itemBinding(sIdx, iIdx, \.hostScript),
                                    fontSize: 12
                                )
                                .frame(height: 84)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(Color.secondary.opacity(0.28), lineWidth: 1)
                                )
                                HStack {
                                    Button("复制本环节主持词") {
                                        engine.copyTextToClipboard(currentItem.hostScript, feedbackLabel: "已复制本环节主持词")
                                    }
                                    .controlSize(.small)
                                    .disabled(currentItem.hostScript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                    Spacer()
                                }
                            }
                            .padding(8)
                        }

                        // Reviewer Override & Quick Copy Host Scripts
                        GroupBox("嘉宾名单与快捷复制话术") {
                            VStack(alignment: .leading, spacing: 8) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("本环节指定点评嘉宾（留空则沿用本场点评团队）")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    TextField(
                                        engine.sessions[sIdx].reviewerTeam.isEmpty
                                            ? PresetSchedules.defaultReviewerTeamDisplay
                                            : engine.sessions[sIdx].reviewerTeam.joined(separator: "、"),
                                        text: itemReviewersBinding(sIdx, iIdx)
                                    )
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12))
                                }

                                HStack(spacing: 8) {
                                    Button("复制进场话术") {
                                        engine.copyScriptToClipboard(.enter, for: currentItem)
                                    }
                                    .controlSize(.small)

                                    Button("复制点评话术") {
                                        engine.copyScriptToClipboard(.review, for: currentItem)
                                    }
                                    .controlSize(.small)

                                    Button("复制离场话术") {
                                        engine.copyScriptToClipboard(.exit, for: currentItem)
                                    }
                                    .controlSize(.small)

                                    if let fb = engine.lastCopiedFeedback {
                                        Text("✓ \(fb)")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundColor(Color(hex: "#059669"))
                                    }
                                    Spacer()
                                }

                                Divider()

                                VStack(alignment: .leading, spacing: 3) {
                                    Text("进场自定义提示（可选）").font(.caption).foregroundColor(.secondary)
                                    TextField("留空自动提示：请点评团队进入【会议室】", text: itemBinding(sIdx, iIdx, \.customEnterNote))
                                        .textFieldStyle(.roundedBorder)
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("离场自定义提示（可选）").font(.caption).foregroundColor(.secondary)
                                    TextField("留空自动判断是否换场或留守", text: itemBinding(sIdx, iIdx, \.customExitNote))
                                        .textFieldStyle(.roundedBorder)
                                }
                            }
                            .padding(8)
                        }
                    }
                    .padding(16)
                }
            } else {
                Text("在中间列表选择一个环节进行定制")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - Helpers & Bindings

    private func syncSelection() {
        if let sIdx = currentSessionIndex {
            if let existing = vm.selectedItemID,
               engine.sessions[sIdx].items.contains(where: { $0.id == existing }) {
                loadStartTimeInput()
                return
            }
            vm.selectedItemID = engine.sessions[sIdx].items.first?.id
            loadStartTimeInput()
        }
    }

    private func loadStartTimeInput() {
        guard let sIdx = currentSessionIndex,
              let itemID = vm.selectedItemID,
              let item = engine.sessions[sIdx].items.first(where: { $0.id == itemID }) else { return }
        vm.startTimeInput = item.formattedStartTime
    }

    private func sessionNameBinding(_ sIdx: Int) -> Binding<String> {
        Binding(
            get: {
                guard engine.sessions.indices.contains(sIdx) else { return "" }
                return engine.sessions[sIdx].name
            },
            set: { val in
                guard engine.sessions.indices.contains(sIdx) else { return }
                var s = engine.sessions[sIdx]
                s.name = val
                engine.updateSession(s)
            }
        )
    }

    private func sessionSubtitleBinding(_ sIdx: Int) -> Binding<String> {
        Binding(
            get: {
                guard engine.sessions.indices.contains(sIdx) else { return "" }
                return engine.sessions[sIdx].subtitle
            },
            set: { val in
                guard engine.sessions.indices.contains(sIdx) else { return }
                var s = engine.sessions[sIdx]
                s.subtitle = val
                engine.updateSession(s)
            }
        )
    }

    private func sessionReviewersBinding(_ sIdx: Int) -> Binding<String> {
        Binding(
            get: {
                guard engine.sessions.indices.contains(sIdx) else { return "" }
                return engine.sessions[sIdx].reviewerTeam.joined(separator: "、")
            },
            set: { val in
                guard engine.sessions.indices.contains(sIdx) else { return }
                var s = engine.sessions[sIdx]
                s.reviewerTeam = MarkdownAgendaParser.splitReviewers(val)
                engine.updateSession(s)
            }
        )
    }

    private func itemReviewersBinding(_ sIdx: Int, _ iIdx: Int) -> Binding<String> {
        Binding(
            get: {
                guard engine.sessions.indices.contains(sIdx),
                      engine.sessions[sIdx].items.indices.contains(iIdx) else { return "" }
                return engine.sessions[sIdx].items[iIdx].reviewers.joined(separator: "、")
            },
            set: { val in
                guard engine.sessions.indices.contains(sIdx),
                      engine.sessions[sIdx].items.indices.contains(iIdx) else { return }
                var s = engine.sessions[sIdx]
                s.items[iIdx].reviewers = MarkdownAgendaParser.splitReviewers(val)
                engine.updateSession(s)
            }
        )
    }

    private func itemBinding(_ sIdx: Int, _ iIdx: Int, _ keyPath: WritableKeyPath<AgendaItem, String>) -> Binding<String> {
        Binding(
            get: {
                guard engine.sessions.indices.contains(sIdx),
                      engine.sessions[sIdx].items.indices.contains(iIdx) else { return "" }
                return engine.sessions[sIdx].items[iIdx][keyPath: keyPath]
            },
            set: { val in
                guard engine.sessions.indices.contains(sIdx),
                      engine.sessions[sIdx].items.indices.contains(iIdx) else { return }
                var s = engine.sessions[sIdx]
                s.items[iIdx][keyPath: keyPath] = val
                engine.updateSession(s)
            }
        )
    }

    private func phaseKindBinding(_ sIdx: Int, _ iIdx: Int, _ pIdx: Int) -> Binding<PhaseKind> {
        Binding(
            get: {
                guard engine.sessions.indices.contains(sIdx),
                      engine.sessions[sIdx].items.indices.contains(iIdx),
                      engine.sessions[sIdx].items[iIdx].phases.indices.contains(pIdx) else { return .single }
                return engine.sessions[sIdx].items[iIdx].phases[pIdx].kind
            },
            set: { val in
                guard engine.sessions.indices.contains(sIdx),
                      engine.sessions[sIdx].items.indices.contains(iIdx),
                      engine.sessions[sIdx].items[iIdx].phases.indices.contains(pIdx) else { return }
                var s = engine.sessions[sIdx]
                s.items[iIdx].phases[pIdx].kind = val
                if val != .custom {
                    s.items[iIdx].phases[pIdx].label = val.rawValue
                }
                engine.updateSession(s)
            }
        )
    }

    private func phaseStringBinding(_ sIdx: Int, _ iIdx: Int, _ pIdx: Int, _ keyPath: WritableKeyPath<SubPhase, String>) -> Binding<String> {
        Binding(
            get: {
                guard engine.sessions.indices.contains(sIdx),
                      engine.sessions[sIdx].items.indices.contains(iIdx),
                      engine.sessions[sIdx].items[iIdx].phases.indices.contains(pIdx) else { return "" }
                return engine.sessions[sIdx].items[iIdx].phases[pIdx][keyPath: keyPath]
            },
            set: { val in
                guard engine.sessions.indices.contains(sIdx),
                      engine.sessions[sIdx].items.indices.contains(iIdx),
                      engine.sessions[sIdx].items[iIdx].phases.indices.contains(pIdx) else { return }
                var s = engine.sessions[sIdx]
                s.items[iIdx].phases[pIdx][keyPath: keyPath] = val
                engine.updateSession(s)
            }
        )
    }

    private func phaseDecimalMinutesBinding(_ sIdx: Int, _ iIdx: Int, _ pIdx: Int) -> Binding<Double> {
        Binding(
            get: {
                guard engine.sessions.indices.contains(sIdx),
                      engine.sessions[sIdx].items.indices.contains(iIdx),
                      engine.sessions[sIdx].items[iIdx].phases.indices.contains(pIdx) else { return 1.0 }
                return Double(engine.sessions[sIdx].items[iIdx].phases[pIdx].durationSeconds) / 60.0
            },
            set: { val in
                guard engine.sessions.indices.contains(sIdx),
                      engine.sessions[sIdx].items.indices.contains(iIdx),
                      engine.sessions[sIdx].items[iIdx].phases.indices.contains(pIdx) else { return }
                var s = engine.sessions[sIdx]
                s.items[iIdx].phases[pIdx].durationSeconds = max(10, Int((val * 60.0).rounded()))
                engine.updateSession(s)
            }
        )
    }

    private func phaseWarningBinding(_ sIdx: Int, _ iIdx: Int, _ pIdx: Int) -> Binding<Int> {
        Binding(
            get: {
                guard engine.sessions.indices.contains(sIdx),
                      engine.sessions[sIdx].items.indices.contains(iIdx),
                      engine.sessions[sIdx].items[iIdx].phases.indices.contains(pIdx) else { return 30 }
                return engine.sessions[sIdx].items[iIdx].phases[pIdx].warningLeadSeconds
            },
            set: { val in
                guard engine.sessions.indices.contains(sIdx),
                      engine.sessions[sIdx].items.indices.contains(iIdx),
                      engine.sessions[sIdx].items[iIdx].phases.indices.contains(pIdx) else { return }
                var s = engine.sessions[sIdx]
                s.items[iIdx].phases[pIdx].warningLeadSeconds = max(0, val)
                engine.updateSession(s)
            }
        )
    }

    private func applyStartTime(_ sIdx: Int, _ iIdx: Int) {
        guard engine.sessions.indices.contains(sIdx),
              engine.sessions[sIdx].items.indices.contains(iIdx) else { return }
        if let mins = TimeFormatting.parseClockToMinutes(vm.startTimeInput) {
            var s = engine.sessions[sIdx]
            s.items[iIdx].plannedStartMinutes = mins
            engine.updateSession(s)
            vm.startTimeInput = s.items[iIdx].formattedStartTime
        } else {
            loadStartTimeInput()
        }
    }

    private func shiftItemStart(_ sIdx: Int, _ iIdx: Int, deltaMinutes: Int) {
        guard engine.sessions.indices.contains(sIdx),
              engine.sessions[sIdx].items.indices.contains(iIdx) else { return }
        var s = engine.sessions[sIdx]
        s.items[iIdx].plannedStartMinutes = max(0, min(23 * 60 + 55, s.items[iIdx].plannedStartMinutes + deltaMinutes))
        engine.updateSession(s)
        loadStartTimeInput()
    }

    private func addItem(to sIdx: Int) {
        var s = engine.sessions[sIdx]
        let nextStart: Int
        if let last = s.items.last {
            nextStart = (last.plannedHardEndSeconds / 60) + 5
        } else {
            nextStart = 9 * 60
        }
        let newItem = AgendaItem(
            roomName: "主会场",
            roomShortName: "主",
            roomColorHex: "#059669",
            title: "新环节",
            plannedStartMinutes: nextStart,
            phases: PresetSchedules.makeReportAndQAPhases(reportSec: 600, qaSec: 300)
        )
        s.items.append(newItem)
        engine.updateSession(s)
        vm.selectedItemID = newItem.id
    }

    private func moveItem(sessionIndex sIdx: Int, from: Int, delta: Int) {
        let to = from + delta
        var s = engine.sessions[sIdx]
        guard to >= 0 && to < s.items.count else { return }
        let moved = s.items.remove(at: from)
        s.items.insert(moved, at: to)
        engine.updateSession(s)
    }

    private func deleteItem(sessionIndex sIdx: Int, itemIndex iIdx: Int) {
        var s = engine.sessions[sIdx]
        guard s.items.count > 1 else { return }
        s.items.remove(at: iIdx)
        engine.updateSession(s)
        vm.selectedItemID = s.items[min(iIdx, s.items.count - 1)].id
    }

    private func addSubPhase(_ sIdx: Int, _ iIdx: Int) {
        var s = engine.sessions[sIdx]
        s.items[iIdx].phases.append(
            SubPhase(kind: .custom, label: "新阶段", durationSeconds: 3 * 60, warningLeadSeconds: 30)
        )
        engine.updateSession(s)
    }

    private func removeSubPhase(_ sIdx: Int, _ iIdx: Int, _ pIdx: Int) {
        var s = engine.sessions[sIdx]
        guard s.items[iIdx].phases.count > 1 else { return }
        s.items[iIdx].phases.remove(at: pIdx)
        engine.updateSession(s)
    }

    private func exportMarkdownFile(sessions: [MeetingSession], defaultName: String) {
        let md = MarkdownAgendaParser.exportMarkdown(sessions: sessions, generalNote: engine.generalNoteText)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        let safeName = defaultName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = "\(safeName).md"
        if panel.runModal() == .OK, let url = panel.url {
            try? md.write(to: url, atomically: true, encoding: .utf8)
            engine.showCopiedFeedback("已导出 \(url.lastPathComponent)")
        }
    }

    private func exportCurrentSession(_ session: MeetingSession) {
        guard let data = engine.exportJSON(session: session) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(session.name).json"
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url)
        }
    }

    private func importSessionFromFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            if let data = try? Data(contentsOf: url),
               let imported = engine.importJSON(data: data) {
                vm.selectedSessionID = imported.id
            } else {
                vm.importError = "无法解析所选 JSON 文件，请确认格式正确。"
            }
        }
    }
}

// MARK: - Markdown / Clipboard Import Sheet (with One-Click Agent Prompt)

struct MarkdownImportSheet: View {
    @ObservedObject var engine: TimerEngine
    @ObservedObject var importVM: MarkdownImportViewModel
    var onDismiss: () -> Void
    var onImported: (MeetingSession, Bool) -> Void

    private var previewResult: MarkdownAgendaParser.ParseResult? {
        MarkdownAgendaParser.parse(importVM.rawText, autoExpandFiveStep: importVM.autoExpandFiveStep)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Markdown / 剪贴板一键导入日程")
                        .font(.system(size: 16, weight: .bold))
                    Text("支持粘贴 Markdown 表格、大纲列表或 JSON，也可一键复制 Prompt 让任意 AI 助手把原始日程转换成标准格式。")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("关闭") { onDismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            // Quick action toolbar
            HStack(spacing: 8) {
                Button(action: pasteFromClipboard) {
                    Label("从剪贴板粘贴", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button(action: pickMarkdownFile) {
                    Label("选择 .md / .json 文件", systemImage: "folder")
                }
                .controlSize(.small)

                Button(action: {
                    importVM.rawText = MarkdownAgendaParser.sampleMarkdownTemplate
                    importVM.errorMessage = nil
                }) {
                    Label("填入示例模板", systemImage: "doc.plaintext")
                }
                .controlSize(.small)

                Spacer()

                Button(action: copyAgentPrompt) {
                    Label(
                        importVM.promptCopied ? "✓ 已复制 Agent Prompt" : "复制 Agent 转换 Prompt",
                        systemImage: importVM.promptCopied ? "checkmark.circle.fill" : "sparkles"
                    )
                }
                .buttonStyle(.bordered)
                .tint(importVM.promptCopied ? .green : .indigo)
                .controlSize(.small)
                .help("复制后粘贴到飞书 AI / ChatGPT / Claude / 豆包，附上任意会议日程即可生成可直接导入的 Markdown")
            }

            // Text editor area
            NativeTextEditor(text: $importVM.rawText, fontSize: 12, isMonospaced: true)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.secondary.opacity(0.28), lineWidth: 1)
                )
                .frame(minHeight: 250)

            // Live parse status banner
            if let preview = previewResult {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(Color(hex: "#059669"))
                    if preview.sessions.count > 1 {
                        let summary = preview.sessions.map { "\($0.name)(\($0.items.count)环节)" }.joined(separator: " / ")
                        Text("识别成功：共 \(preview.sessions.count) 个场次 · \(summary)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Color(hex: "#059669"))
                            .lineLimit(2)
                    } else {
                        Text("识别成功：「\(preview.session.name)」· \(preview.session.items.count) 个环节" +
                             (preview.session.reviewerTeam.isEmpty ? "" : " · 点评团队 \(preview.session.reviewerTeam.count) 人"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Color(hex: "#059669"))
                    }
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color(hex: "#10B981").opacity(0.12))
                .cornerRadius(7)
            } else if !importVM.rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                    Text("尚未识别到有效议程行。请确认包含 `HH:MM` 时间与环节名，或点右上角「填入示例模板」参考格式。")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.orange.opacity(0.10))
                .cornerRadius(7)
            }

            if let err = importVM.errorMessage {
                Text(err)
                    .font(.system(size: 11.5))
                    .foregroundColor(.red)
            }

            // Options & Confirm
            HStack {
                Toggle("单段自动补5步", isOn: $importVM.autoExpandFiveStep)
                    .font(.system(size: 11.5))

                Toggle("覆盖同名场次", isOn: $importVM.replaceMatchingNames)
                    .font(.system(size: 11.5))
                    .padding(.leading, 6)

                Toggle("导入后切悬浮窗", isOn: $importVM.activateImmediately)
                    .font(.system(size: 11.5))
                    .padding(.leading, 6)

                Spacer()

                Button((previewResult?.sessions.count ?? 0) > 1 ? "确认导入 \(previewResult?.sessions.count ?? 0) 个场次" : "确认导入场次") {
                    if let result = engine.importMarkdown(
                        importVM.rawText,
                        autoExpandFiveStep: importVM.autoExpandFiveStep,
                        activate: importVM.activateImmediately,
                        replaceMatchingNames: importVM.replaceMatchingNames
                    ) {
                        importVM.errorMessage = nil
                        onImported(result.session, importVM.activateImmediately)
                    } else {
                        importVM.errorMessage = "导入失败：未能解析出有效环节，请检查 Markdown 格式。"
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(previewResult == nil)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 720, height: 500)
        .onAppear {
            if importVM.rawText.isEmpty,
               let clip = NSPasteboard.general.string(forType: .string),
               MarkdownAgendaParser.parse(clip) != nil {
                importVM.rawText = clip
            }
        }
    }

    private func pasteFromClipboard() {
        if let clip = NSPasteboard.general.string(forType: .string) {
            importVM.rawText = clip
            importVM.errorMessage = nil
        }
    }

    private func pickMarkdownFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url,
           let content = try? String(contentsOf: url, encoding: .utf8) {
            importVM.rawText = content
            importVM.errorMessage = nil
        }
    }

    private func copyAgentPrompt() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(MarkdownAgendaParser.agentConversionPrompt, forType: .string)
        importVM.promptCopied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            importVM.promptCopied = false
        }
    }
}
