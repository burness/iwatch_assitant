import Foundation
import WristNoteCore

enum DeepSeekSummaryError: Error, LocalizedError {
    case missingAPIKey
    case network(String)
    case http(status: Int, message: String?)
    case invalidResponse
    case emptyResponse
    case truncated
    case contentFilter
    case invalidPayload(String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "尚未配置 DeepSeek API Key。请到 设置 → AI 整理（DeepSeek）填写。"
        case .network(let message):
            return "无法连接 DeepSeek：\(message)"
        case .http(let status, let message):
            switch status {
            case 401:
                return "DeepSeek API Key 无效或已过期，请到「设置 → AI 整理」重新填写。"
            case 402:
                return "DeepSeek 账户余额不足，请到 platform.deepseek.com 充值后再试。"
            case 429:
                return "DeepSeek API 请求过于频繁，请稍后重试。"
            default:
                if let message, !message.isEmpty {
                    return "DeepSeek API 请求失败（HTTP \(status)）：\(message)"
                }
                return "DeepSeek API 请求失败（HTTP \(status)）。"
            }
        case .invalidResponse:
            return "DeepSeek 返回了无法解析的响应。"
        case .emptyResponse:
            return "DeepSeek 没有返回摘要内容。"
        case .truncated:
            return "DeepSeek 的回复被截断，请重试。"
        case .contentFilter:
            return "这段转写被 DeepSeek 内容安全策略拦截，无法生成摘要。"
        case .invalidPayload(let message):
            return "DeepSeek 返回的摘要格式无法解析：\(message)"
        }
    }
}

/// Sends only the transcript text to DeepSeek's OpenAI-compatible Chat
/// Completions endpoint. Audio never leaves the device.
actor DeepSeekSummaryService: SummaryProviding {
    private let endpoint = URL(string: "https://api.deepseek.com/chat/completions")!
    private let session: URLSession
    private let apiKeyProvider: @Sendable () -> String?
    private let modelProvider: @Sendable () -> String
    private let chunkCharacterLimit = 12_000

    init(
        session: URLSession = .shared,
        apiKeyProvider: @escaping @Sendable () -> String? = { DeepSeekConfiguration.apiKey },
        modelProvider: @escaping @Sendable () -> String = { DeepSeekConfiguration.model }
    ) {
        self.session = session
        self.apiKeyProvider = apiKeyProvider
        self.modelProvider = modelProvider
    }

    func summarize(
        transcript: [TranscriptSegment],
        duration: TimeInterval,
        context: SummaryContext = SummaryContext()
    ) async throws -> RecordingSummary {
        guard let apiKey = apiKeyProvider()?.trimmingCharacters(in: .whitespacesAndNewlines),
              !apiKey.isEmpty else {
            throw DeepSeekSummaryError.missingAPIKey
        }
        let model = modelProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else {
            throw DeepSeekSummaryError.invalidResponse
        }

        let fallbackKind: RecordingKind = duration < 90 ? .quickNote : .meeting
        let chunks = TranscriptChunker.chunks(
            from: transcript,
            maxCharacters: chunkCharacterLimit
        )

        if chunks.count <= 1 {
            return try await perform(
                apiKey: apiKey,
                model: model,
                system: SummaryPromptBuilder.instructions,
                prompt: SummaryPromptBuilder.prompt(
                    transcript: transcript,
                    duration: duration,
                    context: context
                ),
                fallbackKind: fallbackKind,
                context: context
            )
        }

        var partials: [RecordingSummary] = []
        for chunk in chunks {
            let partial = try await perform(
                apiKey: apiKey,
                model: model,
                system: SummaryPromptBuilder.instructions,
                prompt: SummaryPromptBuilder.prompt(
                    transcript: chunk,
                    duration: duration,
                    context: context
                ),
                fallbackKind: fallbackKind,
                context: context
            )
            partials.append(partial)
        }

        return try await perform(
            apiKey: apiKey,
            model: model,
            system: SummaryPromptBuilder.mergeInstructions,
            prompt: SummaryPromptBuilder.mergePrompt(partials: partials),
            fallbackKind: partials.first?.kind ?? fallbackKind,
            context: context
        )
    }

    private func perform(
        apiKey: String,
        model: String,
        system: String,
        prompt: String,
        fallbackKind: RecordingKind,
        context: SummaryContext
    ) async throws -> RecordingSummary {
        let payload = ChatRequest(
            model: model,
            messages: [
                .init(role: "system", content: system),
                .init(role: "user", content: prompt)
            ],
            temperature: 0.2,
            maxTokens: 2_000,
            responseFormat: .init(type: "json_object"),
            thinking: .init(type: "disabled")
        )

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(payload)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw DeepSeekSummaryError.network(error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw DeepSeekSummaryError.invalidResponse
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            throw DeepSeekSummaryError.http(
                status: httpResponse.statusCode,
                message: Self.errorMessage(from: data)
            )
        }

        let decoded: ChatResponse
        do {
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            decoded = try decoder.decode(ChatResponse.self, from: data)
        } catch {
            throw DeepSeekSummaryError.invalidResponse
        }
        guard let choice = decoded.choices.first else {
            throw DeepSeekSummaryError.emptyResponse
        }
        if choice.finishReason == "length" {
            throw DeepSeekSummaryError.truncated
        }
        if choice.finishReason == "content_filter" {
            throw DeepSeekSummaryError.contentFilter
        }
        guard let content = choice.message.content?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !content.isEmpty else {
            throw DeepSeekSummaryError.emptyResponse
        }

        do {
            return try SummaryPayloadParser.parse(
                content,
                fallbackKind: fallbackKind,
                context: context
            )
        } catch {
            throw DeepSeekSummaryError.invalidPayload(error.localizedDescription)
        }
    }

    private static func errorMessage(from data: Data) -> String? {
        guard let response = try? JSONDecoder().decode(APIErrorResponse.self, from: data) else {
            return nil
        }
        return response.error?.message
    }

    private struct ChatRequest: Encodable {
        struct Message: Encodable {
            let role: String
            let content: String
        }
        struct ResponseFormat: Encodable {
            let type: String
        }
        struct Thinking: Encodable {
            let type: String
        }

        let model: String
        let messages: [Message]
        let temperature: Double
        let maxTokens: Int
        let responseFormat: ResponseFormat
        let thinking: Thinking

        enum CodingKeys: String, CodingKey {
            case model, messages, temperature, thinking
            case maxTokens = "max_tokens"
            case responseFormat = "response_format"
        }
    }

    private struct ChatResponse: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable {
                let content: String?
            }
            let message: Message
            let finishReason: String?
        }
        let choices: [Choice]
    }

    private struct APIErrorResponse: Decodable {
        struct APIError: Decodable {
            let message: String?
        }
        let error: APIError?
    }
}
