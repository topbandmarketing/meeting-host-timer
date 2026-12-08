import AppKit
import SwiftUI

final class HUDLocalState: ObservableObject {
    @Published var showAppearancePopover: Bool = false
    @Published var showSessionPopover: Bool = false
    @Published var showScriptPopover: Bool = false
    @Published var showManageScriptsPopover: Bool = false
    @Published var isAddingScript: Bool = false
    @Published var editingScriptID: UUID? = nil
    @Published var draftScriptTitle: String = ""
    @Published var draftScriptContent: String = ""

    // Explicit draft + confirm-sync state for HUD Host Script & Action Note
    @Published var hostScriptDraft: String? = nil
    @Published var hostScriptDraftKey: String = ""
    @Published var actionNoteDraft: String? = nil
    @Published var actionNoteDraftKey: String = ""
    @Published var justSyncedKind: String? = nil

    // Collapsible & draggable split between Host Script and Action Notes
    @Published var isHostScriptCollapsed: Bool = false
    @Published var isActionNoteCollapsed: Bool = false
    @Published var noteBoxHeight: CGFloat = {
        let saved = UserDefaults.standard.double(forKey: "MeetingHostTimer.HUDNoteBoxHeight")
        return (saved >= 48 && saved <= 420) ? CGFloat(saved) : 112
    }() {
        didSet {
            UserDefaults.standard.set(Double(noteBoxHeight), forKey: "MeetingHostTimer.HUDNoteBoxHeight")
        }
    }
    @Published var dragStartNoteHeight: CGFloat? = nil
}

struct FloatingHUDView: View {
    @ObservedObject var engine: TimerEngine
    @ObservedObject var localState: HUDLocalState
    var onOpenEditor: () -> Void
    var onHideHUD: () -> Void
    var onResizeForMode: (Bool) -> Void
    var onDockHUD: (HUDDockPosition) -> Void

    static let expandedHeight: CGFloat = 348
    static let compactHeight: CGFloat = 50
    static let defaultWidth: CGFloat = 436
    static let minWidth: CGFloat = 380
    static let maxWidth: CGFloat = 760

    private var isDark: Bool {
        engine.hudTheme.isLightText
    }

    private var primaryText: Color {
        isDark ? .white : Color(hex: "#0F172A")
    }

    private var secondaryText: Color {
        isDark ? .white.opacity(0.72) : Color(hex: "#334155")
    }

