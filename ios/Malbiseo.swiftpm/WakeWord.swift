import Foundation
import Speech
import AVFoundation
import AudioToolbox

/// 호출 듣기용 상자: 인식 요청에 소리를 넣고, 최근 1.5초를 기억해 두었다가
/// 새 구간을 시작할 때 먼저 넣어 준다 (구간이 바뀌는 순간 "말비서"를 놓치지 않게)
final class WakeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var current: SFSpeechAudioBufferRecognitionRequest?
    private var recent: [AVAudioPCMBuffer] = []
    private var recentFrames: AVAudioFrameCount = 0

    func append(_ buffer: AVAudioPCMBuffer) {
        guard let copy = Self.copy(buffer) else { return }
        lock.lock(); defer { lock.unlock() }
        current?.append(copy)
        recent.append(copy)
        recentFrames += copy.frameLength
        let keep = AVAudioFrameCount(copy.format.sampleRate * 1.5)
        while recentFrames > keep, let first = recent.first {
            recentFrames -= first.frameLength
            recent.removeFirst()
        }
    }

    func set(_ req: SFSpeechAudioBufferRecognitionRequest?, prefill: Bool) {
        lock.lock(); defer { lock.unlock() }
        current = req
        if prefill, let req { recent.forEach { req.append($0) } }
    }

    func end() {
        lock.lock(); defer { lock.unlock() }
        current?.endAudio()
    }

    func reset() {
        lock.lock(); defer { lock.unlock() }
        current = nil
        recent = []
        recentFrames = 0
    }

    private static func copy(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let c = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: b.frameLength) else { return nil }
        c.frameLength = b.frameLength
        let n = Int(b.format.channelCount)
        if let src = b.floatChannelData, let dst = c.floatChannelData {
            for ch in 0..<n { dst[ch].update(from: src[ch], count: Int(b.frameLength)) }
            return c
        }
        return nil
    }
}

