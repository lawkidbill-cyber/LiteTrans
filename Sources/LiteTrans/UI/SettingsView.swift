import Carbon.HIToolbox
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        TabView {
            GeneralSettingsTab(settings: settings)
                .tabItem {
                    Label("常规", systemImage: "gearshape")
                }

            ServicesSettingsTab(settings: settings)
                .tabItem {
                    Label("翻译服务", systemImage: "server.rack")
                }

            ShortcutsSettingsTab(settings: settings)
                .tabItem {
                    Label("快捷键", systemImage: "keyboard")
                }

            AboutSettingsTab()
                .tabItem {
                    Label("关于", systemImage: "info.circle")
                }
        }
        .frame(width: 720, height: 560)
    }
}

// MARK: - General Tab

private struct GeneralSettingsTab: View {
    @ObservedObject var settings: AppSettings
    @State private var accessibilityOK = PermissionsHelper.isAccessibilityGranted
    @State private var screenRecordingOK = PermissionsHelper.isScreenRecordingGranted
    private let permissionTimer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !accessibilityOK {
                    HStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 18))
                            .foregroundColor(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("开启「辅助功能」权限后，即可在所有应用中自动划词翻译")
                                .font(.system(size: 13, weight: .semibold))
                            Text("点击右侧按钮，在系统设置里打开 LiteTrans 开关即可生效（无需重启）。")
                                .font(.system(size: 11.5))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button("立即授权") {
                            PermissionsHelper.requestAccessibilityPrompt()
                            PermissionsHelper.openAccessibilitySettings()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.orange.opacity(0.12))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.orange.opacity(0.35), lineWidth: 1)
                    )
                }

                if let pauseSummary = settings.pauseStatusSummary {
                    HStack(spacing: 12) {
                        Image(systemName: "pause.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(.accentColor)
                        Text(pauseSummary)
                            .font(.system(size: 12.5, weight: .medium))
                        Spacer()
                        Button("立即恢复") {
                            settings.resumeAutoSelection()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.accentColor.opacity(0.1))
                    )
                }

                // Routing Mode
                GroupBox("单卡智能调度策略（永远只输出 1 个最佳译文）") {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("默认模式", selection: $settings.routingMode) {
                            ForEach(RoutingMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)

                        Text(settings.routingMode.subtitle)
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                    .padding(8)
                }

                // Language & Selection
                GroupBox("语言与划词行为") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("首选目标语言")
                            Spacer()
                            Picker("", selection: $settings.preferredTargetLanguage) {
                                ForEach(Language.targetCases) { lang in
                                    Text(lang.displayName).tag(lang)
                                }
                            }
                            .frame(width: 160)
                        }

                        HStack {
                            Text("互译备用语言（原文已是首选语言时自动切换）")
                            Spacer()
                            Picker("", selection: $settings.secondaryTargetLanguage) {
                                ForEach(Language.targetCases) { lang in
                                    Text(lang.displayName).tag(lang)
                                }
                            }
                            .frame(width: 160)
                        }

                        Divider()

                        Toggle("鼠标划词后自动弹出", isOn: $settings.autoPopupToolbar)
                        if settings.autoPopupToolbar {
                            HStack {
                                Text("划词后行为")
                                Spacer()
                                Picker("", selection: $settings.selectionBehavior) {
                                    ForEach(SelectionTriggerBehavior.allCases) { item in
                                        Text(item.title).tag(item)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 240)
                            }
                        }
                        Toggle("自动划词时允许剪贴板兜底（适配 Chrome / Electron / PDF）", isOn: $settings.useClipboardFallbackForSelection)
                        Toggle("优先使用在线自然朗读（有道 / Google TTS，失败自动切系统语音）", isOn: $settings.useOnlineTTS)
                        Toggle("开机自动静默启动", isOn: $settings.launchAtLogin)
                    }
                    .padding(8)
                }

                // Network & Proxy
                GroupBox("网络与代理（访问 Google / Gemini / DeepL 时可选）") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("代理地址")
                            TextField("例如 http://127.0.0.1:7890 或 socks5://127.0.0.1:7891（留空直连）", text: $settings.proxyURL)
                                .textFieldStyle(.roundedBorder)
                        }
                        HStack {
                            Text("单次请求超时：\(Int(settings.requestTimeoutSeconds)) 秒（超时自动切换下一服务）")
                            Spacer()
                            Slider(value: $settings.requestTimeoutSeconds, in: 3...20, step: 1)
                                .frame(width: 180)
                        }
                    }
                    .padding(8)
                }

                // Permissions
                GroupBox("系统权限检查") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Circle()
                                .fill(accessibilityOK ? Color.green : Color.orange)
                                .frame(width: 9, height: 9)
                            Text("辅助功能（用于划词、替换文本、插入文本）")
                            Spacer()
                            Text(accessibilityOK ? "已授权" : "未授权")
                                .foregroundColor(accessibilityOK ? .green : .orange)
                                .font(.system(size: 12, weight: .medium))
                            Button("前往设置") {
                                PermissionsHelper.openAccessibilitySettings()
                            }
                            .controlSize(.small)
                        }

                        HStack {
                            Circle()
                                .fill(screenRecordingOK ? Color.green : Color.orange)
                                .frame(width: 9, height: 9)
                            Text("屏幕录制（用于 ⌥S 截图 OCR 翻译）")
                            Spacer()
                            Text(screenRecordingOK ? "已授权" : "未授权")
                                .foregroundColor(screenRecordingOK ? .green : .orange)
                                .font(.system(size: 12, weight: .medium))
                            Button("前往设置") {
                                PermissionsHelper.openScreenRecordingSettings()
                            }
                            .controlSize(.small)
                        }

                        HStack {
                            Spacer()
                            Button("刷新权限状态") {
                                accessibilityOK = PermissionsHelper.isAccessibilityGranted
                                screenRecordingOK = PermissionsHelper.isScreenRecordingGranted
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(8)
                }

                // Disabled Apps
                if !settings.disabledBundleIDs.isEmpty {
                    GroupBox("已禁用自动划词的应用") {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(settings.disabledBundleIDs, id: \.self) { bundleID in
                                HStack {
                                    Text(bundleID)
                                        .font(.system(size: 12, design: .monospaced))
                                    Spacer()
                                    Button("恢复启用") {
                                        settings.enableApp(bundleID: bundleID)
                                    }
                                    .controlSize(.small)
                                }
                            }
                        }
                        .padding(8)
                    }
                }
            }
            .padding(18)
        }
        .onAppear {
            accessibilityOK = PermissionsHelper.isAccessibilityGranted
            screenRecordingOK = PermissionsHelper.isScreenRecordingGranted
        }
        .onReceive(permissionTimer) { _ in
            accessibilityOK = PermissionsHelper.isAccessibilityGranted
            screenRecordingOK = PermissionsHelper.isScreenRecordingGranted
        }
    }
}

