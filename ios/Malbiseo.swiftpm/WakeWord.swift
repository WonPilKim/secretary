import Foundation
import Speech
import AVFoundation

/// 앱이 켜져 있는 동안 "말비서"라는 부름을 기다렸다가, 이어지는 명령을 받아 넘긴다.
/// - 아이폰은 앱이 닫히거나 화면이 꺼지면 마이크를 쓸 수 없어서, 화면에 켜져 있을 때만 동작한다.
/// - 한 번의 인식은 약 1분까지라 30초마다 새로 시작한다.
/// - 명령은 말이 1.6초 멈추면 끝(마침말 "저장"이면 0.7초), 부른 뒤 6초 동안 말이 없으면 다시 기다린다.
@MainActor
final class WakeListener: ObservableObject {
    enum Mode { case off, waiting, command }

    nonisolated static let enabledKey = "malbiseo.wakeWord"

    @Published private(set) var mode: Mode = .off
    /// 부른 뒤 지금까지 들은 명령
    @Published private(set) var heard = ""
    @Published var errorMessage: String?

    /// (명령, 마침말 "저장"으로 끝났는지). 호출되면 듣기는 멈춘 상태이고, 다시 기다리려면 start() 를 부른다.
    var onCommand: (String, Bool) -> Void = { _, _ in }
    /// "말비서"가 들린 순간 (진동 등)
    var onWake: () -> Void = {}

    // "말비서" — 인식기가 "말 비서", "발비서", "말비서야"처럼 적어도 알아듣는다
    private static let wakeWord = "[말발]\\s*비\\s*서(?:\\s*(?:야|아|님|씨))?[\\s,.!?~]*"
    private static let saveWord = "\\s*저장(\\s*해(\\s*줘)?|하기|해요)?\\s*[.!?。]*\\s*$"

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ko-KR"))
    private var engine = AVAudioEngine()
    private let box = RequestBox()
    private var task: SFSpeechRecognitionTask?
    private var session = 0
    private var segmentTimer: Timer?
    private var silenceTask: Task<Void, Never>?
    private var segmentStartedAt = Date()
    private var quickFailures = 0
    private var followUp = false

    var isActive: Bool { mode != .off }

    /// followUp: 비서가 되물은 뒤(“무엇을 메모할까요?” 등) — "말비서" 없이 바로 대답을 듣는다
    func start(followUp: Bool = false) async {
        if mode != .off { return }
        errorMessage = nil
        guard await SpeechRecorder.requestPermissions() else {
            errorMessage = "설정 > 앱에서 마이크와 음성 인식을 허용해 주세요."
            return
        }
        guard mode == .off else { return }
        guard let recognizer, recognizer.isAvailable else {
            errorMessage = "지금은 음성 인식을 사용할 수 없어요. 인터넷 연결을 확인해 주세요."
            return
        }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audio.setActive(true, options: .notifyOthersOnDeactivation)
            engine = AVAudioEngine()   // 음성 답변(재생) 뒤에도 마이크가 잘 열리도록 새로 만든다
            let input = engine.inputNode
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0),
                             block: makeTap(box: box) { _ in })
            engine.prepare()
            try engine.start()
            heard = ""
            quickFailures = 0
            self.followUp = followUp
            mode = followUp ? .command : .waiting
            startSegment()
            if followUp { onWake(); armSilence(firstWait: true) }
        } catch {
            errorMessage = "마이크를 시작하지 못했어요."
            stop()
        }
    }

    /// 듣기를 완전히 멈춘다 (넘길 명령 없음)
    func stop() {
        mode = .off
        heard = ""
        silenceTask?.cancel()
        segmentTimer?.invalidate()
        box.request?.endAudio()
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        session += 1
        task?.cancel()
        task = nil
        box.request = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func startSegment() {
        guard let recognizer, mode != .off else { return }
        session += 1
        let s = session
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        // 기기 안에서 인식할 수 있으면 그렇게 한다 (계속 들어도 서버 사용 제한에 걸리지 않게)
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        box.request = req
        segmentStartedAt = Date()
        task = recognizer.recognitionTask(with: req, resultHandler: makeHandler { [weak self] text, isFinal, failed in
            Task { @MainActor in self?.handle(text: text, isFinal: isFinal, failed: failed, session: s) }
        })
        segmentTimer?.invalidate()
        let b = box
        segmentTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: false) { [weak self] _ in
            Task { @MainActor in
                // 명령을 듣는 중이면 끝날 때까지 기다린다
                guard let self, self.mode == .waiting else { return }
                b.request?.endAudio()
            }
        }
    }

    private func handle(text: String?, isFinal: Bool, failed: Bool, session s: Int) {
        guard s == session, mode != .off else { return }
        let t = text ?? ""

        if mode == .waiting, let r = t.range(of: Self.wakeWord, options: [.regularExpression, .backwards]) {
            mode = .command
            heard = String(t[r.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            onWake()
            armSilence(firstWait: true)
        } else if mode == .command, !t.isEmpty {
            var now: String?
            if let r = t.range(of: Self.wakeWord, options: [.regularExpression, .backwards]) {
                now = String(t[r.upperBound...])
            } else if followUp {
                now = t   // 되물은 대답은 "말비서" 없이 말한다
            }
            if let n = now?.trimmingCharacters(in: .whitespacesAndNewlines), n != heard {
                heard = n
                armSilence(firstWait: heard.isEmpty)
            }
        }

        guard isFinal || failed else { return }
        if mode == .command {
            if heard.isEmpty { backToWaiting() } else { finish() }
            return
        }
        // 다음 구간 이어서 듣기. 시작하자마자 계속 실패하면(인터넷 끊김 등) 잠시 쉬었다가 다시
        let quick = Date().timeIntervalSince(segmentStartedAt) < 2
        quickFailures = (failed && quick) ? quickFailures + 1 : 0
        if quickFailures >= 8 {
            errorMessage = "음성 인식이 계속 실패해 호출 듣기를 멈췄어요. 인터넷 연결을 확인해 주세요."
            stop()
            return
        }
        let delay: UInt64 = quickFailures > 0 ? 2_000_000_000 : 100_000_000
        let cur = session
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard let self, self.mode == .waiting, cur == self.session else { return }
            self.startSegment()
        }
    }

    /// 말이 멈추면 명령 끝. 부르기만 하고 말이 없으면 6초 뒤 다시 기다린다
    private func armSilence(firstWait: Bool) {
        silenceTask?.cancel()
        let ends = heard.range(of: Self.saveWord, options: .regularExpression) != nil
        let wait: UInt64 = firstWait ? 6_000_000_000 : (ends ? 700_000_000 : 1_600_000_000)
        let s = session
        silenceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: wait)
            guard !Task.isCancelled, let self, self.mode == .command, s == self.session else { return }
            if self.heard.isEmpty { self.backToWaiting() } else { self.finish() }
        }
    }

    private func backToWaiting() {
        silenceTask?.cancel()
        heard = ""
        followUp = false
        mode = .waiting
        box.request?.endAudio()
        task?.cancel()
        startSegment()
    }

    private func finish() {
        let raw = heard
        let saved = raw.range(of: Self.saveWord, options: .regularExpression) != nil
        let cmd = raw.replacingOccurrences(of: Self.saveWord, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.!?~"))
        stop()
        onCommand(cmd.isEmpty && saved ? "저장" : cmd, saved && !cmd.isEmpty)
    }
}