private func makeWakeTap(_ box: WakeBox) -> AVAudioNodeTapBlock {
    return { buffer, _ in box.append(buffer) }
}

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
    private static let wakeWord = "(?:[말발]\\s*[비삐]\\s*[서써]|마\\s*비\\s*서)(?:\\s*(?:야|아|님|씨))?[\\s,.!?~]*"
    private static let saveWord = "\\s*저장(\\s*해(\\s*줘)?|하기|해요)?\\s*[.!?。]*\\s*$"

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ko-KR"))
    private var engine = AVAudioEngine()
    private let box = WakeBox()
    private var task: SFSpeechRecognitionTask?
    private var session = 0
    private var segmentTimer: Timer?
    private var silenceTask: Task<Void, Never>?
    private var segmentStartedAt = Date()
    private var quickFailures = 0
    private var followUp = false
    /// start() 가 권한 확인 등을 기다리는 동안 다시 불리지 않게
    private var starting = false
    /// "말비서"를 알아들으면 "네" 하고 대답한다 (마이크를 끄지 않고 그대로 재생)
    private let voice = AVSpeechSynthesizer()
    /// 마이크에 다시 들어온 "네"는 명령에서 뺀다
    /// 부를 이름 ("김원필" → "네, 김원필님"). 비어 있으면 "네, 대표님"
    var callName = "" {
        didSet {
            // 이름 글자 사이에 띄어쓰기가 들어가도("김 원필 님") 빼도록
            let n = callName.map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: "\\s*")
            let names = n.isEmpty ? "대표" : "대표|\(n)"
            echoYes = "^\\s*(네[\\s,.!?~]*)?((\(names))\\s*님[\\s,.!?~]*)?"
        }
    }
    private var echoYes = "^\\s*(네[\\s,.!?~]*)?(대표\\s*님[\\s,.!?~]*)?"

    var isActive: Bool { mode != .off }
    /// 비서가 되물은 대답을 듣는 중 ("말비서" 없이)
    var isFollowUp: Bool { mode == .command && followUp }

    /// followUp: 비서가 되물은 뒤(“무엇을 메모할까요?” 등) — "말비서" 없이 바로 대답을 듣는다
    func start(followUp: Bool = false) async {
        // 이미 "말비서"를 기다리는 중에 비서가 되물었으면, 그대로 대답 듣기로 바꾼다
        if mode == .waiting && followUp {
            self.followUp = true
            heard = ""
            mode = .command
            onWake()
            armSilence(firstWait: true)
            return
        }
        if mode != .off || starting { return }
        starting = true
        defer { starting = false }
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
            // 재생도 되게 해서 "말비서"를 알아들으면 짧은 소리로 알려 준다
            try audio.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .duckOthers, .allowBluetooth])
            try audio.setActive(true, options: .notifyOthersOnDeactivation)
            try? audio.overrideOutputAudioPort(.speaker)   // "네, 대표님"이 작게 들리지 않도록 큰 스피커로
            engine = AVAudioEngine()   // 음성 답변(재생) 뒤에도 마이크가 잘 열리도록 새로 만든다
            let input = engine.inputNode
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0),
                             block: makeWakeTap(box))
            engine.prepare()
            try engine.start()
            heard = ""
            quickFailures = 0
            self.followUp = followUp
            mode = followUp ? .command : .waiting
            box.reset()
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
        box.end()
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        session += 1
        task?.cancel()
        task = nil
        box.reset()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func startSegment() {
        guard let recognizer, mode != .off else { return }
        session += 1
        let s = session
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        req.contextualStrings = ["말비서"]   // 인식기에 "말비서"라는 낱말을 알려 준다
        // 새 구간은 직전 1.5초 소리부터 듣는다 (구간이 바뀌는 순간 부른 말도 놓치지 않게)
        box.set(req, prefill: mode == .waiting)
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
                b.end()
            }
        }
    }

    private func handle(text: String?, isFinal: Bool, failed: Bool, session s: Int) {
        guard s == session, mode != .off else { return }
        let t = text ?? ""

        if mode == .waiting, let r = t.range(of: Self.wakeWord, options: [.regularExpression, .backwards]) {
            mode = .command
            heard = String(t[r.upperBound...])
                .replacingOccurrences(of: echoYes, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            sayYes()
            onWake()
            armSilence(firstWait: true)
        } else if mode == .command, !t.isEmpty {
            var now: String?
            if let r = t.range(of: Self.wakeWord, options: [.regularExpression, .backwards]) {
                now = String(t[r.upperBound...])
            } else if followUp {
                now = t   // 되물은 대답은 "말비서" 없이 말한다
            }
            if !followUp { now = now?.replacingOccurrences(of: echoYes, with: "", options: .regularExpression) }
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
        // 바로 다음 구간을 시작한다 (쉬는 동안 부르면 못 들으므로). 계속 실패할 때만 잠깐 쉰다
        let delay: UInt64 = quickFailures >= 2 ? 1_500_000_000 : 0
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
        let wait: UInt64 = firstWait ? (followUp ? 8_000_000_000 : 6_000_000_000) : (ends ? 700_000_000 : 1_600_000_000)
        let s = session
        silenceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: wait)
            guard !Task.isCancelled, let self, self.mode == .command, s == self.session else { return }
            if self.heard.isEmpty { self.backToWaiting() } else { self.finish() }
        }
    }

    private func sayYes() {
        let u = AVSpeechUtterance(string: callName.isEmpty ? "네, 대표님" : "네, \(callName)님")
        u.voice = AVSpeechSynthesisVoice(language: "ko-KR")
        u.rate = AVSpeechUtteranceDefaultSpeechRate
        u.volume = 1.0
        if voice.isSpeaking { voice.stopSpeaking(at: .immediate) }
        voice.speak(u)
    }

    private func backToWaiting() {
        silenceTask?.cancel()
        heard = ""
        followUp = false
        mode = .waiting
        box.end()
        task?.cancel()
        startSegment()
    }

    private func finish() {
        let raw = heard
        let saved = raw.range(of: Self.saveWord, options: .regularExpression) != nil
        let cmd = raw.replacingOccurrences(of: Self.saveWord, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.!?~"))
        // "아", "음"처럼 한 글자만 들렸으면 명령이 아니라 보고 계속 기다린다.
        // 단, 비서가 되물은 뒤의 "네", "응"은 대답으로 받는다
        if cmd.count < 2 && !saved && !(followUp && !cmd.isEmpty) { backToWaiting(); return }
        stop()
        onCommand(cmd.isEmpty && saved ? "저장" : cmd, saved && !cmd.isEmpty)
    }
}
