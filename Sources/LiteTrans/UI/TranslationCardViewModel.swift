import AppKit
import SwiftUI

@MainActor
final class TranslationCardViewModel: ObservableObject {
    @Published var actionKind: QuickActionKind = .translate
    @Published var sourceText: String = ""
    @Published var translatedText: String = ""
    @Published var detectedSource: Language = .auto
    @Published var targetLanguage: Language = .zhHans
    @Published var isPinned: Bool = false
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var activeServiceName: String = ""
    @Published var activeServiceId: String?
    @Published var showSourceEditor: Bool = false
    @Published var isOCRSource: Bool = false

    // Follow-up chat ("继续提问")
    @Published var followUpInput: String = ""
    @Published var chatTurns: [ChatTurn] = []
    @Published var isAskingFollowUp: Bool = false
    @Published var needsAIConfigHint: Bool = false

    // Subtle toast message (e.g. "已复制", "已替换")
    @Published var toastMessage: String?

    // Strong reference so the target NSRunningApplication is never released before Replace/Insert runs
    var sourceApp: NSRunningApplication?
    var onRequestDismiss: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onContentHeightChanged: (() -> Void)?
    var onRequestTextFocus: (() -> Void)?

    private var currentTask: Task<Void, Never>?
    private var followUpTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    func startTranslation(
        text: String,
        action: QuickActionKind = .translate,
        sourceApp: NSRunningApplication?,
        showSourceEditor: Bool = false,
        isOCR: Bool = false
    ) {
        currentTask?.cancel()
        followUpTask?.cancel()
        TTSService.shared.stop()

        self.actionKind = action
        self.sourceText = text
        self.sourceApp = sourceApp
        self.showSourceEditor = showSourceEditor
        self.isOCRSource = isOCR
        self.translatedText = ""
        self.errorMessage = nil
        self.chatTurns = []
        self.followUpInput = ""
        self.needsAIConfigHint = false
        self.activeServiceId = nil
        self.activeServiceName = ""

        let settings = AppSettings.shared
        let detected = Language.detect(from: text)
        self.detectedSource = detected
        self.targetLanguage = Language.resolveTarget(
            for: detected,
            preferred: settings.preferredTargetLanguage,
            secondary: settings.secondaryTargetLanguage
        )

        notifyLayoutChange()

        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            self.isLoading = false
            return
        }

