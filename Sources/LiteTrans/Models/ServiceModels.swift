import Foundation

enum RoutingMode: String, CaseIterable, Codable, Identifiable {
    case smart = "smart"
    case fast = "fast"
    case accurate = "accurate"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .smart: return "智能模式"
        case .fast: return "极速模式"
        case .accurate: return "精译模式"
        }
    }

    var subtitle: String {
        switch self {
        case .smart: return "单词/短语走极速免费源，长句/段落走 AI 流式精译，失败自动兜底"
        case .fast: return "优先调用免费传统翻译源（Google / Bing），最快响应、零额度消耗"
        case .accurate: return "优先调用 AI 大模型流式精译，兼顾语境与表达，失败自动回退免费源"
        }
    }
}

enum ServiceKind: String, CaseIterable, Codable, Identifiable {
    // Built-in Free (No API key required)
    case googleFree = "google_free"
    case bingFree = "bing_free"
    case myMemoryFree = "mymemory_free"

    // Dedicated Translation APIs (Free tier available)
    case deepL = "deepl"
    case baidu = "baidu"

    // AI LLM Providers (OpenAI-compatible & Native, supports streaming + follow-up chat)
    case gemini = "gemini"
    case deepSeek = "deepseek"
    case siliconFlow = "siliconflow"
    case zhipu = "zhipu"
    case doubaoArk = "doubao_ark"
    case groq = "groq"
    case openAI = "openai"
    case ollama = "ollama"
    case customOpenAI = "custom_openai"

    var id: String { rawValue }

    var isAI: Bool {
        switch self {
        case .googleFree, .bingFree, .myMemoryFree, .deepL, .baidu:
            return false
        case .gemini, .deepSeek, .siliconFlow, .zhipu, .doubaoArk, .groq, .openAI, .ollama, .customOpenAI:
            return true
        }
    }

    var requiresAPIKey: Bool {
        switch self {
        case .googleFree, .bingFree, .myMemoryFree, .ollama:
            return false
        default:
            return true
        }
    }

    var defaultName: String {
        switch self {
        case .googleFree: return "Google 翻译"
        case .bingFree: return "Bing 翻译"
        case .myMemoryFree: return "MyMemory"
        case .deepL: return "DeepL"
        case .baidu: return "百度翻译"
        case .gemini: return "Gemini"
        case .deepSeek: return "DeepSeek"
        case .siliconFlow: return "硅基流动"
        case .zhipu: return "智谱 GLM"
        case .doubaoArk: return "豆包 / 火山方舟"
        case .groq: return "Groq"
        case .openAI: return "OpenAI"
        case .ollama: return "Ollama 本地"
        case .customOpenAI: return "自定义 OpenAI"
        }
    }

    var badgeHint: String {
        switch self {
        case .googleFree: return "免费 · 免 Key"
        case .bingFree: return "免费 · 免 Key"
        case .myMemoryFree: return "免费 · 备用源"
        case .deepL: return "月免费 50 万字"
        case .baidu: return "月免费额度"
        case .gemini: return "AI · 免费额度"
        case .deepSeek: return "AI · 极低价"
        case .siliconFlow: return "AI · 含免费模型"
        case .zhipu: return "AI · 含免费模型"
        case .doubaoArk: return "AI · 火山方舟"
        case .groq: return "AI · 超快免费"
        case .openAI: return "AI · GPT"
        case .ollama: return "AI · 本地离线"
        case .customOpenAI: return "AI · OpenAI 兼容"
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .googleFree: return "https://translate.googleapis.com"
        case .bingFree: return "https://api-edge.cognitive.microsofttranslator.com"
        case .myMemoryFree: return "https://api.mymemory.translated.net"
        case .deepL: return "https://api-free.deepl.com/v2/translate"
        case .baidu: return "https://fanyi-api.baidu.com/api/trans/vip/translate"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"
        case .deepSeek: return "https://api.deepseek.com/v1/chat/completions"
        case .siliconFlow: return "https://api.siliconflow.cn/v1/chat/completions"
        case .zhipu: return "https://open.bigmodel.cn/api/paas/v4/chat/completions"
        case .doubaoArk: return "https://ark.cn-beijing.volces.com/api/v3/chat/completions"
        case .groq: return "https://api.groq.com/openai/v1/chat/completions"
        case .openAI: return "https://api.openai.com/v1/chat/completions"
        case .ollama: return "http://127.0.0.1:11434/v1/chat/completions"
        case .customOpenAI: return "https://api.openai.com/v1/chat/completions"
        }
    }

    var defaultModel: String {
        switch self {
        case .gemini: return "gemini-2.5-flash"
        case .deepSeek: return "deepseek-chat"
        case .siliconFlow: return "Qwen/Qwen2.5-7B-Instruct"
        case .zhipu: return "glm-4-flash"
        case .doubaoArk: return "doubao-1-5-lite-32k-250115"
        case .groq: return "llama-3.3-70b-versatile"
        case .openAI: return "gpt-4o-mini"
        case .ollama: return "qwen2.5:7b"
        case .customOpenAI: return "gpt-4o-mini"
        default: return ""
        }
    }