// MARK: - Services Tab (Easydict-inspired rich service list + priority ordering)

private struct ServicesSettingsTab: View {
    @ObservedObject var settings: AppSettings
    @State private var selectedID: String?
    @State private var testStatus: String?
    @State private var isTesting = false

    private var selectedIndex: Int? {
        guard let selectedID else { return settings.services.isEmpty ? nil : 0 }
        return settings.services.firstIndex(where: { $0.id == selectedID })
    }

    var body: some View {
        HSplitView {
            // Left: Ordered Priority Service List
            VStack(alignment: .leading, spacing: 6) {
                Text("优先级队列（从上到下，失败自动兜底）")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.top, 10)

                List(selection: $selectedID) {
                    ForEach(Array(settings.services.enumerated()), id: \.element.id) { index, svc in
                        HStack(spacing: 8) {
                            Toggle("", isOn: Binding(
                                get: { settings.services[index].isEnabled },
                                set: { settings.services[index].isEnabled = $0 }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(svc.name)
                                    .font(.system(size: 12.5, weight: .medium))
                                Text(svc.kind.badgeHint)
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                            }

                            Spacer()

                            if svc.isEnabled && !svc.isReady {
                                Image(systemName: "key.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(.orange)
                                    .help("需要填写 API Key")
                            }
                        }
                        .padding(.vertical, 3)
                        .tag(svc.id)
                    }
                }
                .listStyle(.inset)

                // Reorder buttons
                HStack(spacing: 8) {
                    Button {
                        if let idx = selectedIndex, idx > 0 {
                            settings.moveService(fromIndex: idx, toIndex: idx - 1)
                        }
                    } label: {
                        Label("上移", systemImage: "arrow.up")
                    }
                    .controlSize(.small)
                    .disabled((selectedIndex ?? 0) <= 0)

                    Button {
                        if let idx = selectedIndex, idx < settings.services.count - 1 {
                            settings.moveService(fromIndex: idx, toIndex: idx + 1)
                        }
                    } label: {
                        Label("下移", systemImage: "arrow.down")
                    }
                    .controlSize(.small)
                    .disabled(selectedIndex == nil || selectedIndex! >= settings.services.count - 1)

                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
            .frame(minWidth: 265, maxWidth: 295)

            // Right: Selected Service Config Detail
            if let idx = selectedIndex {
                serviceDetailEditor(index: idx)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("在左侧选择一个翻译服务进行配置")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if selectedID == nil {
                selectedID = settings.services.first?.id
            }
        }
        .onChange(of: selectedID) { _ in
            testStatus = nil
        }
    }

    @ViewBuilder
    private func serviceDetailEditor(index: Int) -> some View {
        let svc = settings.services[index]
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(svc.name)
                            .font(.system(size: 16, weight: .semibold))
                        Text(svc.kind.badgeHint)
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Toggle("启用此服务", isOn: $settings.services[index].isEnabled)
                        .toggleStyle(.switch)
                }

                Text(svc.kind.apiKeyDocHint)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.primary.opacity(0.04))
                    )

                if svc.kind == .baidu {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("百度 APP ID")
                            .font(.system(size: 12, weight: .medium))
                        TextField("填入百度翻译开放平台 APP ID", text: $settings.services[index].secondaryKey)
                            .textFieldStyle(.roundedBorder)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text("百度密钥 (Secret Key)")
                            .font(.system(size: 12, weight: .medium))
                        SecureField("填入密钥", text: $settings.services[index].apiKey)
                            .textFieldStyle(.roundedBorder)
                    }
                } else if svc.kind.requiresAPIKey {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("API Key")
                                .font(.system(size: 12, weight: .medium))
                            Spacer()
                            Button("粘贴") {
                                if let pasted = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                                   !pasted.isEmpty {
                                    settings.services[index].apiKey = pasted
                                }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11))
                            .foregroundColor(.accentColor)

                            if !svc.apiKey.isEmpty {
                                Button("清空") {
                                    settings.services[index].apiKey = ""
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                            }
                        }
                        SecureField("填入你的 API Key（支持 ⌘V 粘贴，保存后仅掩码显示）", text: $settings.services[index].apiKey)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                if svc.kind.isAI || svc.kind == .googleFree || svc.kind == .deepL {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("接口地址 (Base URL，填域名即可自动补全 /v1/chat/completions)")
                            .font(.system(size: 12, weight: .medium))
                        TextField(svc.kind.defaultBaseURL, text: $settings.services[index].baseURL)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                if svc.kind.isAI {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("模型名称 (Model)")
                            .font(.system(size: 12, weight: .medium))
                        TextField(svc.kind.defaultModel, text: $settings.services[index].model)
                            .textFieldStyle(.roundedBorder)
                        if !svc.kind.recommendedModels.isEmpty {
                            HStack(spacing: 6) {
                                Text("推荐：")
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                                ForEach(svc.kind.recommendedModels, id: \.self) { preset in
                                    Button(preset) {
                                        settings.services[index].model = preset
                                    }
                                    .font(.system(size: 11))
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                            }
                        }
                    }
                }

                Divider()

                HStack(spacing: 12) {
                    Button {
                        runConnectivityTest(svc)
                    } label: {
                        HStack(spacing: 5) {
                            if isTesting {
                                ProgressView().scaleEffect(0.55).frame(width: 12, height: 12)
                            }
                            Text(isTesting ? "测试中..." : "测试连通性")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isTesting)

                    Button("恢复默认地址/模型") {
                        settings.services[index].baseURL = svc.kind.defaultBaseURL
                        settings.services[index].model = svc.kind.defaultModel
                    }
                    .controlSize(.regular)
                }

                if let testStatus {
                    Text(testStatus)
                        .font(.system(size: 12))
                        .foregroundColor(testStatus.hasPrefix("✅") ? .green : .red)
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color.primary.opacity(0.035))
                        )
                }

                Spacer()
            }
            .padding(18)
        }
    }

    private func runConnectivityTest(_ config: TranslationServiceConfig) {
        isTesting = true
        testStatus = nil
        Task {
            let result = await TranslationRouter.shared.testService(config, settings: settings)
            await MainActor.run {
                switch result {
                case .success(let output):
                    testStatus = "✅ 连接成功！测试译文（Hello world）：\(output)"
                case .failure(let error):
                    testStatus = "❌ 测试失败：\(error.localizedDescription)"
                }
                isTesting = false
            }
        }
    }
}

