import Foundation
import CryptoKit

enum TranslationError: LocalizedError {
    case invalidURL
    case missingAPIKey(String)
    case httpError(Int, String)
    case emptyResponse
    case noAvailableService
    case noAIServiceConfigured
    case parseError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "接口地址格式无效"
        case .missingAPIKey(let name):
            return "\(name) 未配置 API Key"
        case .httpError(let code, let detail):
            let clipped = detail.prefix(120)
            return "请求失败 (HTTP \(code)): \(clipped)"
        case .emptyResponse:
            return "服务返回为空"
        case .noAvailableService:
            return "没有可用的翻译服务，请在「设置 → 翻译服务」中启用至少一个服务"
        case .noAIServiceConfigured:
            return "该功能需要 AI 模型，请在「设置 → 翻译服务」中开启一个免费/自定义 AI 接口（如 Gemini、硅基流动、智谱 GLM 或 Ollama）"
        case .parseError(let detail):
            return "解析响应失败：\(detail)"
        }
    }
}

/// Caches short-lived Microsoft Edge Translate JWT token.
actor BingTokenCache {
    static let shared = BingTokenCache()
    private var token: String?
    private var fetchedAt: Date?

    func getToken(session: URLSession) async throws -> String {
        if let token, let fetchedAt, Date().timeIntervalSince(fetchedAt) < 480 {
            return token
        }
        guard let url = URL(string: "https://edge.microsoft.com/translate/auth") else {
            throw TranslationError.invalidURL
        }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw TranslationError.httpError(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        guard let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            throw TranslationError.emptyResponse
        }
        self.token = raw
        self.fetchedAt = Date()
        return raw
    }

    func invalidate() {
        self.token = nil
        self.fetchedAt = nil
    }
}

struct TranslationProviders {

    // MARK: - Unified Dispatch

    static func translate(
        text: String,
        from source: Language,
        to target: Language,
        config: TranslationServiceConfig,
        session: URLSession,
        onPartial: (@MainActor @Sendable (String) -> Void)? = nil
    ) async throws -> String {
        switch config.kind {
        case .googleFree:
            return try await translateGoogleFree(text: text, from: source, to: target, baseURL: config.baseURL, session: session)
        case .bingFree:
            return try await translateBingFree(text: text, from: source, to: target, session: session)
        case .myMemoryFree:
            return try await translateMyMemory(text: text, from: source, to: target, session: session)
        case .deepL:
            return try await translateDeepL(text: text, from: source, to: target, config: config, session: session)
        case .baidu:
            return try await translateBaidu(text: text, from: source, to: target, config: config, session: session)
        case .gemini, .deepSeek, .siliconFlow, .zhipu, .doubaoArk, .groq, .openAI, .ollama, .customOpenAI:
            let messages: [[String: String]] = [
                [
                    "role": "system",
                    "content": "You are a concise, accurate translator. Translate the user's text into \(target.promptName). Preserve formatting and line breaks. Output ONLY the translated text with no explanations, quotes, or prefixes."
                ],
                [
                    "role": "user",
                    "content": text
                ]
            ]
            return try await streamOpenAICompatible(messages: messages, config: config, session: session, onPartial: onPartial)
        }
    }

    // MARK: - 1. Google Translate (Free)

