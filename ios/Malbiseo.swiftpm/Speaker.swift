import AVFoundation

/// 비서 답변을 소리로 읽어준다 (안드로이드 Speaker 와 같은 역할)
@MainActor
final class Speaker {
    static let shared = Speaker()
    private let synth = AVSpeechSynthesizer()

    nonisolated static let speakRepliesKey = "malbiseo.speakReplies"
    nonisolated static let speakTypedKey = "malbiseo.speakTyped"

    func speak(_ text: String) {
        stop()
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

    func stop() {
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    }
}