// MARK: - Shortcuts Tab (Interactive Custom Shortcut Recorder)

private struct ShortcutsSettingsTab: View {
    @ObservedObject var settings: AppSettings
    @State private var recordingAction: HotKeyAction?
    @State private var keyMonitor: Any?
    @State private var feedbackMessage: String?
    @State private var isWarning: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("自定义全局快捷键（任何应用中随时可用）")
                        .font(.system(size: 14, weight: .semibold))
                    Text("点击右侧快捷键框开始录入新组合键；按 Esc 取消，按 ⌫ 或点 × 可清除禁用。")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("恢复默认") {
                    stopRecording(reregister: false)
                    settings.resetHotKeysToDefault()
                    showFeedback("已恢复全部默认快捷键", warning: false)
                }
                .controlSize(.small)
            }

            VStack(spacing: 0) {
                ForEach(HotKeyAction.allCases) { action in
                    let binding = settings.binding(for: action)
                    let isRecording = recordingAction == action

                    HStack(spacing: 10) {
                        Text(action.title)
                            .font(.system(size: 13))

                        Spacer()

                        Button {
                            if isRecording {
                                stopRecording(reregister: true)
                            } else {
                                startRecording(for: action)
                            }
                        } label: {
                            HStack(spacing: 6) {
                                if isRecording {
                                    Circle()
                                        .fill(Color.white)
                                        .frame(width: 6, height: 6)
                                    Text("请按下快捷键...")
                                        .font(.system(size: 12, weight: .medium))
                                } else if let binding {
                                    Text(binding.displayString)
                                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                } else {
                                    Text("未设置（点击录入）")
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary)
                                }
                            }
                            .foregroundColor(isRecording ? .white : .primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .frame(minWidth: 112)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(isRecording ? Color.accentColor : Color.primary.opacity(0.08))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(isRecording ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)

                        Button {
                            if isRecording {
                                stopRecording(reregister: false)
                            }
                            settings.clearBinding(for: action)
                            showFeedback("已清除「\(action.title)」快捷键", warning: false)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary.opacity(binding == nil ? 0.25 : 0.75))
                        }
                        .buttonStyle(.plain)
                        .disabled(binding == nil)
                        .help("清除此快捷键")
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 12)

                    if action != HotKeyAction.allCases.last {
                        Divider()
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.primary.opacity(0.03))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )

            if let feedbackMessage {
                Text(feedbackMessage)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(isWarning ? .orange : .green)
            }

            Text("提示：自定义快捷键需包含至少一个修饰键（⌘ / ⌥ / ⌃），或直接使用功能键（F1–F12），以避免影响日常打字。修改后立即生效并同步至顶部菜单栏。")
                .font(.system(size: 11.5))
                .foregroundColor(.secondary)

            Spacer()
        }
        .padding(22)
        .onDisappear {
            if recordingAction != nil {
                stopRecording(reregister: true)
            }
        }
    }

    private func startRecording(for action: HotKeyAction) {
        stopRecording(reregister: false)
        recordingAction = action
        feedbackMessage = nil

        // Pause global hotkeys while capturing so pressing existing bindings won't fire them
        GlobalHotKeyManager.shared.unregisterAll()

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let keyCode = UInt32(event.keyCode)

            // Ignore bare modifier press
            if HotKeyBinding.isModifierOnlyKey(keyCode) {
                return nil
            }

            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])

            // Esc cancels recording
            if keyCode == UInt32(kVK_Escape) && flags.isEmpty {
                stopRecording(reregister: true)
                showFeedback("已取消录入", warning: false)
                return nil
            }

            // Bare Delete/Backspace clears the binding
            if (keyCode == UInt32(kVK_Delete) || keyCode == UInt32(kVK_ForwardDelete)) && flags.isEmpty {
                stopRecording(reregister: false)
                settings.clearBinding(for: action)
                showFeedback("已清除「\(action.title)」快捷键", warning: false)
                return nil
            }

            let carbonMods = HotKeyBinding.carbonModifiers(from: flags)
            let hasPrimaryModifier = flags.contains(.command) || flags.contains(.option) || flags.contains(.control)
            guard hasPrimaryModifier || HotKeyBinding.isFunctionKey(keyCode) else {
                showFeedback("请搭配至少一个修饰键（⌘ / ⌥ / ⌃）或使用 F1–F12", warning: true)
                return nil
            }

            let newBinding = HotKeyBinding(keyCode: keyCode, carbonModifiers: carbonMods)
            stopRecording(reregister: false)
            let displaced = settings.setBinding(newBinding, for: action)
            let failed = GlobalHotKeyManager.shared.registerAll(bindings: settings.activeHotKeyBindings())

            if failed.contains(action) {
                showFeedback("⚠️ \(newBinding.displayString) 可能已被系统或其他软件占用，请换一个组合键", warning: true)
            } else if let displaced {
                showFeedback("已设为 \(newBinding.displayString)（原「\(displaced.title)」冲突已自动清空）", warning: false)
            } else {
                showFeedback("已将「\(action.title)」更新为 \(newBinding.displayString)", warning: false)
            }
            return nil
        }
    }

    private func stopRecording(reregister: Bool) {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        recordingAction = nil
        if reregister {
            GlobalHotKeyManager.shared.registerAll(bindings: settings.activeHotKeyBindings())
        }
    }

    private func showFeedback(_ message: String, warning: Bool) {
        feedbackMessage = message
        isWarning = warning
    }
}

// MARK: - About Tab

private struct AboutSettingsTab: View {
    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 76, height: 76)

            Text("LiteTrans 轻译")
                .font(.system(size: 20, weight: .bold))

            Text("v1.0.0 · 纯原生 macOS 轻量划词与截图翻译工具")
                .font(.system(size: 12.5))
                .foregroundColor(.secondary)

            Text("支持 Intel & Apple Silicon 通用架构 · 离线 Apple Vision OCR · 单卡智能路由与多源自动兜底")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
