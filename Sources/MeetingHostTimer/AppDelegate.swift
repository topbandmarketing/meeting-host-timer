import AppKit
import Combine
import SwiftUI

final class MovableHostingView<Content: View>: NSHostingView<Content> {
    override var mouseDownCanMoveWindow: Bool { true }
}

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isMovableByWindowBackground = true
        self.hidesOnDeactivate = false
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let engine = TimerEngine()

    private var statusItem: NSStatusItem!
    private var hudPanel: FloatingPanel!
    private var glassBackgroundView: NSView?
    private var hudHostingView: NSView?
    private var editorWindow: NSWindow?
    private let editorVM = EditorViewModel()
    private let hudLocalState = HUDLocalState()
    private var agentBridge: AgentBridge?
    private var cancellables = Set<AnyCancellable>()

    private let hudOriginKey = "MeetingHostTimer.HUDOrigin"
    private let hudWidthKey = "MeetingHostTimer.HUDWidth"
    private let hudExpandedHeightKey = "MeetingHostTimer.HUDExpandedHeight"

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        setupMenuBar()
        setupFloatingHUD()
        bindEngineToMenuBar()
        bindAppearanceToGlass()
        agentBridge = AgentBridge(engine: engine, appDelegate: self)

        openEditor()
        showHUD()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            agentBridge?.handleURL(url)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openEditor()
        showHUD()
        return true
    }

    // MARK: - Menu Bar

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.title = "主持计时"
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        }
        rebuildMenu()
    }

    private func rebuildMenu() {
        let menu = NSMenu()

        let hudToggle = NSMenuItem(
            title: (hudPanel?.isVisible ?? false) ? "隐藏置顶悬浮窗" : "显示置顶悬浮窗",
            action: #selector(toggleHUD),
            keyEquivalent: "h"
        )
        hudToggle.target = self
        menu.addItem(hudToggle)

        let editorItem = NSMenuItem(
            title: "打开议程定制编辑器…",
            action: #selector(openEditor),
            keyEquivalent: ","
        )
        editorItem.target = self
        menu.addItem(editorItem)

        let clipboardImportItem = NSMenuItem(
            title: "从剪贴板一键导入 Markdown 日程",
            action: #selector(actionImportFromClipboard),
            keyEquivalent: "i"
        )
        clipboardImportItem.target = self
        menu.addItem(clipboardImportItem)

        menu.addItem(.separator())

        let liveSyncItem = NSMenuItem(
            title: "按当前时间同步",
            action: #selector(actionLiveSync),
            keyEquivalent: "s"
        )
        liveSyncItem.target = self
        menu.addItem(liveSyncItem)

        let nextItem = NSMenuItem(
            title: "跳到下一阶段",
            action: #selector(actionNextStage),
            keyEquivalent: "n"
        )
        nextItem.target = self
        menu.addItem(nextItem)

        let copyScriptItem = NSMenuItem(
            title: "一键复制当前提醒话术",
            action: #selector(actionCopyCurrentScript),
            keyEquivalent: "c"
        )
        copyScriptItem.target = self
        menu.addItem(copyScriptItem)

        let muteItem = NSMenuItem(
            title: engine.isMuted ? "取消静音" : "静音提示音",
            action: #selector(actionToggleMute),
            keyEquivalent: "m"
        )
        muteItem.target = self
        menu.addItem(muteItem)

        menu.addItem(.separator())

        // Stealth & Docking controls
        let stealthItem = NSMenuItem(
            title: "录屏 / 共享屏幕时隐身",
            action: #selector(actionToggleStealth),
            keyEquivalent: ""
        )
        stealthItem.target = self
        stealthItem.state = engine.isHiddenFromScreenCapture ? .on : .off
        menu.addItem(stealthItem)

        let dockSubmenu = NSMenu()
        for pos in HUDDockPosition.allCases {
            let dItem = NSMenuItem(
                title: "顶部\(pos.rawValue)",
                action: #selector(actionDockHUD(_:)),
                keyEquivalent: ""
            )
            dItem.target = self
            dItem.representedObject = pos.rawValue
            dockSubmenu.addItem(dItem)
        }
        let dockMenuItem = NSMenuItem(title: "悬浮窗快捷停靠", action: nil, keyEquivalent: "")
        dockMenuItem.submenu = dockSubmenu
        menu.addItem(dockMenuItem)

        menu.addItem(.separator())

        let sessionSubmenu = NSMenu()
        for session in engine.sessions {
            let item = NSMenuItem(
                title: session.name,
                action: #selector(actionSelectSession(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = session.id
            item.state = (session.id == engine.activeSessionID) ? .on : .off
            sessionSubmenu.addItem(item)
        }
        let switchMenuItem = NSMenuItem(title: "切换会议场次", action: nil, keyEquivalent: "")
        switchMenuItem.submenu = sessionSubmenu
        menu.addItem(switchMenuItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "退出主持计时",
            action: #selector(actionQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func bindEngineToMenuBar() {
        engine.objectWillChange
            .throttle(for: .milliseconds(250), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] _ in
                guard let self = self else { return }
                self.statusItem.button?.title = self.engine.menuBarTitle
            }
            .store(in: &cancellables)

        engine.$sessions
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        engine.$activeSessionID
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        engine.$isMuted
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)

        engine.$isHiddenFromScreenCapture
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.applyWindowBehavior()
                self?.rebuildMenu()
            }
            .store(in: &cancellables)

        engine.$hudWindowOpacity
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.applyWindowBehavior()
            }
            .store(in: &cancellables)
    }

    private func bindAppearanceToGlass() {
        Publishers.CombineLatest4(
            engine.$hudTheme,
            engine.$hudOpacity,
            engine.$hudTintHex,
            engine.$hudGlassClear
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, _, _ in
            self?.applyGlassAppearance()
        }
        .store(in: &cancellables)
    }

    // MARK: - Floating HUD with Native Apple Liquid Glass (NSGlassEffectView)

    private func setupFloatingHUD() {
        let savedW = UserDefaults.standard.double(forKey: hudWidthKey)
        let savedH = UserDefaults.standard.double(forKey: hudExpandedHeightKey)
        let width = (savedW >= Double(FloatingHUDView.minWidth) && savedW <= Double(FloatingHUDView.maxWidth))
            ? CGFloat(savedW)
            : FloatingHUDView.defaultWidth
        let height = (savedH >= Double(FloatingHUDView.expandedHeight) && savedH <= 860)
            ? CGFloat(savedH)
            : FloatingHUDView.expandedHeight
        let initialSize = NSSize(width: width, height: height)
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var origin = NSPoint(
            x: screenFrame.maxX - initialSize.width - 24,
            y: screenFrame.maxY - initialSize.height - 24
        )
        if let saved = UserDefaults.standard.string(forKey: hudOriginKey) {
            let parsed = NSPointFromString(saved)
            if screenFrame.contains(parsed) {
                origin = parsed
            }
        }

        hudPanel = FloatingPanel(contentRect: NSRect(origin: origin, size: initialSize))
        hudPanel.delegate = self
        hudPanel.minSize = NSSize(width: FloatingHUDView.minWidth, height: FloatingHUDView.expandedHeight)
        hudPanel.maxSize = NSSize(width: FloatingHUDView.maxWidth, height: 860)

        let hudView = FloatingHUDView(
            engine: engine,
            localState: hudLocalState,
            onOpenEditor: { [weak self] in self?.openEditor() },
            onHideHUD: { [weak self] in self?.hideHUD() },
            onResizeForMode: { [weak self] compact in self?.resizeHUD(compact: compact) },
            onDockHUD: { [weak self] position in self?.dockHUD(to: position) }
        )
        let hosting = MovableHostingView(rootView: hudView)
        hosting.frame = NSRect(origin: .zero, size: initialSize)
        hosting.autoresizingMask = [.width, .height]
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.layer?.cornerRadius = 22
        hosting.layer?.cornerCurve = .continuous
        hosting.layer?.masksToBounds = true
        self.hudHostingView = hosting

        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: NSRect(origin: .zero, size: initialSize))
            glass.cornerRadius = 22
            glass.autoresizingMask = [.width, .height]
            glass.wantsLayer = true
            glass.layer?.cornerRadius = 22
            glass.layer?.cornerCurve = .continuous
            glass.layer?.masksToBounds = true
            glass.contentView = hosting
            if #available(macOS 27.0, *) {
                glass.effectIsInteractive = true
            }
            // NSGlassEffectView renders its own native rounded glass shadow; disable NSPanel's rectangular shadow
            hudPanel.hasShadow = false
            self.glassBackgroundView = glass
            hudPanel.contentView = glass
        } else {
            let vev = NSVisualEffectView(frame: NSRect(origin: .zero, size: initialSize))
            vev.blendingMode = .behindWindow
            vev.state = .active
            vev.material = .hudWindow
            vev.wantsLayer = true
            vev.layer?.cornerRadius = 22
            vev.layer?.cornerCurve = .continuous
            vev.layer?.masksToBounds = true
            vev.addSubview(hosting)
            self.glassBackgroundView = vev
            hudPanel.contentView = vev
        }

        applyGlassAppearance()
        applyWindowBehavior()
    }

    private func applyWindowBehavior() {
        guard let panel = hudPanel else { return }
        panel.sharingType = engine.isHiddenFromScreenCapture ? .none : .readOnly
        let clampedAlpha = CGFloat(min(1.0, max(0.15, engine.hudWindowOpacity)))
        panel.alphaValue = clampedAlpha
    }

    private func applyGlassAppearance() {
        let isDark = engine.hudTheme.isLightText
        let radius: CGFloat = engine.isCompactHUD ? 25 : 22
        hudPanel?.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)

        hudHostingView?.layer?.cornerRadius = radius
        hudHostingView?.layer?.cornerCurve = .continuous
        hudHostingView?.layer?.masksToBounds = true

        if #available(macOS 26.0, *), let glass = glassBackgroundView as? NSGlassEffectView {
            glass.style = engine.hudGlassClear ? .clear : .regular
            glass.cornerRadius = radius
            glass.layer?.cornerRadius = radius
            glass.layer?.cornerCurve = .continuous
            glass.layer?.masksToBounds = true
            glass.tintColor = resolveNSGlassTint()
            hudPanel?.hasShadow = false
        } else if let vev = glassBackgroundView as? NSVisualEffectView {
            vev.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            vev.layer?.cornerRadius = radius
            vev.layer?.cornerCurve = .continuous
            vev.layer?.masksToBounds = true
            hudPanel?.invalidateShadow()
        }
    }

    private func resolveNSGlassTint() -> NSColor? {
        let customHex = engine.hudTintHex.trimmingCharacters(in: .whitespacesAndNewlines)
        let alpha = CGFloat(min(0.65, max(0.05, engine.hudOpacity * 0.55)))
        if !customHex.isEmpty, let c = nsColorFromHex(customHex) {
            return c.withAlphaComponent(alpha)
        }
        switch engine.hudTheme {
        case .lightGlass:
            return NSColor.white.withAlphaComponent(alpha * 0.45)
        case .oceanGlass:
            return NSColor(calibratedRed: 0.25, green: 0.55, blue: 0.98, alpha: alpha * 0.55)
        case .warmGlass:
            return NSColor(calibratedRed: 0.98, green: 0.85, blue: 0.55, alpha: alpha * 0.5)
        case .darkGlass:
            return NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.16, alpha: alpha * 0.85)
        }
    }

    private func nsColorFromHex(_ hex: String) -> NSColor? {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6 else { return nil }
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = CGFloat((int >> 16) & 0xFF) / 255.0
        let g = CGFloat((int >> 8) & 0xFF) / 255.0
        let b = CGFloat(int & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    private func resizeHUD(compact: Bool) {
        guard let panel = hudPanel else { return }
        let savedH = UserDefaults.standard.double(forKey: hudExpandedHeightKey)
        let expandedH: CGFloat = (savedH >= Double(FloatingHUDView.expandedHeight) && savedH <= 860)
            ? CGFloat(savedH)
            : FloatingHUDView.expandedHeight
        let targetHeight: CGFloat = compact ? FloatingHUDView.compactHeight : expandedH
        let currentFrame = panel.frame
        let deltaH = targetHeight - currentFrame.height
        if compact {
            panel.minSize = NSSize(width: FloatingHUDView.minWidth, height: FloatingHUDView.compactHeight)
            panel.maxSize = NSSize(width: FloatingHUDView.maxWidth, height: FloatingHUDView.compactHeight)
        } else {
            panel.minSize = NSSize(width: FloatingHUDView.minWidth, height: FloatingHUDView.expandedHeight)
            panel.maxSize = NSSize(width: FloatingHUDView.maxWidth, height: 860)
        }
        let newFrame = NSRect(
            x: currentFrame.origin.x,
            y: currentFrame.origin.y - deltaH,
            width: currentFrame.width,
            height: targetHeight
        )
        panel.setFrame(newFrame, display: true, animate: true)
        applyGlassAppearance()
    }

    func windowDidResize(_ notification: Notification) {
        if let win = notification.object as? NSWindow, win === hudPanel {
            UserDefaults.standard.set(Double(win.frame.width), forKey: hudWidthKey)
            if !engine.isCompactHUD {
                UserDefaults.standard.set(Double(win.frame.height), forKey: hudExpandedHeightKey)
            }
        }
    }

    func dockHUD(to position: HUDDockPosition) {
        guard let panel = hudPanel else { return }
        let screenFrame = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let margin: CGFloat = 24
        let size = panel.frame.size
        let targetY = screenFrame.maxY - size.height - margin
        let targetX: CGFloat
        switch position {
        case .left:
            targetX = screenFrame.minX + margin
        case .center:
            targetX = screenFrame.midX - size.width / 2.0
        case .right:
            targetX = screenFrame.maxX - size.width - margin
        }
        let newFrame = NSRect(origin: NSPoint(x: targetX, y: targetY), size: size)
        panel.setFrame(newFrame, display: true, animate: true)
        UserDefaults.standard.set(NSStringFromPoint(newFrame.origin), forKey: hudOriginKey)
        showHUD()
    }

    func windowDidMove(_ notification: Notification) {
        if let win = notification.object as? NSWindow, win === hudPanel {
            UserDefaults.standard.set(NSStringFromPoint(win.frame.origin), forKey: hudOriginKey)
        }
    }

    func showHUD() {
        hudPanel.orderFrontRegardless()
        rebuildMenu()
    }

    func hideHUD() {
        hudPanel.orderOut(nil)
        rebuildMenu()
    }

    @objc private func toggleHUD() {
        if hudPanel.isVisible {
            hideHUD()
        } else {
            showHUD()
        }
    }

    // MARK: - Editor Window

    @objc func openEditor() {
        editorVM.selectedSessionID = engine.activeSessionID
        if let activeItemID = engine.activeHostScriptItemID {
            editorVM.selectedItemID = activeItemID
        }
        if let existing = editorWindow {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let editorView = EditorView(engine: engine, vm: editorVM) { [weak self] in
            self?.showHUD()
        }
        let hosting = NSHostingController(rootView: editorView)
        let window = NSWindow(contentViewController: hosting)
        window.title = "主持议程定制编辑器 · 主持计时"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 880, height: 660))
        window.center()
        window.isReleasedWhenClosed = false
        self.editorWindow = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Menu Actions

    @objc private func actionLiveSync() {
        engine.startLiveSync()
        showHUD()
    }

    @objc private func actionNextStage() {
        engine.nextStage()
    }

    @objc private func actionCopyCurrentScript() {
        engine.copyScriptToClipboard(.contextual)
    }

    @objc private func actionToggleMute() {
        engine.isMuted.toggle()
    }

    @objc private func actionToggleStealth() {
        engine.isHiddenFromScreenCapture.toggle()
    }

    @objc private func actionDockHUD(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let pos = HUDDockPosition(rawValue: raw) {
            dockHUD(to: pos)
        }
    }

    @objc private func actionImportFromClipboard() {
        if let result = engine.importFromClipboard(autoExpandFiveStep: false, activate: true) {
            editorVM.selectedSessionID = result.session.id
            let msg = result.sessions.count > 1
                ? "已导入 \(result.sessions.count) 个场次"
                : "已导入「\(result.session.name)」"
            engine.showCopiedFeedback(msg)
            showHUD()
        } else {
            openEditor()
            editorVM.showMarkdownImportSheet = true
        }
    }

    @objc private func actionSelectSession(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID {
            engine.selectSession(id)
            showHUD()
        }
    }

    @objc private func actionQuit() {
        NSApp.terminate(nil)
    }
}