    private var subtleFill: Color {
        isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.07)
    }

    private var subtleBorder: Color {
        isDark ? Color.white.opacity(0.22) : Color.white.opacity(0.65)
    }

    private var pulseOpacity: Double {
        if engine.alertLevel == .overtime {
            return (abs(engine.remainingSeconds) % 2 == 0) ? 1.0 : 0.42
        }
        return 1.0
    }

    private var accentColor: Color {
        switch engine.alertLevel {
        case .overtime:
            return Color(hex: "#EF4444")
        case .flexTransition:
            return Color(hex: "#F97316")
        case .warning:
            return Color(hex: "#D97706")
        case .finished:
            return Color(hex: "#059669")
        default:
            if let slot = engine.currentSlot {
                return Color(hex: slot.roomColorHex)
            }
            return Color(hex: "#2563EB")
        }
    }

    private var alertRingColor: Color {
        if engine.phaseFlashActive {
            return accentColor.opacity(0.95)
        }
        switch engine.alertLevel {
        case .overtime:
            return Color(hex: "#EF4444").opacity(pulseOpacity)
        case .flexTransition:
            return Color(hex: "#F97316").opacity(0.85)
        case .warning:
            return Color(hex: "#F59E0B").opacity(0.8)
        default:
            return .clear
        }
    }

    private var cornerRadius: CGFloat {
        engine.isCompactHUD ? 25 : 22
    }

    var body: some View {
        Group {
            if engine.isCompactHUD {
                compactBar
            } else {
                expandedCard
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    alertRingColor,
                    lineWidth: (engine.alertLevel == .overtime || engine.phaseFlashActive) ? 2.5 : 1.8
                )
                .animation(.easeInOut(duration: 0.25), value: engine.phaseFlashActive)
        )
        .onChange(of: engine.isCompactHUD) { compact in
            onResizeForMode(compact)
        }
    }

    // MARK: - Compact Single-Line Strip

    private var compactBar: some View {
        HStack(spacing: 9) {
            Circle()
                .fill(accentColor)
                .frame(width: 9, height: 9)

            if let pre = engine.preStartSeconds, let first = engine.activeSession.items.first {
                Text("距 \(first.roomShortName)·\(first.title)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(primaryText)
                    .lineLimit(1)
                Text(TimeFormatting.formatCountdown(pre))
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundColor(accentColor)
            } else if let slot = engine.currentSlot {
                Text("\(slot.roomShortName)·\(slot.phaseLabel)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(primaryText)
                    .lineLimit(1)

                Text(TimeFormatting.formatCountdown(engine.remainingSeconds))
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .foregroundColor(engine.alertLevel == .normal ? primaryText : accentColor)
                    .frame(minWidth: 56, alignment: .leading)

                Text(engine.nextStepInfo.badge)
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(engine.nextStepInfo.isUrgentAction ? Color(hex: "#F97316") : subtleFill)
                    .foregroundColor(engine.nextStepInfo.isUrgentAction ? .white : primaryText)
                    .cornerRadius(5)
            } else {
                Text("主持计时")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(secondaryText)
            }

            Spacer(minLength: 4)

            Button(action: { engine.copyScriptToClipboard(.contextual) }) {
                Image(systemName: engine.lastCopiedFeedback != nil ? "checkmark.circle.fill" : "doc.on.doc")
                    .font(.system(size: 11))
                    .foregroundColor(engine.lastCopiedFeedback != nil ? Color(hex: "#10B981") : primaryText.opacity(0.85))
            }
            .buttonStyle(.plain)
            .help("一键复制当前节点提醒话术")

            Button(action: { engine.togglePlayPause() }) {
                Image(systemName: engine.isRunning ? "pause.fill" : "play.fill")
                    .font(.system(size: 11))
                    .foregroundColor(primaryText.opacity(0.85))
            }
            .buttonStyle(.plain)
            .help(engine.isRunning ? "暂停" : "开始/继续")

            Button(action: { engine.nextStage() }) {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 11))
                    .foregroundColor(primaryText.opacity(0.85))
            }
            .buttonStyle(.plain)
            .help("下一阶段")

            Button(action: { engine.isCompactHUD = false }) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(secondaryText)
            }
            .buttonStyle(.plain)
            .help("展开悬浮窗")
        }
        .padding(.horizontal, 16)
        .frame(minWidth: Self.minWidth, maxWidth: .infinity, minHeight: Self.compactHeight, maxHeight: Self.compactHeight)
    }

    // MARK: - Expanded Full HUD Card

    private var expandedCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Subtle drag handle pill at top center
            HStack {
                Spacer()
                Capsule()
                    .fill(primaryText.opacity(0.22))
                    .frame(width: 36, height: 3.5)
                Spacer()
            }
            .padding(.top, 2)

            topBar
            currentStageSection
            pipelineStepperSection
            progressBarSection
            previewBannerSection
            unifiedCueCard
            controlsSection
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 13)
        .frame(minWidth: Self.minWidth, maxWidth: .infinity, minHeight: Self.expandedHeight, maxHeight: .infinity, alignment: .topLeading)
    }

    private var topBar: some View {
        HStack(spacing: 7) {
            Button(action: { localState.showSessionPopover.toggle() }) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(accentColor)
                        .frame(width: 7, height: 7)
                    Text(engine.activeSession.name)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(primaryText)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundColor(secondaryText)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(subtleFill)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("点击切换上午场 / 下午场或自定义场次")
            .popover(isPresented: $localState.showSessionPopover, arrowEdge: .bottom) {
                sessionPickerPopoverContent
            }

            if engine.isRehearsalMode && engine.hasStarted {
                Button(action: cycleSpeed) {
                    Text(engine.t("演练 \(engine.speedMultiplier)x", "Demo \(engine.speedMultiplier)x"))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color(hex: "#6366F1").opacity(isDark ? 0.38 : 0.18))
                        .foregroundColor(isDark ? Color(hex: "#C7D2FE") : Color(hex: "#4338CA"))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(engine.t("点击切换演练倍速 (1x / 5x / 10x)", "Switch rehearsal speed (1x / 5x / 10x)"))
            }

            if engine.cascadeShiftSeconds != 0 {
                Button(action: { engine.resetCascadeShift() }) {
                    Text(engine.t("顺延 +\(engine.cascadeShiftSeconds / 60)m ↺", "Shift +\(engine.cascadeShiftSeconds / 60)m ↺"))
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color(hex: "#F59E0B").opacity(isDark ? 0.28 : 0.20))
                        .foregroundColor(isDark ? Color(hex: "#FCD34D") : Color(hex: "#B45309"))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("点击恢复原定时间表")
            }

            Spacer(minLength: 2)

            if engine.isHiddenFromScreenCapture {
                Button(action: { engine.isHiddenFromScreenCapture = false }) {
                    Image(systemName: "eye.slash.fill")
                        .font(.system(size: 10.5))
                        .foregroundColor(Color(hex: "#6366F1"))
                }
                .buttonStyle(.plain)
                .help("录屏/共享隐身已开启，点击关闭")
            }

            Button(action: { localState.showAppearancePopover.toggle() }) {
                Image(systemName: "paintpalette.fill")
                    .font(.system(size: 11.5))
                    .foregroundColor(primaryText.opacity(0.8))
            }
            .buttonStyle(.plain)
            .help("外观、不透明度、录屏隐身与快捷停靠")
            .popover(isPresented: $localState.showAppearancePopover, arrowEdge: .bottom) {
                appearancePopoverContent
            }

            Button(action: { engine.isMuted.toggle() }) {
                Image(systemName: engine.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 11.5))
                    .foregroundColor(engine.isMuted ? Color(hex: "#EF4444") : primaryText.opacity(0.8))
            }
            .buttonStyle(.plain)
            .help(engine.isMuted ? "已静音，点击开启提示音" : "静音")

            Button(action: onOpenEditor) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11.5))
                    .foregroundColor(primaryText.opacity(0.8))
            }
            .buttonStyle(.plain)
            .help("打开议程定制编辑器 / Markdown 导入")

            Button(action: { engine.isCompactHUD = true }) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(secondaryText)
            }
            .buttonStyle(.plain)
            .help("折叠为精简条")

            Button(action: onHideHUD) {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(secondaryText)
            }
            .buttonStyle(.plain)
            .help("隐藏悬浮窗（菜单栏仍保留）")
        }
    }

    // MARK: - Manage Custom Host Scripts Popover

    private var manageScriptsPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("管理自定义主持词")
                    .font(.system(size: 13, weight: .bold))
                Spacer()
                if let fb = engine.lastCopiedFeedback {
                    Text("✓ \(fb)")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(Color(hex: "#059669"))
                }
            }
            customScriptsTabContent
        }
        .padding(14)
        .frame(width: 340)
    }

    private var customScriptsTabContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            if localState.isAddingScript || localState.editingScriptID != nil {
                VStack(alignment: .leading, spacing: 6) {
                    Text(localState.editingScriptID == nil ? "新增自定义主持词" : "编辑主持词")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.secondary)

                    TextField("标题（如：开场词 / 设备提醒 / Q&A 串词）", text: $localState.draftScriptTitle)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))

                    NativeTextEditor(text: $localState.draftScriptContent, fontSize: 12)
                        .frame(height: 92)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.secondary.opacity(0.28), lineWidth: 1)
                        )

                    HStack {
                        Button("取消") {
                            localState.isAddingScript = false
                            localState.editingScriptID = nil
                            localState.draftScriptTitle = ""
                            localState.draftScriptContent = ""
                        }
                        .controlSize(.small)

                        Spacer()

                        Button("保存") {
                            if let editID = localState.editingScriptID {
                                engine.updateCustomScript(
                                    CustomHostScript(
                                        id: editID,
                                        title: localState.draftScriptTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "自定义主持词" : localState.draftScriptTitle,
                                        content: localState.draftScriptContent
                                    )
                                )
                            } else {
                                engine.addCustomScript(title: localState.draftScriptTitle, content: localState.draftScriptContent)
                            }
                            localState.isAddingScript = false
                            localState.editingScriptID = nil
                            localState.draftScriptTitle = ""
                            localState.draftScriptContent = ""
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(localState.draftScriptContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(8)
                .background(Color.secondary.opacity(0.08))
                .cornerRadius(8)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    if engine.customScripts.isEmpty {
                        Text("还没有自定义主持词，点下方「新增主持词」添加。")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                            .padding(.vertical, 16)
                            .frame(maxWidth: .infinity, alignment: .center)
                    } else {
                        ForEach(engine.customScripts) { script in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(script.title)
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                    Spacer()
                                    Button(action: {
                                        engine.copyTextToClipboard(script.content, feedbackLabel: "已复制「\(script.title)」")
                                    }) {
                                        Label("复制", systemImage: "doc.on.doc")
                                            .font(.system(size: 10.5, weight: .semibold))
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)

                                    Button(action: {
                                        localState.editingScriptID = script.id
                                        localState.isAddingScript = false
                                        localState.draftScriptTitle = script.title
                                        localState.draftScriptContent = script.content
                                    }) {
                                        Image(systemName: "pencil")
                                            .font(.system(size: 10.5))
                                            .foregroundColor(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .help("编辑")

                                    Button(action: {
                                        engine.deleteCustomScript(script.id)
                                    }) {
                                        Image(systemName: "trash")
                                            .font(.system(size: 10.5))
                                            .foregroundColor(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .help("删除")
                                }

                                Text(script.content)
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                                    .lineLimit(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(8)
                            .background(Color.secondary.opacity(0.08))
                            .cornerRadius(8)
                        }
                    }
                }
            }
            .frame(maxHeight: 230)

            if !localState.isAddingScript && localState.editingScriptID == nil {
                Button(action: {
                    localState.draftScriptTitle = ""
                    localState.draftScriptContent = ""
                    localState.isAddingScript = true
                }) {
                    Label("新增自定义主持词", systemImage: "plus")
                        .font(.system(size: 11.5, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private var generalNoteTabContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("随时记录临时变动、会议室号、Zoom 密码或主持提醒（自动保存）：")
                .font(.system(size: 11))
                .foregroundColor(.secondary)

            NativeTextEditor(text: $engine.generalNoteText, fontSize: 12)
                .frame(height: 195)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.secondary.opacity(0.28), lineWidth: 1)
                )

            HStack {
                Button(action: {
                    engine.copyTextToClipboard(engine.generalNoteText, feedbackLabel: "已复制备忘录")
                }) {
                    Label("复制备忘全文", systemImage: "doc.on.doc")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(engine.generalNoteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()

                Button("清空") {
                    engine.generalNoteText = ""
                }
                .controlSize(.small)
                .disabled(engine.generalNoteText.isEmpty)
            }
        }
    }

    // MARK: - Session Picker Popover (Reliable in Non-Activating Floating Panel)

    private var sessionPickerPopoverContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(engine.t("切换会议与场次", "Switch Meeting & Session"))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.secondary)
                Spacer()
                Button(action: {
                    let s = engine.addNewMeeting()
                    engine.selectSession(s.id)
                    localState.showSessionPopover = false
                    onOpenEditor()
                }) {
                    Label(engine.t("新会议", "New"), systemImage: "plus")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
            .padding(.horizontal, 6)
            .padding(.top, 2)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(engine.meetingNames, id: \.self) { mName in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(mName)
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 6)

                            ForEach(engine.sessions(inMeeting: mName)) { session in
                                let isSelected = session.id == engine.activeSessionID
                                Button(action: {
                                    engine.selectSession(session.id)
                                    localState.showSessionPopover = false
                                }) {
                                    HStack(spacing: 8) {
                                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 12))
                                            .foregroundColor(isSelected ? .accentColor : .secondary.opacity(0.6))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(session.name)
                                                .font(.system(size: 12.5, weight: isSelected ? .bold : .medium))
                                                .foregroundColor(.primary)
                                                .lineLimit(1)
                                            Text(session.subtitle)
                                                .font(.system(size: 10.5))
                                                .foregroundColor(.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 4)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
                                    .cornerRadius(7)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: 320)
        }
        .padding(10)
        .frame(width: 280)
    }

    // MARK: - Liquid Glass Appearance, Stealth, Opacity & Docking Popover

    private var appearancePopoverContent: some View {
        let tintSwatches: [(name: String, hex: String)] = [
            ("原色", ""),
            ("冰蓝", "#3B82F6"),
            ("青碧", "#0D9488"),
            ("薄荷", "#10B981"),
            ("薰衣草", "#8B5CF6"),
            ("暖琥珀", "#F59E0B"),
            ("柔玫瑰", "#EC4899")
        ]

        return VStack(alignment: .leading, spacing: 11) {
            Text(engine.t("悬浮窗外观与控制", "HUD Appearance & Controls"))
                .font(.system(size: 13, weight: .bold))

            // Language switcher (中文 / English)
            HStack {
                Text(engine.t("界面语言", "Language"))
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Picker("", selection: $engine.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 130)
            }

            // Quick Left / Center / Right Docking
            VStack(alignment: .leading, spacing: 5) {
                Text(engine.t("快捷停靠", "Quick Dock")).font(.caption).foregroundColor(.secondary)
                HStack(spacing: 6) {
                    dockButton(engine.t("靠左", "Left"), icon: "align.horizontal.left.fill", pos: .left)
                    dockButton(engine.t("居中", "Center"), icon: "align.horizontal.center.fill", pos: .center)
                    dockButton(engine.t("靠右", "Right"), icon: "align.horizontal.right.fill", pos: .right)
                }
            }

            // Stealth mode (hide from screen share / recording)
            Toggle(isOn: $engine.isHiddenFromScreenCapture) {
                HStack(spacing: 5) {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 11))
                    Text(engine.t("录屏 / 共享屏幕时隐身", "Hide from Screen Share"))
                        .font(.system(size: 11.5, weight: .medium))
                }
            }

            // Overall window opacity slider (15% - 100%)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(engine.t("窗口不透明度", "Window Opacity")).font(.caption).foregroundColor(.secondary)
                    Spacer()
                    Text("\(Int((engine.hudWindowOpacity * 100).rounded()))%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                Slider(value: $engine.hudWindowOpacity, in: 0.15...1.0, step: 0.05)
            }

            Divider()

            // Theme presets
            VStack(alignment: .leading, spacing: 5) {
                Text(engine.t("玻璃基底", "Glass Style")).font(.caption).foregroundColor(.secondary)
                HStack(spacing: 6) {
                    ForEach(HUDTheme.allCases) { theme in
                        Button(action: {
                            engine.hudTheme = theme
                        }) {
                            Text(theme.rawValue)
                                .font(.system(size: 11, weight: engine.hudTheme == theme ? .bold : .regular))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(engine.hudTheme == theme ? Color.accentColor : Color.secondary.opacity(0.14))
                                .foregroundColor(engine.hudTheme == theme ? .white : .primary)
                                .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Liquid Glass Clear vs Regular
            Toggle("超清液态玻璃（Clear 光学折射）", isOn: $engine.hudGlassClear)
                .font(.system(size: 11.5))

            // Custom tint swatches
            VStack(alignment: .leading, spacing: 5) {
                Text("玻璃染色（叠加氛围色）").font(.caption).foregroundColor(.secondary)
                HStack(spacing: 8) {
                    ForEach(tintSwatches, id: \.name) { swatch in
                        let isSelected = engine.hudTintHex.caseInsensitiveCompare(swatch.hex) == .orderedSame
                        Button(action: {
                            engine.hudTintHex = swatch.hex
                        }) {
                            ZStack {
                                if swatch.hex.isEmpty {
                                    Circle()
                                        .fill(Color.white)
                                        .overlay(
                                            Image(systemName: "slash.circle")
                                                .font(.system(size: 11))
                                                .foregroundColor(.secondary)
                                        )
                                } else {
                                    Circle().fill(Color(hex: swatch.hex))
                                }
                            }
                            .frame(width: 22, height: 22)
                            .overlay(
                                Circle()
                                    .strokeBorder(isSelected ? Color.primary : Color.secondary.opacity(0.35), lineWidth: isSelected ? 2.2 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .help(swatch.name)
                    }
                }
            }

            // Tint intensity slider
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("着色浓度").font(.caption).foregroundColor(.secondary)
                    Spacer()
                    Text("\(Int((engine.hudOpacity * 100).rounded()))%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                Slider(value: $engine.hudOpacity, in: 0.10...0.90, step: 0.05)
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private func dockButton(_ title: String, icon: String, pos: HUDDockPosition) -> some View {
        Button(action: { onDockHUD(pos) }) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background(Color.secondary.opacity(0.14))
            .cornerRadius(6)
        }
        .buttonStyle(.plain)
    }

    private var currentStageSection: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if let pre = engine.preStartSeconds, let first = engine.activeSession.items.first {
                    HStack(spacing: 6) {
                        roomPill(name: first.roomName, hex: first.roomColorHex)
                        statusPill(text: "开场倒计时", color: Color(hex: "#2563EB"), forceWhiteText: true)
                    }
                    Text(first.title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(primaryText)
                        .lineLimit(1)
                    Text("计划开始 \(first.formattedStartTime)")
                        .font(.system(size: 11))
                        .foregroundColor(secondaryText)
                    let _ = pre
                } else if engine.isFinished {
                    HStack(spacing: 6) {
                        statusPill(text: "全部完成", color: Color(hex: "#059669"), forceWhiteText: true)
                    }
                    Text(engine.activeSession.name)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(primaryText)
                        .lineLimit(1)
                    Text("所有环节已主持完毕")
                        .font(.system(size: 11))
                        .foregroundColor(secondaryText)
                } else if let slot = engine.currentSlot {
                    HStack(spacing: 6) {
                        roomPill(name: slot.roomName, hex: slot.roomColorHex)
                        let isUrgentPhase = slot.isGap || slot.isFlex || slot.phaseKind == .enter || slot.phaseKind == .exit
                        statusPill(
                            text: slot.phaseLabel,
                            color: isUrgentPhase ? Color(hex: slot.phaseKind?.shortBadgeColorHex ?? "#F97316") : subtleFill,
                            forceWhiteText: isUrgentPhase
                        )
                        Text("\(engine.currentSlotIndex + 1)/\(engine.timelineSlots.count)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(secondaryText.opacity(0.85))
                    }

                    Text(slot.title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(primaryText)
                        .lineLimit(1)

                    HStack(spacing: 8) {
                        let shiftedStart = slot.plannedStartSeconds + engine.cascadeShiftSeconds
                        let shiftedEnd = slot.plannedEndSeconds + engine.cascadeShiftSeconds
                        Text("\(TimeFormatting.formatClock(secondsFromMidnight: shiftedStart)) – \(TimeFormatting.formatClock(secondsFromMidnight: shiftedEnd))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(secondaryText)

                        if let drift = engine.scheduleDriftSeconds, abs(drift) >= 30 {
                            let mins = drift / 60
                            let text = mins > 0 ? "滞后 +\(mins)m" : (mins < 0 ? "提前 \(abs(mins))m" : "基本准点")
                            Text(text)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(drift > 0 ? Color(hex: "#DC2626") : Color(hex: "#059669"))
                        }
                    }
                }
            }

            Spacer(minLength: 4)

            // Big countdown display
            VStack(alignment: .trailing, spacing: 2) {
                let displaySec = engine.preStartSeconds ?? engine.remainingSeconds
                Text(TimeFormatting.formatCountdown(displaySec))
                    .font(.system(size: 34, weight: .bold, design: .monospaced))
                    .foregroundColor(countdownColor)
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)

                Text(countdownSubtitle)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(countdownColor.opacity(0.85))
            }
        }
    }

    // MARK: - 5-Step Pipeline Stepper (讨论 ▸ 进场 ▸ 汇报 ▸ 点评 ▸ 离场)

    private var pipelineStepperSection: some View {
        Group {
            if let pipeline = engine.currentItemPipeline {
                HStack(spacing: 3) {
                    ForEach(Array(pipeline.phases.enumerated()), id: \.element.id) { idx, phase in
                        let isActive = idx == pipeline.activePhaseIndex
                        let isDone = idx < pipeline.activePhaseIndex
                        Button(action: {
                            engine.jumpToPhase(itemIndex: pipeline.itemIndex, phaseIndex: idx)
                        }) {
                            HStack(spacing: 2) {
                                if isDone {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 8, weight: .bold))
                                }
                                Text(phase.label)
                                    .font(.system(size: 10, weight: isActive ? .bold : .medium))
                            }
                            .padding(.horizontal, isActive ? 7 : 5)
                            .padding(.vertical, 2.5)
                            .background(
                                isActive
                                    ? Color(hex: phase.kind.shortBadgeColorHex)
                                    : (isDone ? subtleFill.opacity(0.6) : Color.clear)
                            )
                            .foregroundColor(
                                isActive
                                    ? .white
                                    : (isDone ? secondaryText.opacity(0.65) : secondaryText.opacity(0.9))
                            )
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("点击跳至「\(phase.label)」（\(phase.compactDurationText)）")

                        if idx + 1 < pipeline.phases.count {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 7.5, weight: .semibold))
                                .foregroundColor(secondaryText.opacity(0.45))
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(height: 20)
            } else if !engine.currentReviewerDisplayText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                // Single-phase item or gap: show participant roster strip (only when participants exist)
                HStack(spacing: 5) {
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 9.5))
                        .foregroundColor(secondaryText.opacity(0.8))
                    Text(engine.t("参与人：\(engine.currentReviewerDisplayText)", "Participants: \(engine.currentReviewerDisplayText)"))
                        .font(.system(size: 10.5))
                        .foregroundColor(secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                }
                .frame(height: 20)
            }
        }
    }

    private var countdownColor: Color {
        switch engine.alertLevel {
        case .overtime: return Color(hex: "#DC2626")
        case .flexTransition: return Color(hex: "#EA580C")
        case .warning: return Color(hex: "#D97706")
        case .finished: return Color(hex: "#059669")
        default: return primaryText
        }
    }

    private var countdownSubtitle: String {
        if engine.isFinished { return engine.t("已结束", "Finished") }
        if engine.preStartSeconds != nil { return engine.t("距开场", "Starts in") }
        if !engine.hasStarted { return engine.t("待开始", "Ready") }
        if engine.remainingSeconds < 0 { return engine.t("已超时", "Overtime") }
        if engine.currentSlot?.isGap == true { return engine.t("转场剩余", "Transition") }
        if let kind = engine.currentSlot?.phaseKind {
            switch kind {
            case .discuss: return engine.t("讨论剩余", "Discussion")
            case .enter:   return engine.t("进场引导", "Enter")
            case .report:  return engine.t("汇报剩余", "Remaining")
            case .review:  return engine.t("点评剩余", "Q&A left")
            case .exit:    return engine.t("离场换场", "Transition")
            case .flex:    return engine.t("弹性/转场", "Buffer")
            default: break
            }
        }
        return engine.isRunning ? engine.t("剩余时间", "Remaining") : engine.t("已暂停", "Paused")
    }

    private var progressBarSection: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.10))
                Capsule()
                    .fill(accentColor)
                    .frame(width: max(4, geo.size.width * engine.progressFraction))
            }
        }
        .frame(height: 5)
    }

    @ViewBuilder
    private var previewBannerSection: some View {
        if let preview = engine.previewedSessionAndItem {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "eye.fill")
                        .font(.system(size: 10))
                        .foregroundColor(Color(hex: "#2563EB"))

                    Text(engine.t("预览：\(preview.item.roomName) · \(preview.item.title)", "Preview: \(preview.item.roomName) · \(preview.item.title)"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(primaryText)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Button(action: {
                        engine.clearHUDPreview()
                    }) {
                        Label(engine.t("返回当前", "Back to Live"), systemImage: "arrow.uturn.backward")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color(hex: "#2563EB"))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .help(engine.t("返回正在计时的当前环节（计时不受影响）", "Return to the currently timed item"))
                }

                if preview.item.phases.count > 1 {
                    HStack(spacing: 4) {
                        ForEach(Array(preview.item.phases.enumerated()), id: \.element.id) { idx, phase in
                            let isSelectedPhase = (preview.phaseIndex ?? 0) == idx
                            Button(action: {
                                engine.previewInHUD(sessionID: preview.session.id, itemID: preview.item.id, phaseID: phase.id)
                            }) {
                                Text("\(phase.label) \(phase.compactDurationText)")
                                    .font(.system(size: 9.5, weight: isSelectedPhase ? .bold : .medium))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(isSelectedPhase ? Color(hex: "#2563EB").opacity(isDark ? 0.55 : 0.18) : subtleFill)
                                    .foregroundColor(isSelectedPhase ? (isDark ? .white : Color(hex: "#1D4ED8")) : secondaryText)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .fixedSize()
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color(hex: "#2563EB").opacity(isDark ? 0.22 : 0.11))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color(hex: "#2563EB").opacity(0.45), lineWidth: 0.8)
            )
        }
    }

    // MARK: - Unified Tab-Free Host Cue + Inline General Note Card

    private var unifiedCueCard: some View {
        let preview = engine.previewedSessionAndItem
        let info = engine.nextStepInfo
        let teleprompter = engine.liveTeleprompterInfo
        let isUrgent = (preview == nil) && info.isUrgentAction
        let badgeText: String = {
            if let preview {
                if let pIdx = preview.phaseIndex, preview.item.phases.indices.contains(pIdx) {
                    return engine.t("\(preview.item.phases[pIdx].label)主持词", "\(preview.item.phases[pIdx].label) Script")
                }
                return engine.t("\(preview.item.title)主持词", "\(preview.item.title) Script")
            }
            return teleprompter.isCustom ? teleprompter.title : info.badge
        }()

        let scriptKey = engine.currentHostScriptEditorKey
        let savedScript = engine.currentEditableHostScript
        let currentScriptValue = (localState.hostScriptDraftKey == scriptKey ? localState.hostScriptDraft : nil) ?? savedScript
        let isScriptDirty = (localState.hostScriptDraftKey == scriptKey && localState.hostScriptDraft != nil && localState.hostScriptDraft != savedScript)

        let noteKey = engine.currentActionNoteEditorKey
        let savedNote = engine.currentEditableActionNote
        let currentNoteValue = (localState.actionNoteDraftKey == noteKey ? localState.actionNoteDraft : nil) ?? savedNote
        let isNoteDirty = (localState.actionNoteDraftKey == noteKey && localState.actionNoteDraft != nil && localState.actionNoteDraft != savedNote)

        return VStack(alignment: .leading, spacing: 6) {
            // Header row: [Collapse] [Badge] [Sync Controls] ... [A- 14 A+]
            HStack(spacing: 5) {
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        localState.isHostScriptCollapsed.toggle()
                        if localState.isHostScriptCollapsed && localState.isActionNoteCollapsed {
                            localState.isActionNoteCollapsed = false
                        }
                    }
                }) {
                    Image(systemName: localState.isHostScriptCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundColor(secondaryText.opacity(0.85))
                        .frame(width: 12, height: 12)
                }
                .buttonStyle(.plain)
                .help(engine.t(localState.isHostScriptCollapsed ? "展开主持词" : "折叠主持词", localState.isHostScriptCollapsed ? "Expand Script" : "Collapse Script"))

                Text(badgeText)
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(isUrgent ? Color(hex: "#EA580C") : (isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.08)))
                    .foregroundColor(isUrgent ? .white : primaryText)
                    .clipShape(Capsule())
                    .lineLimit(1)

                if isScriptDirty {
                    Button(action: {
                        engine.updateCurrentHostScript(currentScriptValue)
                        localState.hostScriptDraft = nil
                        localState.justSyncedKind = "script"
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                            if localState.justSyncedKind == "script" { localState.justSyncedKind = nil }
                        }
                    }) {
                        Text(engine.t("确认同步", "Sync"))
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(hex: "#2563EB"))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .fixedSize()

                    Button(action: {
                        localState.hostScriptDraft = nil
                    }) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 9))
                            .foregroundColor(secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help(engine.t("放弃未同步修改", "Discard unsynced changes"))
                } else if localState.justSyncedKind == "script" {
                    Text(engine.t("✓ 已同步", "✓ Synced"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(Color(hex: "#059669"))
                        .fixedSize()
                } else if let copied = engine.lastCopiedFeedback {
                    Text("✓ \(copied)")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(Color(hex: "#059669"))
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                // Quick font-size stepper (A- / A+) for HUD host script & note
                HStack(spacing: 3) {
                    Button(action: {
                        engine.hudScriptFontSize = max(10.0, engine.hudScriptFontSize - 1.0)
                    }) {
                        Text("A-")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(engine.hudScriptFontSize <= 10.0 ? secondaryText.opacity(0.4) : primaryText.opacity(0.85))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.06))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(engine.hudScriptFontSize <= 10.0)
                    .help("缩小主持词与备忘字号")

                    Text("\(Int(engine.hudScriptFontSize))")
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundColor(secondaryText.opacity(0.85))

                    Button(action: {
                        engine.hudScriptFontSize = min(22.0, engine.hudScriptFontSize + 1.0)
                    }) {
                        Text("A+")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(engine.hudScriptFontSize >= 22.0 ? secondaryText.opacity(0.4) : primaryText.opacity(0.85))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.06))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(engine.hudScriptFontSize >= 22.0)
                    .help("放大主持词与备忘字号")
                }
            }

            // Spoken Host Script / Stage Cue (collapsible; drafted locally, click 确认同步 to persist & sync)
            if !localState.isHostScriptCollapsed {
                NativeTextEditor(
                    text: Binding(
                        get: { currentScriptValue },
                        set: { newVal in
                            localState.hostScriptDraftKey = scriptKey
                            localState.hostScriptDraft = newVal
                        }
                    ),
                    fontSize: CGFloat(engine.hudScriptFontSize)
                )
                .id(scriptKey)
                .frame(minHeight: 54, maxHeight: .infinity)
                .layoutPriority(2)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(isScriptDirty ? Color(hex: "#2563EB").opacity(0.65) : subtleBorder.opacity(0.4), lineWidth: isScriptDirty ? 1.0 : 0.6)
                )
            }

            // Native AppKit draggable split handle (overrides mouseDownCanMoveWindow so the panel doesn't hijack drags)
            if !localState.isHostScriptCollapsed && !localState.isActionNoteCollapsed {
                ZStack {
                    Rectangle()
                        .fill(subtleBorder.opacity(0.4))
                        .frame(height: 0.7)
                    Capsule()
                        .fill(secondaryText.opacity(0.42))
                        .frame(width: 36, height: 3.5)
                    VerticalSplitDragHandle(
                        onDragStart: {
                            localState.dragStartNoteHeight = localState.noteBoxHeight
                        },
                        onDragDeltaY: { deltaY in
                            // In macOS screen coordinates, dragging UP gives positive deltaY -> grow lower note box
                            let base = localState.dragStartNoteHeight ?? localState.noteBoxHeight
                            localState.noteBoxHeight = min(460, max(48, base + deltaY))
                        },
                        onDragEnd: {
                            localState.dragStartNoteHeight = nil
                        },
                        onDoubleClick: {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                localState.noteBoxHeight = 112
                            }
                        }
                    )
                }
                .frame(height: 12)
                .help(engine.t("上下拖动调节主持词与备忘高度（双击还原）", "Drag vertically to resize Script / Notes (double-click to reset)"))
            } else {
                Rectangle()
                    .fill(subtleBorder.opacity(0.45))
                    .frame(height: 0.7)
            }

            HStack(spacing: 5) {
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        localState.isActionNoteCollapsed.toggle()
                        if localState.isActionNoteCollapsed && localState.isHostScriptCollapsed {
                            localState.isHostScriptCollapsed = false
                        }
                    }
                }) {
                    Image(systemName: localState.isActionNoteCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundColor(secondaryText.opacity(0.85))
                        .frame(width: 12, height: 12)
                }
                .buttonStyle(.plain)
                .help(engine.t(localState.isActionNoteCollapsed ? "展开备忘" : "折叠备忘", localState.isActionNoteCollapsed ? "Expand Notes" : "Collapse Notes"))

                Image(systemName: "note.text")
                    .font(.system(size: 9))
                    .foregroundColor(secondaryText.opacity(0.85))
                Text(engine.t("本环节备忘 / 行动项", "Item Notes / Actions"))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundColor(secondaryText.opacity(0.85))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if isNoteDirty {
                    Button(action: {
                        localState.actionNoteDraft = nil
                    }) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 9))
                            .foregroundColor(secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help(engine.t("放弃未同步修改", "Discard unsynced changes"))

                    Button(action: {
                        engine.updateCurrentActionNote(currentNoteValue)
                        localState.actionNoteDraft = nil
                        localState.justSyncedKind = "note"
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                            if localState.justSyncedKind == "note" { localState.justSyncedKind = nil }
                        }
                    }) {
                        Text(engine.t("确认同步", "Sync"))
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(hex: "#2563EB"))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                } else if localState.justSyncedKind == "note" {
                    Text(engine.t("✓ 已同步", "✓ Synced"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(Color(hex: "#059669"))
                        .fixedSize()
                }
            }

            if !localState.isActionNoteCollapsed {
                if localState.isHostScriptCollapsed {
                    NativeTextEditor(
                        text: Binding(
                            get: { currentNoteValue },
                            set: { newVal in
                                localState.actionNoteDraftKey = noteKey
                                localState.actionNoteDraft = newVal
                            }
                        ),
                        fontSize: CGFloat(engine.hudScriptFontSize)
                    )
                    .id(noteKey)
                    .frame(minHeight: 60, maxHeight: .infinity)
                    .layoutPriority(2)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(isNoteDirty ? Color(hex: "#2563EB").opacity(0.65) : subtleBorder.opacity(0.4), lineWidth: isNoteDirty ? 1.0 : 0.6)
                    )
                } else {
                    NativeTextEditor(
                        text: Binding(
                            get: { currentNoteValue },
                            set: { newVal in
                                localState.actionNoteDraftKey = noteKey
                                localState.actionNoteDraft = newVal
                            }
                        ),
                        fontSize: CGFloat(engine.hudScriptFontSize)
                    )
                    .id(noteKey)
                    .frame(height: localState.noteBoxHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(isNoteDirty ? Color(hex: "#2563EB").opacity(0.65) : subtleBorder.opacity(0.4), lineWidth: isNoteDirty ? 1.0 : 0.6)
                    )
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isUrgent ? Color(hex: "#F97316").opacity(isDark ? 0.22 : 0.16) : subtleFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isUrgent ? Color(hex: "#F97316").opacity(0.55) : subtleBorder.opacity(0.5), lineWidth: 0.8)
        )
        .onChange(of: scriptKey) { _ in
            if localState.hostScriptDraftKey != scriptKey {
                localState.hostScriptDraft = nil
            }
        }
        .onChange(of: noteKey) { _ in
            if localState.actionNoteDraftKey != noteKey {
                localState.actionNoteDraft = nil
            }
        }
    }

    private var controlsSection: some View {
        VStack(spacing: 7) {
            if !engine.hasStarted {
                HStack(spacing: 8) {
                    Button(action: { engine.startLiveSync() }) {
                        Label(engine.t("按当前时间同步", "Live Sync"), systemImage: "clock.arrow.circlepath")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(Color(hex: "#2563EB"))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button(action: { engine.startFromItem(itemIndex: 0, rehearsal: true) }) {
                        Label(engine.t("从头演练", "Rehearse"), systemImage: "play.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(subtleFill)
                            .foregroundColor(primaryText)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                HStack(spacing: 6) {
                    hudIconBtn("backward.end.fill", help: engine.t("上一阶段", "Previous Stage")) { engine.previousStage() }
                    hudIconBtn(engine.isRunning ? "pause.fill" : "play.fill", help: engine.isRunning ? engine.t("暂停", "Pause") : engine.t("继续", "Resume"), prominent: true) {
                        engine.togglePlayPause()
                    }
                    hudIconBtn("forward.end.fill", help: engine.t("下一阶段", "Next Stage")) { engine.nextStage() }

                    Divider()
                        .frame(height: 16)
                        .background(secondaryText.opacity(0.3))

                    hudTextBtn("+1m") { engine.addTime(seconds: 60) }
                    hudTextBtn("+2m") { engine.addTime(seconds: 120) }

                    Spacer()

                    Button(action: { engine.cascadeDelay.toggle() }) {
                        HStack(spacing: 3) {
                            Image(systemName: engine.cascadeDelay ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 10))
                            Text(engine.t("顺延后续", "Cascade"))
                                .font(.system(size: 10, weight: .medium))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(engine.cascadeDelay ? Color(hex: "#F59E0B").opacity(isDark ? 0.30 : 0.22) : subtleFill)
                        .foregroundColor(engine.cascadeDelay ? (isDark ? Color(hex: "#FCD34D") : Color(hex: "#B45309")) : primaryText.opacity(0.88))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("关闭：加时吃弹性，守原定时间表；开启：加时同步顺延后续环节")

                    Button(action: { engine.startLiveSync() }) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 11))
                            .frame(width: 26, height: 24)
                            .background(subtleFill)
                            .foregroundColor(primaryText.opacity(0.88))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("重新同步到当前系统时间")
                }
            }
        }
    }

    private func roomPill(name: String, hex: String) -> some View {
        Text(name)
            .font(.system(size: 11, weight: .bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 2.5)
            .background(Color(hex: hex))
            .foregroundColor(.white)
            .clipShape(Capsule())
    }

    private func statusPill(text: String, color: Color, forceWhiteText: Bool) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(color)
            .foregroundColor(forceWhiteText ? .white : primaryText)
            .clipShape(Capsule())
    }

    private func hudIconBtn(_ systemName: String, help: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 28, height: 24)
                .background(prominent ? accentColor : subtleFill)
                .foregroundColor(prominent ? .white : primaryText)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func hudTextBtn(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(subtleFill)
                .foregroundColor(primaryText)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func scriptOptionButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: {
            action()
            localState.showScriptPopover = false
        }) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .foregroundColor(.accentColor)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12))
                    .foregroundColor(.primary)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func cycleSpeed() {
        switch engine.speedMultiplier {
        case 1: engine.speedMultiplier = 5
        case 5: engine.speedMultiplier = 10
        default: engine.speedMultiplier = 1
        }
    }
}

