import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple Intelligence(기기 내장 AI)로 회의록 요약. 무료이고 외부로 전송하지 않는다.
/// 지원하지 않는 기기(오래된 iPad 등)나 Apple Intelligence 가 꺼져 있으면 무료 요약(LocalSummarizer)을 쓴다.
enum AISummary {

    /// 이 기기에서 AI 요약을 쓸 수 있는지
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    /// 쓸 수 없을 때 이유 (설정 안내용)
    static var unavailableReason: String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return ""
            case .unavailable(.appleIntelligenceNotEnabled):
                return "설정 > Apple Intelligence 및 Siri 에서 Apple Intelligence 를 켜면 AI 요약을 쓸 수 있어요."
            case .unavailable(.modelNotReady):
                return "Apple Intelligence 를 준비하는 중이에요. 잠시 후 다시 시도해 주세요."
            case .unavailable(.deviceNotEligible):
                return "이 기기는 Apple Intelligence 를 지원하지 않아 무료 요약을 사용해요."
            default:
                return "지금은 AI 요약을 쓸 수 없어 무료 요약을 사용해요."
            }
        }
        #endif
        return "이 기기는 AI 요약을 지원하지 않아 무료 요약을 사용해요."
    }

    /// AI 요약. 녹취록이 길면 무료 요약으로 먼저 핵심 문장만 추린 뒤 AI 가 다듬는다 (기기 AI 의 입력 길이 제한).
    static func summarize(title: String, transcript: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw AppError(message: "요약할 녹취 내용이 없어요.") }
            let source: String
            if trimmed.count > 2500 {
                source = try LocalSummarizer.summarize(title: title, transcript: trimmed)
            } else {
                source = trimmed
            }

            let session = LanguageModelSession(instructions: """
                당신은 한국어 회의록 정리 비서입니다. 음성 인식으로 받아쓴 녹취록이라 오타나 끊긴 문장이 있을 수 있으니 문맥으로 보정해서 이해하세요.
                아래 형식으로 간결하게 정리하세요. 녹취록에 없는 내용은 지어내지 마세요. 해당 내용이 없으면 "없음"이라고 쓰세요.

                ■ 한 줄 요약
                ■ 주요 논의 내용 (글머리표 3~7개)
                ■ 결정 사항
                ■ 할 일 (담당자 / 기한이 언급되었다면 함께)
                ■ 다음 일정
                """)
            let prompt = "회의 제목: \(title)\n\n<녹취록>\n\(source)\n</녹취록>"
            let response = try await session.respond(to: prompt)
            let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw AppError(message: "AI 요약 결과가 비어 있어요.") }
            return text + "\n\n※ AI 요약: Apple Intelligence 로 이 기기 안에서 정리했어요."
        }
        #endif
        throw AppError(message: unavailableReason)
    }
}
