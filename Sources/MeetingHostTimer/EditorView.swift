import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class EditorViewModel: ObservableObject {
    @Published var selectedSessionID: UUID?
    @Published var selectedItemID: UUID?
    @Published var startTimeInput: String = ""
    @Published var importError: String?
    @Published var showMarkdownImportSheet: Bool = false
    @Published var isSidebarVisible: Bool = false
    @Published var scriptDrafts: [String: String] = [:]
    @Published var noteDrafts: [UUID: String] = [:]
    @Published var recentlySyncedKey: String? = nil
    @Published var renamingMeetingName: String? = nil
    @Published var renameMeetingInput: String = ""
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
            if vm.isSidebarVisible {
                sessionSidebar
                    .frame(minWidth: 215, idealWidth: 235, maxWidth: 260)
            }

            agendaListPane
                .frame(minWidth: 340, maxWidth: 480)

            itemInspectorPane
                .frame(minWidth: 380, maxWidth: .infinity)
        }
        .frame(minWidth: vm.isSidebarVisible ? 960 : 740, minHeight: 620)
        .onAppear {
            if vm.selectedSessionID == nil {
                vm.selectedSessionID = engine.activeSessionID
            }
            if vm.selectedItemID == nil {
                vm.selectedItemID = engine.activeHostScriptItemID
            }
            syncSelection()
        }
        .onChange(of: vm.selectedSessionID) { _ in
            syncSelection()
        }
        .onChange(of: vm.selectedItemID) { _ in
            loadStartTimeInput()
        }
        .onChange(of: engine.activeSessionID) { newSID in
            vm.selectedSessionID = newSID
            if let itemID = engine.activeHostScriptItemID {
                vm.selectedItemID = itemID
            }
        }
        .onChange(of: engine.currentSlotIndex) { _ in
            if vm.selectedSessionID == engine.activeSessionID,
               let itemID = engine.activeHostScriptItemID {
                vm.selectedItemID = itemID
            }
        }
        .onChange(of: engine.lastHUDEditTick) { _ in
            vm.selectedSessionID = engine.activeHostScriptSessionID
            if let itemID = engine.activeHostScriptItemID {
                vm.selectedItemID = itemID
                // Clear local drafts for the item that was just confirmed from the HUD
                vm.noteDrafts.removeValue(forKey: itemID)
                let prefixItem = "item-\(itemID.uuidString)"
                let prefixPhase = "phase-\(itemID.uuidString)-"
                for key in Array(vm.scriptDrafts.keys) where key == prefixItem || key.hasPrefix(prefixPhase) {
                    vm.scriptDrafts.removeValue(forKey: key)
                }
            }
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
        .alert(
            engine.t("重命名会议", "Rename Meeting"),
            isPresented: Binding(get: { vm.renamingMeetingName != nil }, set: { if !$0 { vm.renamingMeetingName = nil } })
        ) {
            TextField(engine.t("会议名称", "Meeting Name"), text: $vm.renameMeetingInput)
            Button(engine.t("确定", "OK")) {
                if let oldName = vm.renamingMeetingName {
                    engine.renameMeeting(from: oldName, to: vm.renameMeetingInput)
                }
                vm.renamingMeetingName = nil
            }
            Button(engine.t("取消", "Cancel"), role: .cancel) {
                vm.renamingMeetingName = nil
            }
        }
    }

    // MARK: - Left Sidebar: Meetings -> Sessions

    private var sessionSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(engine.t("会议与场次", "Meetings"))
                    .font(.headline)
                Spacer()
                Button(action: {
                    let s = engine.addNewMeeting()
                    vm.selectedSessionID = s.id
                }) {
                    Label(engine.t("新会议", "New"), systemImage: "folder.badge.plus")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .fixedSize()
                .help(engine.t("开启一个全新的会议", "Create a new meeting"))

                Button(action: {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        vm.isSidebarVisible = false
                    }
                }) {
                    Image(systemName: "sidebar.left")
                }
                .buttonStyle(.borderless)
                .help(engine.t("收起会议侧边栏", "Hide Meetings Sidebar"))
            }
            .padding(10)

            Divider()

            List(selection: $vm.selectedSessionID) {
                ForEach(engine.meetingNames, id: \.self) { mName in
                    Section {
                        ForEach(engine.sessions(inMeeting: mName)) { session in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 5) {
                                    if session.id == engine.activeSessionID {
                                        Circle()
                                            .fill(Color.accentColor)
                                            .frame(width: 7, height: 7)
                                    }
                                    Text(session.name)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .lineLimit(1)
                                }
                                Text(engine.t("\(session.items.count) 环节 · \(session.subtitle)", "\(session.items.count) items · \(session.subtitle)"))
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            .padding(.vertical, 3)
                            .tag(session.id)
                        }
                    } header: {
                        HStack(spacing: 4) {
                            Text(mName)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                            Spacer()
                            Button(action: {
                                let s = engine.addNewSession(toMeeting: mName)
                                vm.selectedSessionID = s.id
                            }) {
                                Image(systemName: "plus")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .buttonStyle(.plain)
                            .help(engine.t("在「\(mName)」下新增场次", "Add session to \(mName)"))

                            Menu {
                                Button(engine.t("重命名会议…", "Rename Meeting…")) {
                                    vm.renameMeetingInput = mName
                                    vm.renamingMeetingName = mName
                                }
                                Button(engine.t("新增场次", "Add Session")) {
                                    let s = engine.addNewSession(toMeeting: mName)
                                    vm.selectedSessionID = s.id
                                }
                                if engine.meetingNames.count > 1 {
                                    Divider()
                                    Button(engine.t("删除整个会议", "Delete Meeting"), role: .destructive) {
                                        engine.deleteMeeting(named: mName)
                                        if !engine.sessions.contains(where: { $0.id == vm.selectedSessionID }) {
                                            vm.selectedSessionID = engine.sessions.first?.id
                                        }
                                    }
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 10))
                                    .foregroundColor(.secondary)
                            }
                            .menuStyle(.borderlessButton)
                            .frame(width: 16)
                        }
                    }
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

                        Button(engine.t("JSON导入", "Import")) {
                            importSessionFromFile()
                        }
                        .controlSize(.small)
                        .fixedSize()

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
                let currentMeetingName = engine.sessions[sIdx].resolvedMeetingName
                let sessionsInMeeting = engine.sessions(inMeeting: currentMeetingName)
                VStack(alignment: .leading, spacing: 6) {
                    // Breadcrumb bar: [Sidebar] [Meeting ▾] / [Session ▾]
                    HStack(spacing: 5) {
                        Button(action: {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                vm.isSidebarVisible.toggle()
                            }
                        }) {
                            Image(systemName: "sidebar.left")
                                .font(.system(size: 12))
                                .foregroundColor(vm.isSidebarVisible ? .accentColor : .secondary)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize()
                        .help(engine.t(
                            vm.isSidebarVisible ? "收起左侧会议栏" : "展开左侧会议栏（导入/导出/语言）",
                            vm.isSidebarVisible ? "Hide Meetings Sidebar" : "Show Meetings Sidebar (Import/Export/Language)"
                        ))

                        // Level 1: Meeting selector
                        Menu {
                            ForEach(engine.meetingNames, id: \.self) { mName in
                                Button {
                                    if let first = engine.sessions(inMeeting: mName).first {
                                        vm.selectedSessionID = first.id
                                    }
                                } label: {
                                    let prefix = (mName == currentMeetingName) ? "✓ " : ""
                                    let count = engine.sessions(inMeeting: mName).count
                                    Text("\(prefix)\(mName)（\(count) 场）")
                                }
                            }
                            Divider()
                            Button {
                                let s = engine.addNewMeeting()
                                vm.selectedSessionID = s.id
                            } label: {
                                Label(engine.t("新建会议", "New Meeting"), systemImage: "folder.badge.plus")
                            }
                            Button {
                                vm.renameMeetingInput = currentMeetingName
                                vm.renamingMeetingName = currentMeetingName
                            } label: {
                                Label(engine.t("重命名当前会议…", "Rename Current Meeting…"), systemImage: "pencil")
                            }
                            Button {
                                vm.showMarkdownImportSheet = true
                            } label: {
                                Label(engine.t("Markdown / 剪贴板导入…", "Import Markdown…"), systemImage: "doc.text.magnifyingglass")
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "folder")
                                    .font(.system(size: 10.5))
                                Text(currentMeetingName)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .lineLimit(1)
                            }
                        }
                        .menuStyle(.borderedButton)
                        .controlSize(.small)
                        .fixedSize()
                        .help(engine.t("切换会议或新建会议", "Switch or Create Meeting"))

                        Text("/")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary.opacity(0.6))

                        // Level 2: Session selector within current meeting
                        Menu {
                            ForEach(sessionsInMeeting) { session in
                                Button {
                                    vm.selectedSessionID = session.id
                                } label: {
                                    let isHUD = session.id == engine.activeSessionID
                                    let isSelected = session.id == vm.selectedSessionID
                                    let prefix = isSelected ? "✓ " : (isHUD ? "● " : "")
                                    let suffix = isHUD ? engine.t("（悬浮窗中）", " (Active)") : ""
                                    Text("\(prefix)\(session.name)\(suffix)")
                                }
                            }
                            Divider()
                            Button {
                                let s = engine.addNewSession(toMeeting: currentMeetingName)
                                vm.selectedSessionID = s.id
                            } label: {
                                Label(engine.t("在本会议下新增场次", "Add Session to This Meeting"), systemImage: "plus")
                            }
                            Button {
                                engine.selectSession(engine.sessions[sIdx].id)
                                onShowHUD()
                            } label: {
                                Label(engine.t("切换到悬浮窗使用此场次", "Use This Session in HUD"), systemImage: "macwindow.on.rectangle")
                            }
                        } label: {
                            Text(engine.t("切换场次 (\(sessionsInMeeting.count))", "Sessions (\(sessionsInMeeting.count))"))
                                .font(.system(size: 11.5))
                        }
                        .menuStyle(.borderedButton)
                        .controlSize(.small)
                        .fixedSize()
                        .help(engine.t("在当前会议下切换或新增场次", "Switch or Add Session in Current Meeting"))

                        Spacer(minLength: 4)
                    }

                    HStack(spacing: 6) {
                        TextField(engine.t("场次名称", "Session Name"), text: sessionNameBinding(sIdx))
                            .textFieldStyle(.plain)
                            .font(.system(size: 15.5, weight: .bold))

                        Spacer(minLength: 4)

                        Button(action: { addItem(to: sIdx) }) {
                            Label(engine.t("新增环节", "Add Item"), systemImage: "plus")
                        }
                        .controlSize(.small)
                        .fixedSize()
                    }
                    TextField(engine.t("副标题说明", "Subtitle"), text: sessionSubtitleBinding(sIdx))
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)

                    // Optional participants roster editor
                    HStack(spacing: 6) {
                        Text(engine.t("参与人:", "Participants:"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.secondary)
                            .fixedSize()
                        TextField(engine.t("可选：参与人A、参与人B…（用顿号或逗号分隔）", "Optional: Participant A, Participant B…"), text: sessionReviewersBinding(sIdx))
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
                                    engine.previewInHUD(sessionID: engine.sessions[sIdx].id, itemID: item.id)
                                }

                            if index + 1 < items.count {
                                let nextItem = items[index + 1]
                                if item.roomName != nextItem.roomName || nextItem.plannedStartSeconds > item.plannedHardEndSeconds {
                                    transitionDivider(from: item, to: nextItem)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }

                Divider()

                // Global playback & sound preview bar
                HStack(spacing: 6) {
                    Toggle(engine.t("0秒自动切段", "Auto-next"), isOn: $engine.autoAdvance)
                        .font(.system(size: 11))
                        .fixedSize()

                    Spacer(minLength: 4)

                    Text(engine.t("试听:", "Sound:"))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .fixedSize()
                    Button(engine.t("预警", "Warn")) { SoundManager.shared.play(.warning) }.controlSize(.mini).fixedSize()
                    Button(engine.t("切段", "Stage")) { SoundManager.shared.play(.phaseChange) }.controlSize(.mini).fixedSize()
                    Button(engine.t("换场", "Switch")) { SoundManager.shared.play(.roomSwitch) }.controlSize(.mini).fixedSize()
                    Button(engine.t("超时", "Overtime")) { SoundManager.shared.play(.overtime) }.controlSize(.mini).fixedSize()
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
                        HStack(spacing: 6) {
                            Text(engine.t("定制环节 #\(iIdx + 1)", "Edit Item #\(iIdx + 1)"))
                                .font(.headline)
                                .fixedSize()

                            if engine.isPreviewingOtherItem {
                                Button(action: {
                                    engine.clearHUDPreview()
                                    vm.selectedSessionID = engine.activeSessionID
                                    if let liveID = engine.liveRunningItemID {
                                        vm.selectedItemID = liveID
                                    }
                                }) {
                                    Label(engine.t("返回当前计时", "Back to Live"), systemImage: "arrow.uturn.backward")
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .fixedSize()
                            }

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

                        // Basic Info (primary fields upfront; room badge/color tucked in DisclosureGroup)
                        GroupBox(engine.t("基本信息", "Basic Info")) {
                            VStack(alignment: .leading, spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(engine.t("环节题目", "Topic Title")).font(.caption).foregroundColor(.secondary)
                                    TextField(engine.t("例如：核心方案演示", "e.g., Solution Demo"), text: itemBinding(sIdx, iIdx, \.title))
                                        .textFieldStyle(.roundedBorder)
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(engine.t("开始时间 (HH:MM)", "Start Time (HH:MM)")).font(.caption).foregroundColor(.secondary)
                                    HStack(spacing: 6) {
                                        TextField("09:30", text: $vm.startTimeInput)
                                            .textFieldStyle(.roundedBorder)
                                            .frame(width: 76)
                                            .onSubmit { applyStartTime(sIdx, iIdx) }
                                        Button(engine.t("应用", "Apply")) { applyStartTime(sIdx, iIdx) }
                                            .controlSize(.small)
                                            .fixedSize()
                                        Button("-5m") { shiftItemStart(sIdx, iIdx, deltaMinutes: -5) }
                                            .controlSize(.small)
                                            .fixedSize()
                                        Button("+5m") { shiftItemStart(sIdx, iIdx, deltaMinutes: 5) }
                                            .controlSize(.small)
                                            .fixedSize()
                                        Spacer(minLength: 0)
                                    }
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(engine.t("会场", "Room")).font(.caption).foregroundColor(.secondary)
                                    TextField(engine.t("主会场", "Main"), text: itemBinding(sIdx, iIdx, \.roomName))
                                        .textFieldStyle(.roundedBorder)
                                }

                                DisclosureGroup(engine.t("会场快捷预设 / 色标设置（可选）", "Room Presets & Color (optional)")) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack {
                                            Text(engine.t("快速选室:", "Presets:"))
                                                .font(.system(size: 11.5))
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

                                        HStack(spacing: 12) {
                                            HStack(spacing: 6) {
                                                Text(engine.t("菜单栏简称:", "Badge:")).font(.caption).foregroundColor(.secondary)
                                                TextField(engine.t("主", "M"), text: itemBinding(sIdx, iIdx, \.roomShortName))
                                                    .textFieldStyle(.roundedBorder)
                                                    .frame(width: 56)
                                            }
                                            HStack(spacing: 6) {
                                                Text(engine.t("色标:", "Color:")).font(.caption).foregroundColor(.secondary)
                                                Circle()
                                                    .fill(Color(hex: currentItem.roomColorHex))
                                                    .frame(width: 14, height: 14)
                                                TextField("#059669", text: itemBinding(sIdx, iIdx, \.roomColorHex))
                                                    .textFieldStyle(.roundedBorder)
                                                    .frame(width: 82)
                                            }
                                        }
                                    }
                                    .padding(.top, 6)
                                }
                                .font(.system(size: 11.5))
                                .foregroundColor(.secondary)
                            }
                            .padding(8)
                        }

                        // Sub-Phases Editor
                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(engine.t("子阶段计时", "Stages"))
                                        .font(.system(size: 12, weight: .semibold))
                                        .fixedSize()
                                    Spacer(minLength: 6)
                                    Button(action: { addSubPhase(sIdx, iIdx) }) {
                                        Label(engine.t("添加阶段", "Add Stage"), systemImage: "plus")
                                    }
                                    .controlSize(.small)
                                    .fixedSize()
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

                                        if phases.count > 1 {
                                            let phaseKey = "phase-\(currentItem.id.uuidString)-\(phase.id.uuidString)"
                                            let savedPhaseText = phase.customNextHint
                                            let draftPhaseText = vm.scriptDrafts[phaseKey] ?? savedPhaseText
                                            let isPhaseDirty = draftPhaseText != savedPhaseText
                                            let isHUDActivePhase: Bool = {
                                                if let preview = engine.previewedSessionAndItem {
                                                    return preview.session.id == engine.sessions[sIdx].id &&
                                                        preview.item.id == currentItem.id &&
                                                        (preview.phaseIndex ?? 0) == pIdx
                                                }
                                                guard engine.sessions[sIdx].id == engine.activeSessionID,
                                                      let slot = engine.currentSlot,
                                                      case .phase(let activeI, let activeP, _, _) = slot.kind else { return false }
                                                return activeI == iIdx && activeP == pIdx
                                            }()
                                            VStack(alignment: .leading, spacing: 4) {
                                                HStack(spacing: 6) {
                                                    Text(engine.t("本段主持词", "Stage Script"))
                                                        .font(.system(size: 10.5, weight: .medium))
                                                        .foregroundColor(.secondary)
                                                        .fixedSize()
                                                    if isHUDActivePhase {
                                                        Text(engine.t("● 悬浮窗显示中", "● Shown in HUD"))
                                                            .font(.system(size: 10, weight: .semibold))
                                                            .foregroundColor(Color(hex: "#059669"))
                                                            .fixedSize()
                                                    } else {
                                                        Button(engine.t("在悬浮窗预览", "Preview")) {
                                                            engine.previewInHUD(sessionID: engine.sessions[sIdx].id, itemID: currentItem.id, phaseID: phase.id)
                                                        }
                                                        .buttonStyle(.link)
                                                        .font(.system(size: 10))
                                                        .fixedSize()
                                                    }

                                                    Spacer(minLength: 4)

                                                    if isPhaseDirty {
                                                        Button(engine.t("还原", "Revert")) {
                                                            vm.scriptDrafts.removeValue(forKey: phaseKey)
                                                        }
                                                        .controlSize(.mini)
                                                        .fixedSize()

                                                        Button(engine.t("确认同步", "Confirm Sync")) {
                                                            var s = engine.sessions[sIdx]
                                                            if s.items.indices.contains(iIdx), s.items[iIdx].phases.indices.contains(pIdx) {
                                                                s.items[iIdx].phases[pIdx].customNextHint = draftPhaseText
                                                                engine.updateSession(s)
                                                            }
                                                            vm.scriptDrafts.removeValue(forKey: phaseKey)
                                                            markRecentlySynced(phaseKey)
                                                        }
                                                        .buttonStyle(.borderedProminent)
                                                        .controlSize(.mini)
                                                        .fixedSize()
                                                    } else {
                                                        Text(engine.t("✓ 已同步", "✓ Synced"))
                                                            .font(.system(size: 10, weight: vm.recentlySyncedKey == phaseKey ? .bold : .regular))
                                                            .foregroundColor(Color(hex: "#059669"))
                                                            .fixedSize()
                                                    }
                                                }
                                                NativeTextEditor(
                                                    text: Binding(
                                                        get: { vm.scriptDrafts[phaseKey] ?? savedPhaseText },
                                                        set: { vm.scriptDrafts[phaseKey] = $0 }
                                                    ),
                                                    fontSize: 12
                                                )
                                                .id("phase-script-\(currentItem.id.uuidString)-\(phase.id.uuidString)")
                                                .frame(height: 96)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 5)
                                                        .stroke(isPhaseDirty ? Color.accentColor.opacity(0.7) : (isHUDActivePhase ? Color(hex: "#059669").opacity(0.6) : Color.secondary.opacity(0.25)), lineWidth: isPhaseDirty ? 1.2 : 1)
                                                )
                                            }
                                        }
                                    }
                                    .padding(8)
                                    .background(Color.secondary.opacity(0.08))
                                    .cornerRadius(6)
                                }
                            }
                            .padding(6)
                        }

                        // Single-phase Item Host Script (shown only when item has 1 stage; multi-stage items edit per-stage scripts above)
                        if currentItem.phases.count <= 1 {
                            let singleKey = "item-\(currentItem.id.uuidString)"
                            let savedSingleText = singlePhaseHostScriptBinding(sIdx, iIdx).wrappedValue
                            let draftSingleText = vm.scriptDrafts[singleKey] ?? savedSingleText
                            let isSingleDirty = draftSingleText != savedSingleText

                            GroupBox {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 6) {
                                        Text(engine.t("本环节主持词", "Item Host Script"))
                                            .font(.system(size: 12, weight: .semibold))
                                            .fixedSize()
                                        Spacer(minLength: 4)
                                        if isSingleDirty {
                                            Button(engine.t("还原", "Revert")) {
                                                vm.scriptDrafts.removeValue(forKey: singleKey)
                                            }
                                            .controlSize(.small)
                                            .fixedSize()

                                            Button(engine.t("确认同步到悬浮窗", "Confirm Sync")) {
                                                singlePhaseHostScriptBinding(sIdx, iIdx).wrappedValue = draftSingleText
                                                vm.scriptDrafts.removeValue(forKey: singleKey)
                                                markRecentlySynced(singleKey)
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .controlSize(.small)
                                            .fixedSize()
                                        } else {
                                            Text(engine.t("✓ 已同步", "✓ Synced"))
                                                .font(.system(size: 11, weight: vm.recentlySyncedKey == singleKey ? .bold : .regular))
                                                .foregroundColor(Color(hex: "#059669"))
                                                .fixedSize()
                                        }
                                    }
                                    NativeTextEditor(
                                        text: Binding(
                                            get: { vm.scriptDrafts[singleKey] ?? savedSingleText },
                                            set: { vm.scriptDrafts[singleKey] = $0 }
                                        ),
                                        fontSize: 12
                                    )
                                    .id("item-script-\(currentItem.id.uuidString)")
                                    .frame(height: 116)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(isSingleDirty ? Color.accentColor.opacity(0.75) : Color.secondary.opacity(0.28), lineWidth: isSingleDirty ? 1.2 : 1)
                                    )
                                }
                                .padding(8)
                            }
                        }

                        // Per-Item Action Notes / Memo (explicit confirm sync with HUD)
                        let noteKey = "note-\(currentItem.id.uuidString)"
                        let savedNoteText = currentItem.actionNote
                        let draftNoteText = vm.noteDrafts[currentItem.id] ?? savedNoteText
                        let isNoteDirty = draftNoteText != savedNoteText

                        GroupBox {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    Text(engine.t("本环节备忘 / 行动项", "Item Notes / Action Items"))
                                        .font(.system(size: 12, weight: .semibold))
                                        .fixedSize()
                                    Spacer(minLength: 4)
                                    if isNoteDirty {
                                        Button(engine.t("还原", "Revert")) {
                                            vm.noteDrafts.removeValue(forKey: currentItem.id)
                                        }
                                        .controlSize(.small)
                                        .fixedSize()

                                        Button(engine.t("确认同步到悬浮窗", "Confirm Sync")) {
                                            var s = engine.sessions[sIdx]
                                            if s.items.indices.contains(iIdx) {
                                                s.items[iIdx].actionNote = draftNoteText
                                                engine.updateSession(s)
                                            }
                                            vm.noteDrafts.removeValue(forKey: currentItem.id)
                                            markRecentlySynced(noteKey)
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.small)
                                        .fixedSize()
                                    } else {
                                        Text(engine.t("✓ 已同步", "✓ Synced"))
                                            .font(.system(size: 11, weight: vm.recentlySyncedKey == noteKey ? .bold : .regular))
                                            .foregroundColor(Color(hex: "#059669"))
                                            .fixedSize()
                                    }
                                }
                                NativeTextEditor(
                                    text: Binding(
                                        get: { vm.noteDrafts[currentItem.id] ?? savedNoteText },
                                        set: { vm.noteDrafts[currentItem.id] = $0 }
                                    ),
                                    fontSize: 12
                                )
                                .id("item-note-\(currentItem.id.uuidString)")
                                .frame(height: 96)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(isNoteDirty ? Color.accentColor.opacity(0.75) : Color.secondary.opacity(0.28), lineWidth: isNoteDirty ? 1.2 : 1)
                                )
                            }
                            .padding(8)
                        }

                        // Participants Override & Quick Copy Host Scripts (collapsed by default to keep main view uncluttered)
                        GroupBox {
                            DisclosureGroup(engine.t("更多：参与人与换场话术（可选）", "More: Participants & Transition Cues (optional)")) {
                                VStack(alignment: .leading, spacing: 8) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(engine.t("本环节参与人（留空则沿用本场参与人）", "Item-specific participants (uses session participants if empty)"))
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
                                .padding(.top, 8)
                            }
                            .font(.system(size: 12, weight: .medium))
                            .padding(6)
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

    private func markRecentlySynced(_ key: String) {
        vm.recentlySyncedKey = key
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            if vm.recentlySyncedKey == key {
                vm.recentlySyncedKey = nil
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

    private func singlePhaseHostScriptBinding(_ sIdx: Int, _ iIdx: Int) -> Binding<String> {
        Binding(
            get: {
                guard engine.sessions.indices.contains(sIdx),
                      engine.sessions[sIdx].items.indices.contains(iIdx) else { return "" }
                let item = engine.sessions[sIdx].items[iIdx]
                if !item.hostScript.isEmpty { return item.hostScript }
                return item.phases.first?.customNextHint ?? ""
            },
            set: { val in
                guard engine.sessions.indices.contains(sIdx),
                      engine.sessions[sIdx].items.indices.contains(iIdx) else { return }
                var s = engine.sessions[sIdx]
                s.items[iIdx].hostScript = val
                if s.items[iIdx].phases.count == 1 && !s.items[iIdx].phases[0].customNextHint.isEmpty {
                    s.items[iIdx].phases[0].customNextHint = ""
                }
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
        guard engine.sessions.indices.contains(sIdx),
              engine.sessions[sIdx].items.indices.contains(iIdx) else { return }
        var s = engine.sessions[sIdx]
        if s.items[iIdx].phases.count == 1 {
            let existing = s.items[iIdx].hostScript.trimmingCharacters(in: .whitespacesAndNewlines)
            if !existing.isEmpty && s.items[iIdx].phases[0].customNextHint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                s.items[iIdx].phases[0].customNextHint = s.items[iIdx].hostScript
                s.items[iIdx].hostScript = ""
            }
        }
        s.items[iIdx].phases.append(
            SubPhase(kind: .custom, label: engine.t("新阶段", "New Stage"), durationSeconds: 3 * 60, warningLeadSeconds: 30)
        )
        engine.updateSession(s)
    }

    private func removeSubPhase(_ sIdx: Int, _ iIdx: Int, _ pIdx: Int) {
        guard engine.sessions.indices.contains(sIdx),
              engine.sessions[sIdx].items.indices.contains(iIdx),
              engine.sessions[sIdx].items[iIdx].phases.indices.contains(pIdx) else { return }
        var s = engine.sessions[sIdx]
        guard s.items[iIdx].phases.count > 1 else { return }
        s.items[iIdx].phases.remove(at: pIdx)
        if s.items[iIdx].phases.count == 1 {
            let remaining = s.items[iIdx].phases[0].customNextHint.trimmingCharacters(in: .whitespacesAndNewlines)
            if !remaining.isEmpty && s.items[iIdx].hostScript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                s.items[iIdx].hostScript = s.items[iIdx].phases[0].customNextHint
                s.items[iIdx].phases[0].customNextHint = ""
            }
        }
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
                Toggle(engine.t("单段自动拆汇报+点评", "Auto-split Presentation + Review"), isOn: $importVM.autoExpandFiveStep)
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
