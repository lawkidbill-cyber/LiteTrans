import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let selectionMonitor = SelectionMonitor()

    private var toolbarPanel: FloatingPanel?
    private var cardPanel: FloatingPanel?
    private var settingsWindow: NSWindow?

    private let cardViewModel = TranslationCardViewModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        setupMainMenuForEditShortcuts()
        setupMenuBar()
        setupCardCallbacks()
        setupSelectionMonitor()
        setupHotKeys()

        // Always open Settings on launch when Accessibility isn't granted yet (or on first run)
        // so the user immediately sees the app, Settings UI, and permission toggle!
        let hasLaunchedBefore = UserDefaults.standard.bool(forKey: "litetrans.hasLaunched.v1")
        if !PermissionsHelper.isAccessibilityGranted || !hasLaunchedBefore {
            UserDefaults.standard.set(true, forKey: "litetrans.hasLaunched.v1")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.openSettingsWindow()
            }
        }
    }

    /// Re-opening LiteTrans.app from Finder/Spotlight immediately opens the Settings window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettingsWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        selectionMonitor.stop()
        GlobalHotKeyManager.shared.unregisterAll()
        TTSService.shared.stop()
    }

    /// Installs a minimal Edit menu so ⌘C / ⌘V / ⌘X / ⌘A / ⌘Z / ⌘W work in all TextFields & SecureFields.
    private func setupMainMenuForEditShortcuts() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出轻译", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    // MARK: - Menu Bar

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "bubble.left.and.bubble.right.fill", accessibilityDescription: "轻译")
            image?.isTemplate = true
            button.image = image
            button.imagePosition = .imageLeading
            button.title = ""
            button.toolTip = "LiteTrans 轻译（点击打开菜单与设置）"
        }
        self.statusItem = item
        rebuildStatusMenu()
    }

    private func rebuildStatusMenu() {
        let menu = NSMenu()
        let settings = AppSettings.shared

        if !PermissionsHelper.isAccessibilityGranted {
            let warnItem = NSMenuItem(title: "⚠️ 未授权辅助功能（点此开启自动划词）", action: #selector(openSettingsWindow), keyEquivalent: "")
            warnItem.target = self
            menu.addItem(warnItem)
            menu.addItem(.separator())
        }

        if let pauseText = settings.pauseStatusSummary {
            let resumeItem = NSMenuItem(title: "⏸ \(pauseText)（点击立即恢复）", action: #selector(menuResumeAutoSelection), keyEquivalent: "")
            resumeItem.target = self
            menu.addItem(resumeItem)
            menu.addItem(.separator())
        }

        let inputLabel = settings.binding(for: .inputTranslate).map { "输入翻译 (\($0.displayString))" } ?? "输入翻译"
        let inputItem = NSMenuItem(title: inputLabel, action: #selector(menuInputTranslate), keyEquivalent: "")
        inputItem.target = self
        menu.addItem(inputItem)

        let selLabel = settings.binding(for: .translateSelection).map { "划词翻译 (\($0.displayString))" } ?? "划词翻译"
        let selectionItem = NSMenuItem(title: selLabel, action: #selector(menuSelectionTranslate), keyEquivalent: "")
        selectionItem.target = self
        menu.addItem(selectionItem)

        let ocrLabel = settings.binding(for: .screenshotOCR).map { "截图翻译 OCR (\($0.displayString))" } ?? "截图翻译 OCR"
        let ocrItem = NSMenuItem(title: ocrLabel, action: #selector(menuScreenshotTranslate), keyEquivalent: "")
        ocrItem.target = self
        menu.addItem(ocrItem)

        menu.addItem(.separator())

        let modeMenu = NSMenu()
        for mode in RoutingMode.allCases {
            let mItem = NSMenuItem(title: mode.title, action: #selector(menuSelectRoutingMode(_:)), keyEquivalent: "")
            mItem.target = self
            mItem.representedObject = mode.rawValue
            mItem.state = settings.routingMode == mode ? .on : .off
            modeMenu.addItem(mItem)
        }
        let modeParent = NSMenuItem(title: "翻译策略：\(settings.routingMode.title)", action: nil, keyEquivalent: "")
        modeParent.submenu = modeMenu
        menu.addItem(modeParent)

        let autoToolbarItem = NSMenuItem(title: "划词自动弹出", action: #selector(menuToggleAutoToolbar), keyEquivalent: "")
        autoToolbarItem.target = self
        autoToolbarItem.state = settings.autoPopupToolbar ? .on : .off
        menu.addItem(autoToolbarItem)

        let pauseMenu = NSMenu()
        let p30 = NSMenuItem(title: "暂停 30 分钟", action: #selector(menuPause30Min), keyEquivalent: "")
        p30.target = self
        pauseMenu.addItem(p30)
        let pSession = NSMenuItem(title: "本次运行禁用（重启后恢复）", action: #selector(menuDisableThisSession), keyEquivalent: "")
        pSession.target = self
        pauseMenu.addItem(pSession)
        if settings.isAutoSelectionTemporarilyDisabled {
            pauseMenu.addItem(.separator())
            let resume = NSMenuItem(title: "立即恢复自动划词", action: #selector(menuResumeAutoSelection), keyEquivalent: "")
            resume.target = self
            pauseMenu.addItem(resume)
        }
        let pauseParent = NSMenuItem(title: "临时禁用划词", action: nil, keyEquivalent: "")
        pauseParent.submenu = pauseMenu
        menu.addItem(pauseParent)

        let launchItem = NSMenuItem(title: "开机自动启动", action: #selector(menuToggleLaunchAtLogin), keyEquivalent: "")
        launchItem.target = self
        launchItem.state = settings.launchAtLogin ? .on : .off
        menu.addItem(launchItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "偏好设置与翻译源...", action: #selector(openSettingsWindow), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quitItem = NSMenuItem(title: "退出轻译", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem?.menu = menu
    }

    // MARK: - Wiring

    private func setupCardCallbacks() {
        cardViewModel.onRequestDismiss = { [weak self] in
            self?.hideCard(force: true)
        }
        cardViewModel.onOpenSettings = { [weak self] in
            self?.openSettingsWindow()
        }
        cardViewModel.onContentHeightChanged = { [weak self] in
            self?.cardPanel?.resizeToFitContent(animated: false)
        }
        cardViewModel.onRequestTextFocus = { [weak self] in
            self?.cardPanel?.focusForTextInput()
        }
    }

    private func setupSelectionMonitor() {
        selectionMonitor.onSelectionDetected = { [weak self] capture in
            guard let self else { return }
            let cardVisible = self.cardPanel?.isVisible == true
            if AppSettings.shared.selectionBehavior == .translateDirectly || cardVisible {
                self.showTranslationCard(
                    text: capture.text,
                    action: .translate,
                    anchor: cardVisible ? nil : capture.mouseLocation,
                    sourceApp: capture.sourceApp,
                    showSourceEditor: false,
                    isOCR: false
                )
            } else {
                self.showSelectionToolbar(for: capture)
            }
        }
        selectionMonitor.onDismissRequested = { [weak self] in
            self?.hideToolbar()
            self?.hideCard(force: false)
        }
        selectionMonitor.start()
    }

    private func setupHotKeys() {
        GlobalHotKeyManager.shared.onAction = { [weak self] action in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch action {
                case .translateSelection:
                    await self.triggerSelectionTranslate()
                case .screenshotOCR:
                    await self.triggerScreenshotTranslate()
                case .inputTranslate:
                    self.showInputTranslationCard()
                case .translateAndReplace:
                    await self.triggerTranslateAndReplace()
                }
            }
        }
        AppSettings.shared.onHotKeysChanged = { [weak self] in
            GlobalHotKeyManager.shared.registerAll(bindings: AppSettings.shared.activeHotKeyBindings())
            self?.rebuildStatusMenu()
        }
        GlobalHotKeyManager.shared.registerAll(bindings: AppSettings.shared.activeHotKeyBindings())
    }

    // MARK: - Floating Selection Toolbar

    private func showSelectionToolbar(for capture: SelectionCapture) {
        hideToolbar()

        let view = SelectionToolbarView(
            selectedText: capture.text,
            sourceBundleID: capture.bundleID,
            sourceAppName: capture.appName,
            onTranslate: { [weak self] in
                self?.selectionMonitor.cancelPending()
                self?.hideToolbar()
                self?.showTranslationCard(
                    text: capture.text,
                    action: .translate,
                    anchor: capture.mouseLocation,
                    sourceApp: capture.sourceApp,
                    showSourceEditor: false,
                    isOCR: false
                )
            },
            onCopy: { [weak self] in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(capture.text, forType: .string)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    self?.hideToolbar()
                }
            },
            onQuickAction: { [weak self] action in
                self?.selectionMonitor.cancelPending()
                self?.hideToolbar()
                self?.showTranslationCard(
                    text: capture.text,
                    action: action,
                    anchor: capture.mouseLocation,
                    sourceApp: capture.sourceApp,
                    showSourceEditor: false,
                    isOCR: false
                )
            },
            onSpeak: {
                TTSService.shared.speak(capture.text)
            },
            onTranslateAndReplace: { [weak self] in
                self?.selectionMonitor.cancelPending()
                self?.hideToolbar()
                Task { @MainActor in
                    await self?.performDirectTranslateAndReplace(capture: capture)
                }
            },
            onPause30Min: { [weak self] in
                AppSettings.shared.pauseForMinutes(30)
                self?.rebuildStatusMenu()
                self?.hideToolbar()
            },
            onDisableThisSession: { [weak self] in
                AppSettings.shared.disableForThisSession()
                self?.rebuildStatusMenu()
                self?.hideToolbar()
            },
            onDisableInApp: { [weak self] in
                if let bundleID = capture.bundleID {
                    AppSettings.shared.disableApp(bundleID: bundleID)
                }
                self?.hideToolbar()
            },
            onOpenSettings: { [weak self] in
                self?.hideToolbar()
                self?.openSettingsWindow()
            }
        )

        let hosting = FirstMouseHostingView(rootView: view)
        let panel = FloatingPanel(
            contentRect: NSRect(origin: .zero, size: hosting.fittingSize),
            allowsKeyWindow: false
        )
        panel.contentView = hosting
        panel.positionNear(anchor: capture.mouseLocation, preferAbove: true, verticalOffset: 10)
        panel.orderFrontRegardless()
        self.toolbarPanel = panel
    }

    private func hideToolbar() {
        toolbarPanel?.orderOut(nil)
        toolbarPanel = nil
    }

    // MARK: - Single-Answer Translation Card

    private func showTranslationCard(
        text: String,
        action: QuickActionKind,
        anchor: NSPoint?,
        sourceApp: NSRunningApplication?,
        showSourceEditor: Bool,
        isOCR: Bool
    ) {
        selectionMonitor.cancelPending()
        hideToolbar()

        cardViewModel.startTranslation(
            text: text,
            action: action,
            sourceApp: sourceApp,
            showSourceEditor: showSourceEditor,
            isOCR: isOCR
        )

        let panel: FloatingPanel
        if let existing = cardPanel {
            panel = existing
        } else {
            let hosting = FirstMouseHostingView(rootView: TranslationCardView(viewModel: cardViewModel))
            if #available(macOS 13.0, *) {
                hosting.sizingOptions = [.intrinsicContentSize]
            }
            let size = hosting.fittingSize
            let created = FloatingPanel(
                contentRect: NSRect(origin: .zero, size: NSSize(width: max(size.width, 448), height: max(size.height, 220))),
                allowsKeyWindow: true
            )
            created.contentView = hosting
            self.cardPanel = created
            panel = created
        }

        panel.resizeToFitContent(animated: false)

        if let anchor {
            panel.positionNear(anchor: anchor, preferAbove: true, verticalOffset: 16)
        } else {
            panel.positionCenteredOnActiveScreen()
        }

        if showSourceEditor {
            NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    private func hideCard(force: Bool) {
        if !force && cardViewModel.isPinned { return }
        TTSService.shared.stop()
        cardPanel?.orderOut(nil)
    }

    // MARK: - Trigger Flows

    private func triggerSelectionTranslate() async {
        hideToolbar()
        let mouse = NSEvent.mouseLocation
        if let capture = await selectionMonitor.captureSelectedText(mouseLocation: mouse, allowClipboardFallback: true) {
            showTranslationCard(
                text: capture.text,
                action: .translate,
                anchor: mouse,
                sourceApp: capture.sourceApp,
                showSourceEditor: false,
                isOCR: false
            )
        } else {
            showInputTranslationCard()
        }
    }

    private func triggerScreenshotTranslate() async {
        hideToolbar()
        let previousApp = NSWorkspace.shared.frontmostApplication
        do {
            let recognized = try await ScreenshotOCRService.captureAndRecognize()
            showTranslationCard(
                text: recognized,
                action: .translate,
                anchor: NSEvent.mouseLocation,
                sourceApp: previousApp,
                showSourceEditor: true,
                isOCR: true
            )
        } catch OCRError.cancelled {
            return
        } catch {
            showTranslationCard(
                text: "",
                action: .translate,
                anchor: nil,
                sourceApp: previousApp,
                showSourceEditor: true,
                isOCR: true
            )
            cardViewModel.errorMessage = error.localizedDescription
        }
    }

    private func showInputTranslationCard() {
        showTranslationCard(
            text: "",
            action: .translate,
            anchor: nil,
            sourceApp: NSWorkspace.shared.frontmostApplication,
            showSourceEditor: true,
            isOCR: false
        )
    }

    private func triggerTranslateAndReplace() async {
        hideToolbar()
        guard let capture = await selectionMonitor.captureSelectedText(allowClipboardFallback: true) else { return }
        await performDirectTranslateAndReplace(capture: capture)
    }

    private func performDirectTranslateAndReplace(capture: SelectionCapture) async {
        let settings = AppSettings.shared
        let detected = Language.detect(from: capture.text)
        let target = Language.resolveTarget(
            for: detected,
            preferred: settings.preferredTargetLanguage,
            secondary: settings.secondaryTargetLanguage
        )
        do {
            let output = try await TranslationRouter.shared.translate(
                text: capture.text,
                source: .auto,
                target: target,
                settings: settings
            )
            _ = await TextInjectionService.replaceSelectedText(
                with: output.translatedText,
                targetApp: capture.sourceApp
            )
        } catch {
            showTranslationCard(
                text: capture.text,
                action: .translate,
                anchor: capture.mouseLocation,
                sourceApp: capture.sourceApp,
                showSourceEditor: false,
                isOCR: false
            )
            cardViewModel.errorMessage = error.localizedDescription
        }
    }

    // MARK: - Menu Actions

    @objc private func menuInputTranslate() { showInputTranslationCard() }
    @objc private func menuSelectionTranslate() { Task { @MainActor in await triggerSelectionTranslate() } }
    @objc private func menuScreenshotTranslate() { Task { @MainActor in await triggerScreenshotTranslate() } }

    @objc private func menuSelectRoutingMode(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let mode = RoutingMode(rawValue: raw) {
            AppSettings.shared.routingMode = mode
            rebuildStatusMenu()
        }
    }

    @objc private func menuToggleAutoToolbar() {
        AppSettings.shared.autoPopupToolbar.toggle()
        rebuildStatusMenu()
    }

    @objc private func menuPause30Min() {
        AppSettings.shared.pauseForMinutes(30)
        rebuildStatusMenu()
    }

    @objc private func menuDisableThisSession() {
        AppSettings.shared.disableForThisSession()
        rebuildStatusMenu()
    }

    @objc private func menuResumeAutoSelection() {
        AppSettings.shared.resumeAutoSelection()
        rebuildStatusMenu()
    }

    @objc private func menuToggleLaunchAtLogin() {
        AppSettings.shared.launchAtLogin.toggle()
        rebuildStatusMenu()
    }

    @objc func openSettingsWindow() {
        rebuildStatusMenu()
        if let existing = settingsWindow {
            NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
            existing.makeKeyAndOrderFront(nil)
            existing.orderFrontRegardless()
            return
        }

        let hosting = NSHostingView(rootView: SettingsView())
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 560),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "LiteTrans 轻译 · 设置"
        window.contentView = hosting
        window.center()
        window.isReleasedWhenClosed = false
        self.settingsWindow = window

        NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
