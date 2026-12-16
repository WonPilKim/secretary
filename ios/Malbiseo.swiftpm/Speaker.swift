import AVFoundation

/// 비서 답변을 소리로 읽어준다 (안드로이드 Speaker 와 같은 역할)
@MainActor
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()
    private let synth = AVSpeechSynthesizer()
    /// 다 읽고 나서 할 일 (호출어 듣기 다시 시작 등)
    private var onDone: (() -> Void)?

    nonisolated static let speakRepliesKey = "malbiseo.speakReplies"
    nonisolated static let speakTypedKey = "malbiseo.speakTyped"

    override init() {
        super.init()
        synth.delegate = self
    }

    var isSpeaking: Bool { synth.isSpeaking }

    func speak(_ text: String, then done: (() -> Void)? = nil) {
        stop()
        onDone = done
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? audio.setActive(true)
        // 글머리표·따옴표처럼 읽기 어색한 기호는 빼고 읽는다
        let clean = text
            .replacingOccurrences(of: "•", with: "")
            .replacingOccurrences(of: "\"", with: "")
        let u = AVSpeechUtterance(string: clean)
        u.voice = AVSpeechSynthesisVoice(language: "ko-KR")
        u.rate = AVSpeechUtteranceDefaultSpeechRate
        synth.speak(u)
    }

    /// 읽기를 멈춘다. 다 읽은 뒤 할 일은 실행하지 않는다
    func stop() {
        onDone = nil
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    }

    private func finished() {
        let d = onDone
        onDone = nil
        d?()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished() }
    }
}
