import SwiftUI

struct TranslationCardView: View {
    @ObservedObject var viewModel: TranslationCardViewModel
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var tts = TTSService.shared

    @State private var hoveredTooltip: String?
    @FocusState private var isFollowUpFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            headerBar

            if viewModel.showSourceEditor {
                sourceEditorBox
            }

            if viewModel.actionKind == .translate {
                languageBar
            }

            resultArea

            actionToolbar

            if !viewModel.chatTurns.isEmpty {
                followUpHistoryView
            }

            followUpInputBar
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .frame(width: 420)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadow(color: Color.black.opacity(0.16), radius: 18, x: 0, y: 6)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .padding(14)
    }

    // MARK: - Top Header (clean & balanced like Doubao)

    private var headerBar: some View {
        ZStack {
            // Subtle center drag handle "="
            VStack(spacing: 2) {
                Capsule().fill(Color.secondary.opacity(0.35)).frame(width: 14, height: 1.5)
                Capsule().fill(Color.secondary.opacity(0.35)).frame(width: 14, height: 1.5)
            }
            .offset(y: -4)

            HStack(spacing: 7) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 20, height: 20)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

                Text(viewModel.actionKind.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)

                Spacer()

                HeaderIconButton(
                    icon: viewModel.showSourceEditor ? "text.bubble.fill" : "text.bubble",
                    isActive: viewModel.showSourceEditor,
                    tooltip: "原文",
                    onHoverText: { hoveredTooltip = $0 }
                ) {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        viewModel.showSourceEditor.toggle()
                        viewModel.notifyLayoutChange()
                    }
                }

                HeaderIconButton(
                    icon: viewModel.isPinned ? "pin.fill" : "pin",
                    isActive: viewModel.isPinned,
                    tooltip: viewModel.isPinned ? "取消置顶" : "置顶卡片",
                    onHoverText: { hoveredTooltip = $0 }
                ) {
                    viewModel.isPinned.toggle()
                }

                HeaderIconButton(
                    icon: "xmark",
                    isActive: false,
                    tooltip: "关闭",
                    onHoverText: { hoveredTooltip = $0 }
                ) {
                    viewModel.onRequestDismiss?()
                }
            }
        }
    }

    // MARK: - Optional Editable Source Box (for OCR / Input mode)

    private var sourceEditorBox: some View {
        VStack(alignment: .trailing, spacing: 6) {
            TextEditor(text: $viewModel.sourceText)
                .font(.system(size: 12.5))
                .frame(minHeight: 48, maxHeight: 88)
                .padding(6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )
                .simultaneousGesture(TapGesture().onEnded {
                    viewModel.onRequestTextFocus?()
                })

            HStack {
                if viewModel.isOCRSource {
                    Label("Apple Vision 本地识别", systemImage: "viewfinder")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("翻译") {
                    viewModel.actionKind = .translate
                    viewModel.executeCurrentAction(preferredServiceId: nil)
                }
                .font(.system(size: 11.5, weight: .medium))
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
    }

    // MARK: - Language Bar (symmetrical rounded pills)

    private var languageBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                Text(viewModel.detectedSource == .auto ? "自动检测" : "自动检测 · \(viewModel.detectedSource.shortName)")
                    .font(.system(size: 12.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )

            Image(systemName: "arrow.right")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)

            Menu {
                ForEach(Language.targetCases) { lang in
                    Button {
                        viewModel.changeTargetLanguage(lang)
                    } label: {
                        HStack {
                            Text(lang.displayName)
                            if lang == viewModel.targetLanguage {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack {
                    Text(viewModel.targetLanguage.displayName)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )
        }
    }

    // MARK: - Single Clean Result Area

    private var resultArea: some View {
        Group {
            if let err = viewModel.errorMessage {
                VStack(alignment: .leading, spacing: 6) {
                    Text(err)
                        .font(.system(size: 12.5))
                        .foregroundColor(.red)
                    HStack(spacing: 8) {
                        Button("重试") {
                            viewModel.executeCurrentAction(preferredServiceId: nil)
                        }
                        .controlSize(.small)
                        Button("打开设置") {
                            viewModel.onOpenSettings?()
                        }
                        .controlSize(.small)
                    }
                }
                .padding(.vertical, 4)
            } else if viewModel.isLoading && viewModel.translatedText.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                        .scaleEffect(0.65)
                        .frame(width: 14, height: 14)
                    Text(viewModel.activeServiceName.isEmpty ? "正在翻译..." : "正在通过 \(viewModel.activeServiceName) 翻译...")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 10)
            } else if viewModel.translatedText.isEmpty {
                Text("输入或划选文本后即可翻译")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .padding(.vertical, 8)
            } else {
                let measured = measureTextHeight(viewModel.translatedText, width: 386, fontSize: 14, lineSpacing: 4.5)
                let maxUnscrolledHeight: CGFloat = 320
                if measured <= maxUnscrolledHeight {
                    Text(viewModel.translatedText)
                        .font(.system(size: 14, weight: .regular))
                        .lineSpacing(4.5)
                        .foregroundColor(.primary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ScrollView {
                        Text(viewModel.translatedText)
                            .font(.system(size: 14, weight: .regular))
                            .lineSpacing(4.5)
                            .foregroundColor(.primary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.trailing, 4)
                    }
                    .frame(height: maxUnscrolledHeight)
                }
            }
        }
    }

    private func measureTextHeight(_ text: String, width: CGFloat, fontSize: CGFloat, lineSpacing: CGFloat) -> CGFloat {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .regular),
            .paragraphStyle: paragraph
        ]
        let rect = (text as NSString).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attrs
        )
        return ceil(rect.height) + 8
    }

    // MARK: - Action Icon Bar + Hover Tip + Bottom-Right Translation Source Badge

    private var actionToolbar: some View {
        HStack(spacing: 5) {
            CardActionIconButton(
                icon: "arrow.up.arrow.down",
                tooltip: "替换选中原文",
                disabled: viewModel.translatedText.isEmpty,
                onHoverText: { hoveredTooltip = $0 }
            ) {
                viewModel.replaceOriginalText()
            }

            CardActionIconButton(
                icon: "text.insert",
                tooltip: "原文后插入译文",
                disabled: viewModel.translatedText.isEmpty,
                onHoverText: { hoveredTooltip = $0 }
            ) {
                viewModel.insertAfterOriginalText()
            }

            Divider()
                .frame(height: 14)
                .padding(.horizontal, 2)

            CardActionIconButton(
                icon: tts.isSpeaking ? "stop.circle.fill" : "speaker.wave.2",
                tooltip: tts.isSpeaking ? "停止朗读" : "朗读译文",
                isActive: tts.isSpeaking,
                disabled: viewModel.translatedText.isEmpty,
                onHoverText: { hoveredTooltip = $0 }
            ) {
                viewModel.toggleSpeakTranslation()
            }

            CardActionIconButton(
                icon: "doc.on.doc",
                tooltip: "复制译文",
                disabled: viewModel.translatedText.isEmpty,
                onHoverText: { hoveredTooltip = $0 }
            ) {
                viewModel.copyTranslation()
            }

            CardActionIconButton(
                icon: "arrow.triangle.2.circlepath",
                tooltip: "换源重译",
                disabled: viewModel.sourceText.isEmpty,
                onHoverText: { hoveredTooltip = $0 }
            ) {
                viewModel.retranslateWithNextService()
            }

            Spacer(minLength: 4)

            // Right slot: shows instant hover label / toast feedback, otherwise clean clickable translation source pill
            if let toast = viewModel.toastMessage {
                Text(toast)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.accentColor)
                    .lineLimit(1)
            } else if let tip = hoveredTooltip {
                Text(tip)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            } else if !viewModel.activeServiceName.isEmpty {
                sourcePillMenu
            }
        }
        .frame(height: 26)
    }

    private var sourcePillMenu: some View {
        Menu {
            let ready = TranslationRouter.shared.readyServices(settings: settings)
            ForEach(ready) { svc in
                Button {
                    viewModel.retranslateWithService(svc)
                } label: {
                    HStack {
                        Text(svc.name)
                        if svc.id == viewModel.activeServiceId {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
            Divider()
            ForEach(RoutingMode.allCases) { mode in
                Button {
                    settings.routingMode = mode
                    viewModel.executeCurrentAction(preferredServiceId: nil)
                } label: {
                    Text("模式：\(mode.title)\(settings.routingMode == mode ? " ✓" : "")")
                }
            }
            Divider()
            Button("管理翻译源...") {
                viewModel.onOpenSettings?()
            }
        } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(Color.accentColor.opacity(0.75))
                    .frame(width: 5, height: 5)
                Text(viewModel.activeServiceName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(Color.primary.opacity(0.055))
            )
            .contentShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    // MARK: - Follow-up Conversation History

    private var followUpHistoryView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(viewModel.chatTurns) { turn in
                        if turn.role == "user" {
                            HStack {
                                Spacer(minLength: 40)
                                Text(turn.content)
                                    .font(.system(size: 12.5))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(Color.accentColor.opacity(0.14))
                                    )
                                    .textSelection(.enabled)
                            }
                            .id(turn.id)
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(turn.content.isEmpty ? "思考中..." : turn.content)
                                    .font(.system(size: 12.5))
                                    .lineSpacing(3.5)
                                    .foregroundColor(.primary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                if viewModel.needsAIConfigHint && turn.id == viewModel.chatTurns.last?.id {
                                    Button("去配置免费 AI 模型 →") {
                                        viewModel.onOpenSettings?()
                                    }
                                    .font(.system(size: 11.5, weight: .medium))
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.primary.opacity(0.04))
                            )
                            .id(turn.id)
                        }
                    }
                }
            }
            .frame(height: min(max(estimatedChatHeight, 72), 200))
            .onChange(of: viewModel.chatTurns.count) { _ in
                if let lastID = viewModel.chatTurns.last?.id {
                    withAnimation { proxy.scrollTo(lastID, anchor: .bottom) }
                }
            }
        }
    }

    private var estimatedChatHeight: CGFloat {
        viewModel.chatTurns.reduce(CGFloat(12)) { total, turn in
            total + measureTextHeight(turn.content.isEmpty ? "思考中..." : turn.content, width: 320, fontSize: 12.5, lineSpacing: 3.5) + 22
        }
    }

    // MARK: - Bottom "继续提问" Input Bar (click activates key focus reliably)

    private var followUpInputBar: some View {
        HStack(spacing: 8) {
            TextField("继续提问（按回车发送）", text: $viewModel.followUpInput)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isFollowUpFocused)
                .onSubmit {
                    viewModel.submitFollowUp()
                }

            Button {
                viewModel.submitFollowUp()
            } label: {
                let canSend = !viewModel.followUpInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !viewModel.isAskingFollowUp
                ZStack {
                    Circle()
                        .fill(canSend ? Color.accentColor : Color.primary.opacity(0.14))
                        .frame(width: 24, height: 24)
                    if viewModel.isAskingFollowUp {
                        ProgressView()
                            .scaleEffect(0.45)
                    } else {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(viewModel.followUpInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.isAskingFollowUp)
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(isFollowUpFocused ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.08), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded {
            viewModel.onRequestTextFocus?()
            isFollowUpFocused = true
        })
    }
}

private struct HeaderIconButton: View {
    let icon: String
    let isActive: Bool
    let tooltip: String
    let onHoverText: (String?) -> Void
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(isActive ? .accentColor : .secondary)
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovering ? Color.primary.opacity(0.07) : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .alwaysActiveHover { hovering in
            isHovering = hovering
            onHoverText(hovering ? tooltip : nil)
        }
    }
}

private struct CardActionIconButton: View {
    let icon: String
    let tooltip: String
    var isActive: Bool = false
    var disabled: Bool = false
    let onHoverText: (String?) -> Void
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundColor(isActive ? .accentColor : (disabled ? .secondary.opacity(0.35) : .primary.opacity(0.82)))
                .frame(width: 28, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovering && !disabled ? Color.primary.opacity(0.08) : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .alwaysActiveHover { hovering in
            isHovering = hovering
            onHoverText(hovering ? tooltip : nil)
        }
    }
}
