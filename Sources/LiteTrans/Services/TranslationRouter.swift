import Foundation

@MainActor
final class TranslationRouter {
    static let shared = TranslationRouter()

    private init() {}

    /// Heuristic: determine whether text is a short word/phrase (speed-priority in Smart mode)
    /// or a full sentence/paragraph (accuracy-priority AI in Smart mode).
    nonisolated static func isShortQuery(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("\n") { return false }

        let sentencePunctuation = CharacterSet(charactersIn: ".?!。？！;；:：")
        if trimmed.rangeOfCharacter(from: sentencePunctuation) != nil && trimmed.count > 18 {
            return false
        }

        let words = trimmed.split(whereSeparator: { $0.isWhitespace })
        if words.count <= 3 && trimmed.count <= 28 {
            return true
        }
        return false
    }

    /// Computes ordered candidate queue based on routing mode, query length, and user's enabled service priority.
    func orderedCandidates(for text: String, settings: AppSettings) -> [TranslationServiceConfig] {
        let ready = settings.services.filter { $0.isReady }
        guard !ready.isEmpty else { return [] }

        let aiServices = ready.filter { $0.kind.isAI }
        let fastServices = ready.filter { !$0.kind.isAI }

        switch settings.routingMode {
        case .fast:
            return fastServices + aiServices
        case .accurate:
            return aiServices + fastServices
        case .smart:
            if Self.isShortQuery(text) {
                return fastServices + aiServices
            } else {
                return aiServices + fastServices
            }
        }
    }

    /// Returns all ready services in user priority order (used for cycling with `↻` or picker).
    func readyServices(settings: AppSettings) -> [TranslationServiceConfig] {
        settings.services.filter { $0.isReady }
    }

    /// Returns the highest-priority enabled AI service for follow-up Q&A and quick actions.
    func primaryAIService(settings: AppSettings) -> TranslationServiceConfig? {
        settings.services.first { $0.isReady && $0.kind.isAI }
    }

    /// Translates text with automatic fallback across the routed priority queue.
    func translate(
        text: String,
        source: Language,
        target: Language,
        preferredServiceId: String? = nil,
        settings: AppSettings,
        onStartService: (@MainActor @Sendable (TranslationServiceConfig) -> Void)? = nil,
        onPartial: (@MainActor @Sendable (String) -> Void)? = nil
    ) async throws -> TranslationOutput {
        let detected = source == .auto ? Language.detect(from: text) : source
        let candidates: [TranslationServiceConfig]
        if let preferredServiceId,
           let specific = settings.services.first(where: { $0.id == preferredServiceId && $0.isReady }) {
            let others = orderedCandidates(for: text, settings: settings).filter { $0.id != specific.id }
            candidates = [specific] + others
        } else {
            candidates = orderedCandidates(for: text, settings: settings)
        }

        guard !candidates.isEmpty else {
            throw TranslationError.noAvailableService
        }

        let session = settings.makeURLSession()
        var lastError: Error = TranslationError.noAvailableService

        for candidate in candidates {
            try Task.checkCancellation()
            onStartService?(candidate)
            do {
                let result = try await TranslationProviders.translate(
                    text: text,
                    from: source,
                    to: target,
                    config: candidate,
                    session: session,
                    onPartial: candidate.kind.isAI ? onPartial : nil
                )
                return TranslationOutput(
                    translatedText: result,
                    detectedSource: detected,
                    serviceName: candidate.name,
                    serviceId: candidate.id
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                continue
            }
        }

        throw lastError
    }

    /// Runs an AI quick action (Optimize Prompt / Explain / Summarize) with fallback across AI services.
    func runQuickAction(
        action: QuickActionKind,
        text: String,
        settings: AppSettings,
        onStartService: (@MainActor @Sendable (TranslationServiceConfig) -> Void)? = nil,
        onPartial: (@MainActor @Sendable (String) -> Void)? = nil
    ) async throws -> TranslationOutput {
        let aiCandidates = settings.services.filter { $0.isReady && $0.kind.isAI }
        guard !aiCandidates.isEmpty else {
            throw TranslationError.noAIServiceConfigured
        }

        let session = settings.makeURLSession(timeout: max(settings.requestTimeoutSeconds, 15))
        let messages: [[String: String]] = [
            ["role": "system", "content": action.systemPrompt],
            ["role": "user", "content": text]
        ]

        var lastError: Error = TranslationError.noAIServiceConfigured
        for candidate in aiCandidates {
            try Task.checkCancellation()
            onStartService?(candidate)
            do {
                let answer = try await TranslationProviders.streamOpenAICompatible(
                    messages: messages,
                    config: candidate,
                    session: session,
                    onPartial: onPartial
                )
                return TranslationOutput(
                    translatedText: answer,
                    detectedSource: Language.detect(from: text),
                    serviceName: candidate.name,
                    serviceId: candidate.id
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                continue
            }
        }
        throw lastError
    }

    /// Sends a follow-up question anchored to the original text and translation.
    func askFollowUp(
        originalText: String,
        translatedText: String,
        history: [ChatTurn],
        question: String,
        settings: AppSettings,
        onPartial: (@MainActor @Sendable (String) -> Void)? = nil
    ) async throws -> String {
        let aiCandidates = settings.services.filter { $0.isReady && $0.kind.isAI }
        guard !aiCandidates.isEmpty else {
            throw TranslationError.noAIServiceConfigured
        }

        var messages: [[String: String]] = [
            [
                "role": "system",
                "content": """
                你是一个嵌入在轻量翻译卡片里的 AI 助手。请基于以下原文和译文，用简洁清晰的方式回答用户的追问。
                【原文】
                \(originalText)
                【当前译文】
                \(translatedText)
                """
            ]
        ]
        for turn in history {
            messages.append(["role": turn.role, "content": turn.content])
        }
        messages.append(["role": "user", "content": question])

        let session = settings.makeURLSession(timeout: max(settings.requestTimeoutSeconds, 15))
        var lastError: Error = TranslationError.noAIServiceConfigured

        for candidate in aiCandidates {
            try Task.checkCancellation()
            do {
                return try await TranslationProviders.streamOpenAICompatible(
                    messages: messages,
                    config: candidate,
                    session: session,
                    onPartial: onPartial
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
                continue
            }
        }
        throw lastError
    }

    /// Connectivity test for a single service in Settings.
    func testService(_ config: TranslationServiceConfig, settings: AppSettings) async -> Result<String, Error> {
        let session = settings.makeURLSession(timeout: 10)
        do {
            let output = try await TranslationProviders.translate(
                text: "Hello world",
                from: .en,
                to: .zhHans,
                config: config,
                session: session,
                onPartial: nil
            )
            return .success(output)
        } catch {
            return .failure(error)
        }
    }
}