        executeCurrentAction(preferredServiceId: nil)
    }

    func executeCurrentAction(preferredServiceId: String?) {
        currentTask?.cancel()
        let text = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        let settings = AppSettings.shared
        self.isLoading = true
        self.errorMessage = nil
        self.translatedText = ""

        let target = self.targetLanguage
        let action = self.actionKind

        currentTask = Task { [weak self] in
            guard let self else { return }
            do {
                let output: TranslationOutput
                if action == .translate {
                    output = try await TranslationRouter.shared.translate(
                        text: text,
                        source: .auto,
                        target: target,
                        preferredServiceId: preferredServiceId,
                        settings: settings,
                        onStartService: { [weak self] svc in
                            self?.activeServiceName = svc.name
                            self?.activeServiceId = svc.id
                        },
                        onPartial: { [weak self] partial in
                            self?.translatedText = partial
                            self?.notifyLayoutChange()
                        }
                    )
                } else {
                    output = try await TranslationRouter.shared.runQuickAction(
                        action: action,
                        text: text,
                        settings: settings,
                        onStartService: { [weak self] svc in
                            self?.activeServiceName = svc.name
                            self?.activeServiceId = svc.id
                        },
                        onPartial: { [weak self] partial in
                            self?.translatedText = partial
                            self?.notifyLayoutChange()
                        }
                    )
                }

                if Task.isCancelled { return }
                self.translatedText = output.translatedText
                self.detectedSource = output.detectedSource
                self.activeServiceName = output.serviceName
                self.activeServiceId = output.serviceId
                self.isLoading = false
                self.notifyLayoutChange()
            } catch is CancellationError {
                return
            } catch {
                self.errorMessage = error.localizedDescription
                self.isLoading = false
                self.notifyLayoutChange()
            }
        }
    }

    func retranslateWithNextService() {
        let ready = TranslationRouter.shared.readyServices(settings: AppSettings.shared)
        guard !ready.isEmpty else {
            executeCurrentAction(preferredServiceId: nil)
            return
        }
        if let currentId = activeServiceId,
           let idx = ready.firstIndex(where: { $0.id == currentId }),
           ready.count > 1 {
            let next = ready[(idx + 1) % ready.count]
            showToast("切换至 \(next.name)")
            executeCurrentAction(preferredServiceId: next.id)
        } else {
            executeCurrentAction(preferredServiceId: ready.first?.id)
        }
    }

    func retranslateWithService(_ service: TranslationServiceConfig) {
        showToast("使用 \(service.name)")
        executeCurrentAction(preferredServiceId: service.id)
    }

    func changeTargetLanguage(_ newLanguage: Language) {
        targetLanguage = newLanguage
        actionKind = .translate
        executeCurrentAction(preferredServiceId: activeServiceId)
    }

    func copyTranslation() {
        let content = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(content, forType: .string)
        showToast("已复制")
    }

    func toggleSpeakTranslation() {
        let content = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        TTSService.shared.toggleSpeak(content, language: actionKind == .translate ? targetLanguage : .auto)
    }

    func replaceOriginalText() {
        let content = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        let app = sourceApp
        if !isPinned {
            onRequestDismiss?()
        }
        Task {
            let ok = await TextInjectionService.replaceSelectedText(with: content, targetApp: app)
            showToast(ok ? "已替换原文" : "需要辅助功能权限")
        }
    }

    func insertAfterOriginalText() {
        let content = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        let app = sourceApp
        if !isPinned {
            onRequestDismiss?()
        }
        Task {
            let ok = await TextInjectionService.insertAfterSelectedText(content, targetApp: app)
            showToast(ok ? "已插入译文" : "需要辅助功能权限")
        }
    }

    func submitFollowUp() {
        let question = followUpInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isAskingFollowUp else { return }

        followUpInput = ""
        needsAIConfigHint = false
        let historySnapshot = chatTurns
        chatTurns.append(ChatTurn(role: "user", content: question))
        chatTurns.append(ChatTurn(role: "assistant", content: ""))
        let assistantIndex = chatTurns.count - 1
        isAskingFollowUp = true
        notifyLayoutChange()

        // If user hasn't configured an AI service yet, give clear actionable guidance immediately
        if TranslationRouter.shared.primaryAIService(settings: AppSettings.shared) == nil {
            chatTurns[assistantIndex].content = "「继续提问」需要开启一个 AI 模型（如免费的 Gemini、硅基流动、智谱 GLM 或本地 Ollama）。"
            needsAIConfigHint = true
            isAskingFollowUp = false
            notifyLayoutChange()
            return
        }

        followUpTask?.cancel()
        followUpTask = Task { [weak self] in
            guard let self else { return }
            do {
                let answer = try await TranslationRouter.shared.askFollowUp(
                    originalText: self.sourceText,
                    translatedText: self.translatedText,
                    history: historySnapshot,
                    question: question,
                    settings: AppSettings.shared,
                    onPartial: { [weak self] partial in
                        guard let self, self.chatTurns.indices.contains(assistantIndex) else { return }
                        self.chatTurns[assistantIndex].content = partial
                        self.notifyLayoutChange()
                    }
                )
                if Task.isCancelled { return }
                if self.chatTurns.indices.contains(assistantIndex) {
                    self.chatTurns[assistantIndex].content = answer
                }
                self.isAskingFollowUp = false
                self.notifyLayoutChange()
            } catch is CancellationError {
                return
            } catch {
                if self.chatTurns.indices.contains(assistantIndex) {
                    self.chatTurns[assistantIndex].content = "⚠️ \(error.localizedDescription)"
                }
                self.isAskingFollowUp = false
                self.notifyLayoutChange()
            }
        }
    }

    func notifyLayoutChange() {
        DispatchQueue.main.async { [weak self] in
            self?.onContentHeightChanged?()
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if !Task.isCancelled {
                self?.toastMessage = nil
            }
        }
    }
}