/// Native AppKit drag handle that opts out of `isMovableByWindowBackground`
/// so dragging vertically resizes the split smoothly inside the floating HUD panel.
private struct VerticalSplitDragHandle: NSViewRepresentable {
    var onDragStart: () -> Void
    var onDragDeltaY: (CGFloat) -> Void
    var onDragEnd: () -> Void
    var onDoubleClick: () -> Void

    func makeNSView(context: Context) -> SplitDragNSView {
        let view = SplitDragNSView()
        view.onDragStart = onDragStart
        view.onDragDeltaY = onDragDeltaY
        view.onDragEnd = onDragEnd
        view.onDoubleClick = onDoubleClick
        return view
    }

    func updateNSView(_ nsView: SplitDragNSView, context: Context) {
        nsView.onDragStart = onDragStart
        nsView.onDragDeltaY = onDragDeltaY
        nsView.onDragEnd = onDragEnd
        nsView.onDoubleClick = onDoubleClick
    }

    final class SplitDragNSView: NSView {
        var onDragStart: (() -> Void)?
        var onDragDeltaY: ((CGFloat) -> Void)?
        var onDragEnd: (() -> Void)?
        var onDoubleClick: (() -> Void)?
        private var trackingAreaRef: NSTrackingArea?
        private var isHovering = false {
            didSet { needsDisplay = true }
        }

