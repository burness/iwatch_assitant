import Foundation
import FoundationModels
import WristNoteCore

enum SummaryServiceError: LocalizedError {
    case modelUnavailable(String)
    case unsupportedLanguage
    case invalidOutput

    var errorDescription: String? {
        switch self {
        case .modelUnavailable(let reason):
            return "AI 整理暂时不可用：\(reason)"
        case .unsupportedLanguage:
            return "当前设备的本地模型不支持中文，暂时无法整理。"
        case .invalidOutput:
            return "AI 没有返回可用的摘要，请重试。"
        }
    }
}

/// Local-only summary service backed by Apple Foundation Models. If the model
/// is unavailable, the transcript is still kept and the UI offers a retry.
actor FoundationModelsSummaryService: SummaryProviding {
    private let mergeCharacterThreshold = 1_800

    func summarize(
        transcript: [TranscriptSegment],
        duration: TimeInterval,
        context: SummaryContext = SummaryContext()
    ) async throws -> RecordingSummary {
        let model = SystemLanguageModel.default
        guard model.isAvailable else {
            throw SummaryServiceError.modelUnavailable(availabilityDescription(model))
        }
        guard model.supportsLocale(Locale(identifier: "zh-CN")) else {
            throw SummaryServiceError.unsupportedLanguage
        }

        let transcriptText = transcript.map(\.text).joined()
        if transcriptText.count <= mergeCharacterThreshold {
            return try await singlePass(
                model: model,
                transcript: transcript,
                duration: duration,
                context: context
            )
        }

        let chunks = TranscriptChunker.chunks(from: transcript)
        var partials: [RecordingSummary] = []
        for chunk in chunks {
            let session = LanguageModelSession(
                model: model,
                instructions: SummaryPromptBuilder.instructions
            )
            let prompt = SummaryPromptBuilder.prompt(
                transcript: chunk,
                duration: duration,
                context: context
            )
            let response = try await session.respond(
                to: prompt,
                options: GenerationOptions(temperature: 0.2, maximumResponseTokens: 1_200)
            )
            partials.append(try SummaryPayloadParser.parse(response.content, context: context))
        }

        let mergeSession = LanguageModelSession(
            model: model,
            instructions: SummaryPromptBuilder.mergeInstructions
        )
        let mergePrompt = SummaryPromptBuilder.mergePrompt(partials: partials)
        let mergeResponse = try await mergeSession.respond(
            to: mergePrompt,
            options: GenerationOptions(temperature: 0.1, maximumResponseTokens: 1_400)
        )
        return try SummaryPayloadParser.parse(
            mergeResponse.content,
            fallbackKind: partials.first?.kind ?? .meeting,
            context: context
        )
    }

    private func singlePass(
        model: SystemLanguageModel,
        transcript: [TranscriptSegment],
        duration: TimeInterval,
        context: SummaryContext
    ) async throws -> RecordingSummary {
        let session = LanguageModelSession(
            model: model,
            instructions: SummaryPromptBuilder.instructions
        )
        let prompt = SummaryPromptBuilder.prompt(
            transcript: transcript,
            duration: duration,
            context: context
        )
        let response = try await session.respond(
            to: prompt,
            options: GenerationOptions(temperature: 0.2, maximumResponseTokens: 1_400)
        )
        let kind: RecordingKind = duration < 90 ? .quickNote : .meeting
        return try SummaryPayloadParser.parse(
            response.content,
            fallbackKind: kind,
            context: context
        )
    }

    private func availabilityDescription(_ model: SystemLanguageModel) -> String {
        switch model.availability {
        case .available:
            return ""
        case .unavailable(.deviceNotEligible):
            // deviceNotEligible is broader than "hardware is unsupported":
            // language, region, and available storage can also affect
            // eligibility (Apple's "Detecting available Apple Foundation
            // Models" guide). In particular, system-level Apple Intelligence
            // can be on while the FoundationModels API is still unavailable.
            return "系统未向此设备开放本机 Apple Foundation Models 接口（可能受地区、系统语言或可用存储空间限制；这不代表 iPhone 不支持 Apple 智能）"
        case .unavailable(.appleIntelligenceNotEnabled):
            return "Apple 智能未开启，请到 设置 → Apple 智能与 Siri 中开启"
        case .unavailable(.modelNotReady):
            return "本机 Apple 智能模型尚未就绪（可能正在下载），请稍后重试"
        @unknown default:
            return "本机 Apple 智能模型不可用（未知原因）"
        }
    }
}