    static func translateGoogleFree(
        text: String,
        from source: Language,
        to target: Language,
        baseURL: String,
        session: URLSession
    ) async throws -> String {
        let host = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? ServiceKind.googleFree.defaultBaseURL
            : baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))

        var components = URLComponents(string: "\(host)/translate_a/single")
        components?.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: source.googleCode),
            URLQueryItem(name: "tl", value: target.googleCode),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text)
        ]
        guard let url = components?.url else { throw TranslationError.invalidURL }

        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw TranslationError.httpError(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [Any],
              let sentences = json.first as? [Any] else {
            throw TranslationError.parseError("Google 响应结构异常")
        }

        let translated = sentences.compactMap { item -> String? in
            guard let pair = item as? [Any], let segment = pair.first as? String else { return nil }
            return segment
        }.joined()

        guard !translated.isEmpty else { throw TranslationError.emptyResponse }
        return translated
    }

    // MARK: - 2. Bing / Microsoft Edge Translate (Free)

    static func translateBingFree(
        text: String,
        from source: Language,
        to target: Language,
        session: URLSession
    ) async throws -> String {
        let token = try await BingTokenCache.shared.getToken(session: session)
        var components = URLComponents(string: "https://api-edge.cognitive.microsofttranslator.com/translate")
        var items = [
            URLQueryItem(name: "api-version", value: "3.0"),
            URLQueryItem(name: "to", value: target.bingCode)
        ]
        if source != .auto {
            items.append(URLQueryItem(name: "from", value: source.bingCode))
        }
        components?.queryItems = items
        guard let url = components?.url else { throw TranslationError.invalidURL }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [["Text": text]])

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 401 {
                await BingTokenCache.shared.invalidate()
            }
            if !(200...299).contains(http.statusCode) {
                throw TranslationError.httpError(http.statusCode, String(data: data, encoding: .utf8) ?? "")
            }
        }

        guard let root = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let first = root.first,
              let translations = first["translations"] as? [[String: Any]],
              let result = translations.first?["text"] as? String,
              !result.isEmpty else {
            throw TranslationError.parseError("Bing 响应解析失败")
        }
        return result
    }

    // MARK: - 3. MyMemory (Free Fallback)

    static func translateMyMemory(
        text: String,
        from source: Language,
        to target: Language,
        session: URLSession
    ) async throws -> String {
        let resolvedSource = source == .auto ? Language.detect(from: text) : source
        var components = URLComponents(string: "https://api.mymemory.translated.net/get")
        components?.queryItems = [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "langpair", value: "\(resolvedSource.googleCode)|\(target.googleCode)")
        ]
        guard let url = components?.url else { throw TranslationError.invalidURL }

        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw TranslationError.httpError(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let respData = json["responseData"] as? [String: Any],
              let translated = respData["translatedText"] as? String,
              !translated.isEmpty else {
            throw TranslationError.parseError("MyMemory 响应解析失败")
        }
        return translated
    }

    // MARK: - 4. DeepL API (Free & Pro)

    static func translateDeepL(
        text: String,
        from source: Language,
        to target: Language,
        config: TranslationServiceConfig,
        session: URLSession
    ) async throws -> String {
        let key = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw TranslationError.missingAPIKey(config.name) }

        let endpoint: String
        if !config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
           config.baseURL != ServiceKind.deepL.defaultBaseURL {
            endpoint = config.baseURL
        } else {
            endpoint = key.hasSuffix(":fx")
                ? "https://api-free.deepl.com/v2/translate"
                : "https://api.deepl.com/v2/translate"
        }

        guard let url = URL(string: endpoint) else { throw TranslationError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("DeepL-Auth-Key \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var payload: [String: Any] = [
            "text": [text],
            "target_lang": target.deeplCode
        ]
        if source != .auto && !source.deeplCode.isEmpty {
            payload["source_lang"] = source.deeplCode.components(separatedBy: "-").first ?? source.deeplCode
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw TranslationError.httpError(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let translations = json["translations"] as? [[String: Any]],
              let result = translations.first?["text"] as? String,
              !result.isEmpty else {
            throw TranslationError.parseError("DeepL 响应解析失败")
        }
        return result
    }

    // MARK: - 5. Baidu Translate API

    static func translateBaidu(
        text: String,
        from source: Language,
        to target: Language,
        config: TranslationServiceConfig,
        session: URLSession
    ) async throws -> String {
        let appID = config.secondaryKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !appID.isEmpty, !secret.isEmpty else {
            throw TranslationError.missingAPIKey(config.name)
        }

        let salt = String(Int.random(in: 100000...999999))
        let signRaw = "\(appID)\(text)\(salt)\(secret)"
        let digest = Insecure.MD5.hash(data: Data(signRaw.utf8))
        let sign = digest.map { String(format: "%02x", $0) }.joined()

        guard let url = URL(string: config.baseURL.isEmpty ? ServiceKind.baidu.defaultBaseURL : config.baseURL) else {
            throw TranslationError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        var components = URLComponents()
        components.queryItems = [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "from", value: source.baiduCode),
            URLQueryItem(name: "to", value: target.baiduCode),
            URLQueryItem(name: "appid", value: appID),
            URLQueryItem(name: "salt", value: salt),
            URLQueryItem(name: "sign", value: sign)
        ]
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw TranslationError.httpError(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw TranslationError.parseError("百度翻译响应格式错误")
        }
        if let errCode = json["error_code"] as? String {
            let msg = json["error_msg"] as? String ?? errCode
            throw TranslationError.httpError(400, "百度错误 \(errCode): \(msg)")
        }
        guard let list = json["trans_result"] as? [[String: Any]] else {
            throw TranslationError.parseError("百度翻译未返回 trans_result")
        }
        let joined = list.compactMap { $0["dst"] as? String }.joined(separator: "\n")
        guard !joined.isEmpty else { throw TranslationError.emptyResponse }
        return joined
    }

    // MARK: - 6. OpenAI-Compatible Streaming (Gemini, DeepSeek, SiliconFlow, Zhipu, Doubao Ark, Groq, OpenAI, Ollama, Custom)

    static func streamOpenAICompatible(
        messages: [[String: String]],
        config: TranslationServiceConfig,
        session: URLSession,
        onPartial: (@MainActor @Sendable (String) -> Void)?
    ) async throws -> String {
        let key = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if config.kind.requiresAPIKey && key.isEmpty {
            throw TranslationError.missingAPIKey(config.name)
        }

        let endpointString = normalizeChatEndpoint(config.baseURL.isEmpty ? config.kind.defaultBaseURL : config.baseURL)
        guard let url = URL(string: endpointString) else {
            throw TranslationError.invalidURL
        }

        let modelName = config.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? config.kind.defaultModel
            : config.model.trimmingCharacters(in: .whitespacesAndNewlines)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }

        let useStream = onPartial != nil
        let payload: [String: Any] = [
            "model": modelName,
            "messages": messages,
            "temperature": 0.2,
            "stream": useStream
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        if !useStream {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw TranslationError.httpError(http.statusCode, String(data: data, encoding: .utf8) ?? "")
            }
            return try parseNonStreamChoice(data: data)
        }

        let (bytes, response) = try await session.bytes(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            var errData = Data()
            for try await chunk in bytes {
                errData.append(chunk)
                if errData.count > 1024 { break }
            }
            throw TranslationError.httpError(http.statusCode, String(data: errData, encoding: .utf8) ?? "")
        }

        var accumulated = ""
        for try await line in bytes.lines {
            try Task.checkCancellation()
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            // Handle SSE format: "data: {...}"
            let jsonText: String
            if trimmed.hasPrefix("data:") {
                jsonText = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            } else if trimmed.hasPrefix("{") {
                jsonText = trimmed
            } else {
                continue
            }

            if jsonText == "[DONE]" { break }
            guard let jsonData = jsonText.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
                continue
            }

            if let choices = obj["choices"] as? [[String: Any]], let first = choices.first {
                if let delta = first["delta"] as? [String: Any], let piece = delta["content"] as? String {
                    accumulated += piece
                    if let onPartial {
                        let current = accumulated
                        await onPartial(current)
                    }
                } else if let message = first["message"] as? [String: Any], let piece = message["content"] as? String {
                    accumulated = piece
                    if let onPartial {
                        let current = accumulated
                        await onPartial(current)
                    }
                }
            }
        }

        let cleaned = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw TranslationError.emptyResponse }
        return cleaned
    }

    private static func normalizeChatEndpoint(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        let noTrailing = trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed

        if noTrailing.hasSuffix("/chat/completions") {
            return noTrailing
        }
        if noTrailing.hasSuffix("/v1")
            || noTrailing.hasSuffix("/v2")
            || noTrailing.hasSuffix("/v3")
            || noTrailing.hasSuffix("/v4")
            || noTrailing.hasSuffix("/openai") {
            return "\(noTrailing)/chat/completions"
        }
        return "\(noTrailing)/v1/chat/completions"
    }

    private static func parseNonStreamChoice(data: Data) throws -> String {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw TranslationError.parseError("AI 响应格式不兼容")
        }
        let cleaned = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw TranslationError.emptyResponse }
        return cleaned
    }
}
