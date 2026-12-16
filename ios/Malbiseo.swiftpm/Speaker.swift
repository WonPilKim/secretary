import AVFoundation

/// 비서 답변을 소리로 읽어준다 (안드로이드 Speaker 와 같은 역할)
@MainActor
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()
    private let synth = AVSpeechSynthesizer()
    /// 다 읽고 나서 할 일 (호출어 듣기 다시 시작 등)
    private var onDone: (() -> Void)?
    /// 지금 읽고 있는 문장 (끝난 알림이 이 문장 것인지 확인용)
    private var current: ObjectIdentifier?

    nonisolated static let speakRepliesKey = "malbiseo.speakReplies"
    nonisolated static let speakTypedKey = "malbiseo.speakTyped"

    override init() {
        super.init()
        synth.delegate = self
    }

    /// 다 읽은 순간에도 synth.isSpeaking 이 잠깐 true 로 남아 있어서 직접 기록한다
    private(set) var isSpeaking = false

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
        let id = ObjectIdentifier(u)
        current = id
        isSpeaking = true
        synth.speak(u)
        // 끝났다는 알림이 오지 않는 경우(목소리 없음 등)를 대비해 충분히 지나면 끝난 것으로 본다
        let limit = UInt64(max(6.0, Double(clean.count) * 0.35) * 1_000_000_000)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: limit)
            self?.finished(id)
        }
    }

    /// 읽기를 멈춘다. 다 읽은 뒤 할 일은 실행하지 않는다
    func stop() {
        onDone = nil
        current = nil
        isSpeaking = false
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    }

    private func finished(_ id: ObjectIdentifier) {
        guard id == current else { return }
        current = nil
        isSpeaking = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        let d = onDone
        onDone = nil
        d?()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finished(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finished(id) }
    }
}
