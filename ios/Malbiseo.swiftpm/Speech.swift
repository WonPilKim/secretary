import Foundation
import Speech
import AVFoundation

/// 마이크 입력을 음성 인식 요청에 넘겨주는 상자 (오디오 스레드와 화면 스레드가 함께 쓰므로 잠금 사용)
final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var current: SFSpeechAudioBufferRecognitionRequest?

    var request: SFSpeechAudioBufferRecognitionRequest? {
        get { lock.lock(); defer { lock.unlock() }; return current }
        set { lock.lock(); current = newValue; lock.unlock() }
    }
}

/// 마이크 탭(오디오 스레드에서 실행): 소리를 인식 요청에 넣고 음량을 알려준다
func makeTap(box: RequestBox, report: @escaping @Sendable (Float) -> Void) -> AVAudioNodeTapBlock {
    return { buffer, _ in
        box.request?.append(buffer)
        guard let data = buffer.floatChannelData?[0] else { return }
        let n = Int(buffer.frameLength)
        if n == 0 { return }
        var sum: Float = 0
        for i in 0..<n { sum += data[i] * data[i] }
        let rms = (sum / Float(n)).squareRoot()
        report(min(1, rms * 12))
    }
}

/// 음성 인식 결과 처리기 (백그라운드에서 호출됨)
func makeHandler(_ deliver: @escaping @Sendable (String?, Bool, Bool) -> Void)
    -> (SFSpeechRecognitionResult?, Error?) -> Void {
    return { result, error in
        deliver(result?.bestTranscription.formattedString, result?.isFinal ?? false, error != nil)
    }
}

/// iPhone·iPad 음성 인식 (안드로이드 SpeechController 와 같은 역할)
/// continuous = false : 한 번 말하고 멈추면 끝 (비서·제목 입력)
/// continuous = true  : 멈출 때까지 계속 받아쓰기 (회의 기록)
@MainActor
final class SpeechRecorder: ObservableObject {
    @Published private(set) var listening = false
    @Published private(set) var partial = ""
    @Published private(set) var level: Float = 0
    @Published var errorMessage: String?

    /// 한 문장(구간)이 확정될 때마다 호출
    var onFinal: (String) -> Void = { _ in }
    /// 한 번 듣기(continuous = false)에서 마지막에 "저장"이라고 말하면 바로 듣기를 끝내고,
    /// "저장"을 뺀 내용(비어 있을 수 있음)으로 호출한다. 없으면 onFinal 로 넘긴다.
    var onSaveWord: ((String) -> Void)?

    /// 끝맺음 말: "… 저장", "저장해", "저장해 줘" (끝에 붙은 문장부호 허용)
    private static let saveWord = "\\s*저장(\\s*해(\\s*줘)?|하기|해요)?\\s*[.!?。]*\\s*$"
    private var saveCheck = 0

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ko-KR"))
    private var engine = AVAudioEngine()
    private let box = RequestBox()
    private var task: SFSpeechRecognitionTask?
    private var continuous = false
    private var session = 0
    private var failures = 0
    private var restartTimer: Timer?

    static func requestPermissions() async -> Bool {
        let speech = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            AVAudioSession.sharedInstance().requestRecordPermission { c.resume(returning: $0) }
        }
    }

    func start(continuous: Bool) async {
        if listening { return }
        errorMessage = nil
        guard await Self.requestPermissions() else {
            errorMessage = "설정 > 앱에서 마이크와 음성 인식을 허용해 주세요."
            return
        }
        guard let recognizer, recognizer.isAvailable else {
            errorMessage = "지금은 음성 인식을 사용할 수 없어요. 인터넷 연결을 확인해 주세요."
            return
        }
        self.continuous = continuous
        failures = 0
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audio.setActive(true, options: .notifyOthersOnDeactivation)
            engine = AVAudioEngine()   // 음성 답변(재생) 뒤에도 마이크가 잘 열리도록 새로 만든다
            let input = engine.inputNode
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0),
                             block: makeTap(box: box) { [weak self] v in
                                 Task { @MainActor in self?.level = v }
                             })
            engine.prepare()
            try engine.start()
            listening = true
            partial = ""
            startTask()
        } catch {
            errorMessage = "마이크를 시작하지 못했어요."
            cleanup()
        }
    }

    /// 듣기 종료. 마지막 문장은 결과가 오면 확정, 안 오면 1.5초 뒤 지금까지 들은 내용으로 확정한다.
    func stop() {
        guard listening else { return }
        listening = false
        restartTimer?.invalidate()
        box.request?.endAudio()
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        let s = session
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, s == self.session else { return }
            self.finalizePartial()
            self.cleanup()
        }
    }

    private func startTask() {
        guard let recognizer else { return }
        session += 1
        let s = session
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        box.request = req
        task = recognizer.recognitionTask(with: req, resultHandler: makeHandler { [weak self] text, isFinal, failed in
            Task { @MainActor in self?.handle(text: text, isFinal: isFinal, failed: failed, session: s) }
        })
        // 한 번의 인식은 약 1분까지라서, 회의 기록은 30초마다 문장을 확정하고 이어서 듣는다
        restartTimer?.invalidate()
        if continuous {
            let b = box
            restartTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: false) { _ in b.request?.endAudio() }
        }
    }

    private func handle(text: String?, isFinal: Bool, failed: Bool, session s: Int) {
        guard s == session else { return }
        if let text, !text.isEmpty { partial = text }
        if !continuous && listening && endsWithSaveWord(partial) {
            // "저장소…"처럼 말이 이어질 수 있어 0.6초 동안 그대로면 끝낸다
            saveCheck += 1
            let c = saveCheck
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 600_000_000)
                guard let self, c == self.saveCheck, s == self.session, self.listening,
                      self.endsWithSaveWord(self.partial) else { return }
                self.finishBySaveWord()
            }
        }
        guard isFinal || failed else { return }
        if !continuous && endsWithSaveWord(partial) { finishBySaveWord(); return }

        let hadText = !partial.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        finalizePartial()
        failures = (failed && !hadText) ? failures + 1 : 0

        if listening && continuous && failures < 5 {
            startTask() // 다음 구간 이어서 듣기
        } else {
            if failures >= 5 { errorMessage = "음성 인식이 계속 실패해요. 인터넷 연결을 확인해 주세요." }
            if listening {
                listening = false
                if engine.isRunning { engine.stop(); engine.inputNode.removeTap(onBus: 0) }
            }
            cleanup()
        }
    }

    private func endsWithSaveWord(_ t: String) -> Bool {
        t.range(of: Self.saveWord, options: .regularExpression) != nil
    }

    /// 마침말 "저장"으로 끝내기: 바로 듣기를 멈추고 "저장"을 뺀 내용을 넘긴다
    private func finishBySaveWord() {
        let text = partial.replacingOccurrences(of: Self.saveWord, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        partial = ""
        listening = false
        restartTimer?.invalidate()
        if engine.isRunning { engine.stop(); engine.inputNode.removeTap(onBus: 0) }
        cleanup()
        if let onSaveWord { onSaveWord(text) } else if !text.isEmpty { onFinal(text) }
    }

    private func finalizePartial() {
        let done = partial.trimmingCharacters(in: .whitespacesAndNewlines)
        partial = ""
        if !done.isEmpty { onFinal(done) }
    }

    private func cleanup() {
        session += 1
        restartTimer?.invalidate()
        task?.cancel()
        task = nil
        box.request = nil
        level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