    var recommendedModels: [String] {
        switch self {
        case .deepSeek: return ["deepseek-chat", "deepseek-reasoner"]
        case .gemini: return ["gemini-2.5-flash", "gemini-2.5-flash-lite", "gemini-2.0-flash"]
        case .siliconFlow: return ["Qwen/Qwen2.5-7B-Instruct", "THUDM/glm-4-9b-chat", "deepseek-ai/DeepSeek-V3"]
        case .zhipu: return ["glm-4-flash", "glm-4-air"]
        case .groq: return ["llama-3.3-70b-versatile", "llama-3.1-8b-instant"]
        case .openAI: return ["gpt-4o-mini", "gpt-4.1-mini"]
        case .ollama: return ["qwen2.5:7b", "llama3.2:latest"]
        default: return []
        }
    }

    var apiKeyDocHint: String {
        switch self {
        case .googleFree, .bingFree, .myMemoryFree:
            return "无需 API Key，开箱即用。如国内直连超时可在「常规」里设置本地代理。"
        case .deepL:
            return "填入 DeepL API Key（末尾带 :fx 自动使用免费端点，否则自动使用 Pro 端点）。"
        case .baidu:
            return "填入百度翻译开放平台的 APP ID 与密钥（标准版有每月免费字符额度）。"
        case .gemini:
            return "在 Google AI Studio 获取免费 API Key（推荐 gemini-2.5-flash）。"
        case .siliconFlow:
            return "硅基流动提供 Qwen2.5-7B-Instruct 等免费模型，国内直连无需代理。"
        case .zhipu:
            return "智谱开放平台提供 glm-4-flash 免费模型，国内直连速度快。"
        case .deepSeek:
            return "DeepSeek API 翻译质量极高、成本极低，国内直连稳定。"
        case .doubaoArk:
            return "火山方舟 API Key，Model 填你的推理接入点 ID（ep-...）或模型名。"
        case .groq:
            return "Groq 提供免费额度，推理速度极快（毫秒级首字）。"
        case .openAI:
            return "填入 OpenAI API Key，支持自定义中转 Base URL。"
        case .ollama:
            return "本地运行 Ollama 即可完全离线免费翻译（默认端口 11434）。"
        case .customOpenAI:
            return "兼容任意 OpenAI /v1/chat/completions 协议服务。"
        }
    }
}

struct TranslationServiceConfig: Codable, Identifiable, Equatable {
    var id: String
    var kind: ServiceKind
    var name: String
    var isEnabled: Bool
    var apiKey: String
    var secondaryKey: String // Used as Baidu APP ID when kind == .baidu
    var baseURL: String
    var model: String

    var isReady: Bool {
        if !isEnabled { return false }
        if kind == .baidu {
            return !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                   !secondaryKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if kind.requiresAPIKey {
            return !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return true
    }

    static func defaultCatalog() -> [TranslationServiceConfig] {
        let defaultEnabled: Set<ServiceKind> = [.googleFree, .bingFree, .myMemoryFree]
        let orderedKinds: [ServiceKind] = [
            .googleFree, .bingFree, .myMemoryFree,
            .gemini, .siliconFlow, .zhipu, .deepSeek, .doubaoArk, .groq, .openAI,
            .deepL, .baidu, .ollama, .customOpenAI
        ]
        return orderedKinds.map { kind in
            TranslationServiceConfig(
                id: kind.rawValue,
                kind: kind,
                name: kind.defaultName,
                isEnabled: defaultEnabled.contains(kind),
                apiKey: "",
                secondaryKey: "",
                baseURL: kind.defaultBaseURL,
                model: kind.defaultModel
            )
        }
    }
}

enum QuickActionKind: String, Identifiable {
    case translate
    case optimizePrompt
    case explain
    case summarize

    var id: String { rawValue }

    var title: String {
        switch self {
        case .translate: return "轻译"
        case .optimizePrompt: return "优化提示词"
        case .explain: return "解释"
        case .summarize: return "总结"
        }
    }

    var systemPrompt: String {
        switch self {
        case .translate:
            return "You are a professional translator."
        case .optimizePrompt:
            return "你是一位资深的 Prompt 工程师。请将用户提供的文本改写为清晰、结构化、可直接给 AI 使用的高质量提示词。只输出优化后的提示词，不要多余解释。"
        case .explain:
            return "请用简洁易懂的中文解释用户提供的这段文本的核心含义、关键术语和语境。"
        case .summarize:
            return "请用简洁的中文分点总结用户提供的这段文本的核心要点。"
        }
    }
}

struct ChatTurn: Identifiable, Equatable {
    let id = UUID()
    let role: String // "user" or "assistant"
    var content: String
}

struct TranslationOutput {
    let translatedText: String
    let detectedSource: Language
    let serviceName: String
    let serviceId: String
}