        override var mouseDownCanMoveWindow: Bool { false }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let existing = trackingAreaRef {
                removeTrackingArea(existing)
            }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            trackingAreaRef = area
        }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .resizeUpDown)
        }

        override func cursorUpdate(with event: NSEvent) {
            NSCursor.resizeUpDown.set()
        }

        override func mouseEntered(with event: NSEvent) {
            isHovering = true
            NSCursor.resizeUpDown.set()
        }

        override func mouseExited(with event: NSEvent) {
            isHovering = false
            NSCursor.arrow.set()
        }

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            guard isHovering else { return }
            let pillWidth: CGFloat = 46
            let pillHeight: CGFloat = 4
            let rect = NSRect(
                x: (bounds.width - pillWidth) / 2,
                y: (bounds.height - pillHeight) / 2,
                width: pillWidth,
                height: pillHeight
            )
            NSColor.controlAccentColor.withAlphaComponent(0.85).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2).fill()
        }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                onDoubleClick?()
                return
            }
            let startY = NSEvent.mouseLocation.y
            onDragStart?()
            NSCursor.resizeUpDown.set()

            guard let win = self.window else { return }
            let wasMovable = win.isMovableByWindowBackground
            win.isMovableByWindowBackground = false
            defer {
                win.isMovableByWindowBackground = wasMovable
                onDragEnd?()
            }

            while let next = win.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
                if next.type == .leftMouseUp {
                    break
                }
                NSCursor.resizeUpDown.set()
                let deltaY = NSEvent.mouseLocation.y - startY
                onDragDeltaY?(deltaY)
            }
        }
    }
}
