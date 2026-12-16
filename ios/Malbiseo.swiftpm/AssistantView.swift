import SwiftUI
import UIKit
import Combine

struct ChatMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let fromUser: Bool
}

/// 비서 탭: 안드로이드와 같은 대화 화면
/// 머리글 → 오늘 일정 카드 → 말풍선 → 빠른 명령 → 입력창
struct AssistantView: View {
    @EnvironmentObject var model: AppModel
    @Binding var tab: AppTab
    @State private var input = ""
    @StateObject private var speech = SpeechRecorder()
    @AppStorage(Speaker.speakRepliesKey) private var speakReplies = true
    @AppStorage(Speaker.speakTypedKey) private var speakTyped = false
    /// 일정 추가 대화 상태: 저장할지 확인하는 중 / 제목을 묻는 중
    @State private var pendingSchedule: Schedule?
    @State private var askingTitleFor: Date?
    /// "말비서" 호출 듣기 (설정에서 켜기)
    @StateObject private var wake = WakeListener()
    @AppStorage(WakeListener.enabledKey) private var wakeOn = false
    @Environment(\.scenePhase) private var scenePhase
    /// 명령을 처리하는 중 (이때는 호출 듣기를 다시 켜지 않는다)
    @State private var busy = false
    /// 마이크 버튼으로 받아쓰는 중 (호출 듣기와 마이크가 겹치지 않게)
    @State private var manualMic = false
    /// "무엇을 메모할까요?" 다음 말을 메모로 저장
    @State private var awaitingMemo = false
    /// 이번 말이 "… 저장"으로 끝났는지 (그러면 메모를 묻는 말이 아니라 저장으로 본다)
    @State private var saveIntent = false
    /// 혹시 다시 켜지지 못한 경우를 위한 확인 (3초마다)
    private let wakeTick = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    private let quickCommands = ["오늘 일정", "내일 일정", "회의 시작", "메모", "지금 몇 시야"]
    /// 확인 질문 중에는 "네" / "아니요" 버튼을 보여준다 (키보드 없이도 답할 수 있게)
    private var chips: [String] { pendingSchedule != nil ? ["네", "아니요"] : quickCommands }

    private var today: [Schedule] { model.items(on: Date()) }
    private var next: Schedule? { today.first { !$0.done && $0.startAt >= Date() } }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                ScreenHeader(title: model.userName.isEmpty ? "말비서" : "\(model.userName)님",
                             subtitle: "\(Fmt.date.string(from: Date())) · \(Fmt.greeting())")
                todayCard.padding(.horizontal, 16)
            }
            .frame(maxWidth: 900)

            // 말풍선
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(model.chat) { msg in
                            Bubble(message: msg).id(msg.id)
                                .onTapGesture { if !msg.fromUser { replay(msg.text) } } // 비서 말풍선을 누르면 다시 읽어준다
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .frame(maxWidth: 900)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: model.chat.count) { _ in
                    if let last = model.chat.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }

            // 빠른 명령
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(chips, id: \.self) { cmd in
                        Button { send(cmd) } label: {
                            Text(cmd)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(Color.cardBackground)
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(Color.cardBorder, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            .frame(maxWidth: 900)
            .padding(.bottom, 8)

            if wake.mode == .command {
                Text("말비서 듣는 중… \(wake.heard)")
                    .font(.footnote.weight(.semibold)).foregroundColor(.brand)
                    .frame(maxWidth: 900, alignment: .leading)
                    .padding(.horizontal, 16).padding(.bottom, 6)
            } else if wake.mode == .waiting && !speech.listening {
                HStack(spacing: 6) {
                    Image(systemName: "ear")
                    Text("\"말비서\"라고 불러 보세요")
                }
                .font(.footnote).foregroundColor(.subText)
                .frame(maxWidth: 900, alignment: .leading)
                .padding(.horizontal, 16).padding(.bottom, 6)
            }
            if let e = wake.errorMessage, wakeOn {
                Text(e).font(.footnote).foregroundColor(.red)
                    .frame(maxWidth: 900, alignment: .leading)
                    .padding(.horizontal, 16).padding(.bottom, 6)
            }
            if speech.listening || !speech.partial.isEmpty {
                Text("듣는 중… \(speech.partial)")
                    .font(.footnote).foregroundColor(.brand)
                    .frame(maxWidth: 900, alignment: .leading)
                    .padding(.horizontal, 16).padding(.bottom, 6)
            }
            if let e = speech.errorMessage {
                Text(e).font(.footnote).foregroundColor(.red)
                    .frame(maxWidth: 900, alignment: .leading)
                    .padding(.horizontal, 16).padding(.bottom, 6)
            }

            // 입력창
            HStack(spacing: 8) {
                TextField("말비서에게 부탁하기", text: $input)
                    .onSubmit { send(input) }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(Color.cardBackground)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Color.cardBorder, lineWidth: 1))
                Button {
                    if !input.trimmingCharacters(in: .whitespaces).isEmpty { send(input) }
                    else if speech.listening { speech.stop() }
                    else {
                        Speaker.shared.stop()
                        wake.stop()   // 마이크는 하나라서 호출 듣기를 잠시 멈춘다
                        manualMic = true
                        Task {
                            await speech.start(continuous: false)
                            if !speech.listening { manualMic = false }
                        }
                    }
                } label: {
                    Image(systemName: !input.trimmingCharacters(in: .whitespaces).isEmpty ? "arrow.up"
                          : (speech.listening ? "stop.fill" : "mic.fill"))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 46, height: 46)
                        .background(Color.brand)
                        .clipShape(Circle())
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
            .frame(maxWidth: 900)
        }
        .frame(maxWidth: .infinity)
        .background(Color.appBackground.ignoresSafeArea())
        .onAppear {
            speech.onFinal = { text in send(text, byVoice: true) }
            // "… 저장"으로 끝나면 바로 보내고, 일정이면 확인 없이 저장한다
            speech.onSaveWord = { text in
                if text.isEmpty { send("저장", byVoice: true) }   // 확인 질문에 "저장" = 네
                else { send(text, byVoice: true, autoSave: true) }
            }
            wake.onWake = { haptic() }
            wake.callName = callName
            wake.onCommand = { text, autoSave in
                if text.isEmpty { resumeWake(); return }
                send(text, byVoice: true, autoSave: autoSave)
            }
            if model.chat.isEmpty {
                model.chat.append(ChatMessage(text: greetingText(), fromUser: false))
            }
            resumeWake()
        }
        .onDisappear { wake.stop(); setScreenAwake(false) }
        // 호출 듣기는 비서 탭이 보이고 앱이 화면에 있을 때만
        .onChange(of: wakeOn) { on in if on { resumeWake() } else { wake.stop() } }
        .onChange(of: tab) { t in if t == .assistant { resumeWake() } else { wake.stop() } }
        .onChange(of: scenePhase) { p in if p == .active { resumeWake() } else { wake.stop() } }
        .onChange(of: wake.mode) { m in setScreenAwake(m != .off) }
        .onChange(of: speech.listening) { on in
            // 마이크 버튼으로 말한 뒤 아무것도 못 알아들었으면 호출 듣기로 돌아간다
            if !on { Task { try? await Task.sleep(nanoseconds: 2_200_000_000); manualMic = false; resumeWake() } }
        }
        .onReceive(wakeTick) { _ in resumeWake() }
        .onChange(of: model.userName) { _ in
            wake.callName = callName
            // 이름이 늦게 들어오면 대화가 없는 인사말만 새 이름으로 바꾼다 (안드로이드와 같은 동작)
            if model.chat.count == 1, model.chat.first?.fromUser == false {
                model.chat = [ChatMessage(text: greetingText(), fromUser: false)]
            }
        }
    }

    // 안드로이드와 같은 오늘 일정 카드
    private var todayCard: some View {
        Button { tab = .schedule } label: {
            HStack(spacing: 12) {
                IconTile(systemName: "calendar", tint: .white, background: .brand)
                VStack(alignment: .leading, spacing: 2) {
                    Text(today.isEmpty ? "오늘은 일정이 없어요"
                         : "오늘 일정 \(today.count)개 · 완료 \(today.filter { $0.done }.count)개")
                        .font(.subheadline.weight(.semibold)).foregroundColor(.onBrandContainer)
                    Text(next.map { "다음 · \(Fmt.time.string(from: $0.startAt)) \($0.title)" } ?? "여유로운 하루 보내세요")
                        .font(.subheadline).foregroundColor(.onBrandContainer.opacity(0.8)).lineLimit(1)
                }
                Spacer()
            }
            .card(.brandContainer)
        }
        .buttonStyle(.plain)
    }

    /// 호출 대답에 쓸 이름 (이메일·"회원"처럼 이름이 아닌 값은 빼고)
    private var callName: String {
        let n = model.userName.trimmingCharacters(in: .whitespaces)
        return (n.isEmpty || n == "회원" || n.contains("@")) ? "" : n
    }

    private func greetingText() -> String {
        let tail = "무엇을 도와드릴까요? 마이크를 누르고 편하게 말씀해 주세요."
        let n = model.userName
        return (n.isEmpty || n == "회원" || n.contains("@")) ? tail : "\(n)님, \(tail)"
    }

    /// byVoice: 마이크로 말한 명령인지. 설정에 따라 답변을 소리로 읽어준다
    /// autoSave: 마침말 "저장"으로 끝난 말. 일정 추가면 확인 없이 바로 저장한다
    private func send(_ raw: String, byVoice: Bool = false, autoSave: Bool = false) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        input = ""
        model.chat.append(ChatMessage(text: text, fromUser: true))
        busy = true
        Task {
            saveIntent = autoSave
            var reply = await handle(text)
            saveIntent = false
            if autoSave, let p = pendingSchedule {
                pendingSchedule = nil
                reply = await saveAndReply(p)
            }
            model.chat.append(ChatMessage(text: reply, fromUser: false))
            busy = false
            // 비서가 되물었으면(“추가할까요?”, “무엇을 메모할까요?”) 다음 대답은 "말비서" 없이 듣는다
            let followUp = byVoice && (pendingSchedule != nil || askingTitleFor != nil || awaitingMemo)
            if speakReplies && (byVoice || speakTyped) {
                wake.stop()
                Speaker.shared.speak(reply) { resumeWake(followUp: followUp) }   // 다 읽고 나서 다시 듣는다
            } else {
                resumeWake(followUp: followUp)
            }
        }
    }

    // MARK: 메모

    private static let memoFiller = "^(?:\\s*(?:저장|해\\s*줘|해|좀|남겨\\s*줘|해\\s*두기|하기)(?=$|[\\s,:.])[\\s,:.]*)+"
    private static let memoSuffix = "^(.+?)\\s*(?:이?라고\\s*)?메모(?:\\s*(?:좀|해\\s*줘|해|저장|남겨\\s*줘|해\\s*둬|하기))*\\s*[.!]?$"

    /// 메모 명령이면 내용(없으면 ""), 아니면 nil
    private func memoContent(_ cmd: String) -> String? {
        let t = cmd.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("메모") {
            var c = String(t.dropFirst(2)).trimmingCharacters(in: CharacterSet(charactersIn: " :,"))
            c = c.replacingOccurrences(of: Self.memoFiller, with: "", options: .regularExpression)
            return c.trimmingCharacters(in: CharacterSet(charactersIn: " :,."))
        }
        if let re = try? NSRegularExpression(pattern: Self.memoSuffix),
           let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
           let r = Range(m.range(at: 1), in: t) {
            return String(t[r]).trimmingCharacters(in: CharacterSet(charactersIn: " ,."))
        }
        return nil
    }

    struct MemoQuery { var keyword: String; var lastOnly: Bool; var todayOnly: Bool }

    /// 끝이 묻는 말이면 메모 조회 ("… 저장"으로 끝난 말은 조회가 아님)
    private static let memoAsk = "\\s*(알려\\s*줘|알려\\s*줄래|알려\\s*주세요|알려|보여\\s*줘|보여\\s*주세요|보여|읽어\\s*줘|읽어\\s*주세요|읽어|말해\\s*줘|들려\\s*줘|뭐\\s*였지|뭐\\s*였어|뭐\\s*야|뭐가\\s*있어|뭐\\s*있어|뭐|있어|있나|있니|확인\\s*해\\s*줘|확인해|확인|몇\\s*개야|몇\\s*개\\s*있어|몇\\s*개|찾아\\s*줘|찾아|검색\\s*해\\s*줘|검색)\\s*[?.!~]*\\s*$"
    /// 조회 문장에서 빼는 말 (남은 말이 있으면 그 말로 찾는다)
    private static let memoNoise: Set<String> = ["메모", "메모들", "메모장", "내용", "목록", "전부", "다", "모두", "좀", "최근", "최근에", "요즘",
        "마지막", "마지막으로", "지금까지", "저장한", "저장된", "저장했던", "쓴", "적은", "남긴", "내가", "어떤", "무슨", "뭐",
        "들어간", "있는", "관련", "관련된", "했던", "오늘", "오늘의", "가장", "제일", "한", "그", "거", "것", "는지", "인지", "다시"]
    private static let particles = ["에서", "중에", "에는", "이랑", "랑", "을", "를", "은", "는", "이", "가", "에", "의", "도", "만", "들"]

    private func memoQuery(_ cmd: String) -> MemoQuery? {
        let t = cmd.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.contains("메모"), let r = t.range(of: Self.memoAsk, options: .regularExpression) else { return nil }
        var q = MemoQuery(keyword: "", lastOnly: false, todayOnly: false)
        var keep: [String] = []
        for raw in t[..<r.lowerBound].split(separator: " ").map(String.init) {
            var w = raw.trimmingCharacters(in: CharacterSet(charactersIn: ",.?!\"'"))
            if w.contains("마지막") || w.hasPrefix("가장") { q.lastOnly = true }
            if w.hasPrefix("오늘") { q.todayOnly = true }
            if Self.memoNoise.contains(w) { continue }
            // 조사 떼기: "우유가" → "우유", "메모에서" → "메모"
            for p in Self.particles where w.hasSuffix(p) {
                let base = String(w.dropLast(p.count))
                // "포도", "회의"처럼 원래 그렇게 끝나는 짧은 낱말은 그대로 둔다
                if Self.memoNoise.contains(base) || base.hasPrefix("메모") || base.count >= 2 { w = base; break }
            }
            if w.isEmpty || Self.memoNoise.contains(w) || w.hasPrefix("메모") { continue }
            keep.append(w)
        }
        q.keyword = keep.joined(separator: " ")
        return q
    }

    private func answerMemos(_ q: MemoQuery) -> String {
        var list = model.memos
        if q.todayOnly { list = list.filter { Calendar.current.isDateInToday($0.createdAt) } }
        if !q.keyword.isEmpty {
            let k = q.keyword.replacingOccurrences(of: " ", with: "")
            list = list.filter { $0.text.replacingOccurrences(of: " ", with: "").localizedCaseInsensitiveContains(k) }
        }
        let scope = q.todayOnly ? "오늘 " : ""
        if list.isEmpty {
            return q.keyword.isEmpty ? "\(scope)저장된 메모가 없어요." : "\"\(q.keyword)\"이(가) 들어간 \(scope)메모가 없어요."
        }
        if q.lastOnly, let m = list.first {
            return "가장 최근 메모예요. (\(Fmt.date.string(from: m.createdAt)))\n\(m.text)"
        }
        let shown = list.prefix(5)
        var t = q.keyword.isEmpty ? "\(scope)메모가 \(list.count)개 있어요." : "\"\(q.keyword)\" 메모가 \(list.count)개 있어요."
        if list.count > shown.count { t += " 최근 \(shown.count)개를 알려 드릴게요." }
        for m in shown { t += "\n• \(m.text) (\(Fmt.date.string(from: m.createdAt)))" }
        return t
    }

    private func saveMemo(_ raw: String) async -> String {
        let content = raw.trimmingCharacters(in: CharacterSet(charactersIn: " ,."))
        guard !content.isEmpty else { return "메모할 내용을 듣지 못했어요." }
        return await model.addMemo(content) ? "메모했어요: \"\(content)\"" : "메모를 저장하지 못했어요. 잠시 후 다시 시도해 주세요."
    }

    // MARK: "말비서" 호출

    /// 조건이 맞으면 호출 듣기를 (다시) 시작한다
    private func resumeWake(followUp: Bool = false) {
        guard wakeOn, tab == .assistant, scenePhase == .active, !busy, !manualMic,
              !speech.listening, !Speaker.shared.isSpeaking, !wake.isActive else { return }
        Task { await wake.start(followUp: followUp) }
    }

    private func replay(_ text: String) {
        wake.stop()
        Speaker.shared.speak(text) { resumeWake() }
    }

    private func haptic() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// 호출을 기다리는 동안 화면이 꺼지지 않게 한다 (꺼지면 마이크를 쓸 수 없다)
    private func setScreenAwake(_ on: Bool) {
        UIApplication.shared.isIdleTimerDisabled = on
    }

    // MARK: 일정 추가 대화 (안드로이드 CommandHandler 와 같은 흐름)

    private static let yes = "^\\s*(네|넵|예|응|어|그래|좋아|맞아|오케이|ok|okay|저장|추가|확인|ㅇㅇ|ㅇㅋ)(?=$|\\s|[.!~,]|요|해|야|지)"
    private static let no = "^\\s*(아니|아뇨|노|취소|됐어|안\\s*해|하지\\s*마|ㄴㄴ)(?=$|\\s|[.!~,]|요|야|오|해)"

    private func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private func describe(_ d: Date) -> String { "\(Fmt.date.string(from: d)) \(Fmt.time.string(from: d))" }

    private func startAdd(_ r: ScheduleParser.Result) -> String {
        if !r.hasWhen && r.title == nil {
            tab = .schedule
            model.openNewSchedule = true
            return "일정 추가 화면을 열게요. 제목과 시간을 정해 주세요.\n말로 하려면: \"내일 오후 3시 치과 일정 추가\""
        }
        guard r.hasWhen else {
            let t = r.title ?? "일정"
            return "\"\(t)\" 일정을 언제로 할까요?\n예: \"내일 오후 3시 \(t) 일정 추가\""
        }
        // 날짜만 있으면 오전 9시, 시간만 있으면 오늘(이미 지났으면 내일)
        let cal = Calendar.current
        let now = Date()
        let guessed = r.hour == nil
        var day = r.day ?? cal.startOfDay(for: now)
        var at = cal.date(bySettingHour: r.hour ?? 9, minute: r.minute ?? 0, second: 0, of: day) ?? day
        if r.day == nil && at <= now {
            day = cal.date(byAdding: .day, value: 1, to: day) ?? day
            at = cal.date(bySettingHour: r.hour ?? 9, minute: r.minute ?? 0, second: 0, of: day) ?? day
        }
        guard let title = r.title else {
            askingTitleFor = at
            return "\(describe(at))에 무슨 일정인가요?"
        }
        return confirm(Schedule(id: FirebaseREST.newId(), title: title, note: "", startAt: at, remindBeforeMin: 10, done: false),
                       guessed: guessed)
    }

    private func confirm(_ s: Schedule, guessed: Bool) -> String {
        pendingSchedule = s
        var t = "\(describe(s.startAt)), \"\(s.title)\""
        if guessed { t += "\n(시간을 말씀하지 않아 오전 9시로 정했어요)" }
        if s.startAt <= Date() { t += "\n(이미 지난 시간이에요)" }
        return t + "\n이대로 일정에 추가할까요? \"네\" 또는 \"아니요\"로 답해 주세요."
    }

    private func saveAndReply(_ s: Schedule) async -> String {
        guard await model.saveSchedule(s) else { return "일정을 저장하지 못했어요. 잠시 후 다시 시도해 주세요." }
        var t = "일정에 추가했어요. \(Reminders.label(s.remindBeforeMin)) 알림을 보내 드릴게요."
        if Reminders.dayBeforeEnabled && !Calendar.current.isDateInToday(s.startAt) { t += " 전날 아침 8시에도 알려 드려요." }
        return t + "\n일정 화면에서 수정하거나 카카오톡으로 공유할 수 있어요."
    }

    private func handle(_ cmd: String) async -> String {
        // ── 일정 추가 대화 이어가기 ──
        if let at = askingTitleFor {
            askingTitleFor = nil
            if matches(cmd, Self.no) { return "일정 추가를 취소했어요." }
            let title = cmd.trimmingCharacters(in: CharacterSet(charactersIn: " .!?"))
            return confirm(Schedule(id: FirebaseREST.newId(), title: title.isEmpty ? "일정" : title, note: "",
                                    startAt: at, remindBeforeMin: 10, done: false), guessed: false)
        }
        if awaitingMemo {
            awaitingMemo = false
            if matches(cmd, Self.no) { return "메모를 취소했어요." }
            // "무엇을 메모할까요?" 다음에 "메모 내용 알려줘"처럼 물으면 저장하지 않고 답한다
            if !saveIntent, let q = memoQuery(cmd) { return answerMemos(q) }
            return await saveMemo(cmd)
        }
        if let p = pendingSchedule {
            pendingSchedule = nil
            if cmd.count <= 15 && matches(cmd, Self.yes) { return await saveAndReply(p) }
            if cmd.count <= 15 && matches(cmd, Self.no) { return "일정 추가를 취소했어요." }
            // 그 밖의 말은 새 명령으로 처리
        }

        // 메모 묻기: "메모 내용 알려줘", "최근 메모 읽어줘", "우유 들어간 메모 찾아줘"
        if !saveIntent, let q = memoQuery(cmd) { return answerMemos(q) }

        // 메모: "메모 우유 사기" / "우유 사기 메모해 줘" → 바로 저장, "메모" → 무엇을 메모할지 묻기
        if let content = memoContent(cmd) {
            if content == "화면" || content == "목록" || content == "보여 줘" || content == "보여줘" {
                tab = .memos
                return "메모 화면으로 이동할게요."
            }
            if content.isEmpty {
                awaitingMemo = true
                return "무엇을 메모할까요? 말씀해 주세요."
            }
            return await saveMemo(content)
        }

        // ── 일정 추가: "내일 오후 3시 치과 일정 추가" (메모 다음, "회의 일정 추가"를 위해 회의보다 먼저) ──
        if let r = ScheduleParser.parseAddRequest(cmd) { return startAdd(r) }

        if cmd.contains("회의") {
            tab = .meetings
            if cmd.contains("시작") || cmd.contains("녹음") || cmd.contains("기록") {
                model.openRecorder = true
                return "회의 기록을 시작할게요."
            }
            return "회의록 목록으로 이동할게요."
        }

        if cmd.contains("일정") || cmd.contains("스케줄") {
            let day: Date?
            if cmd.contains("오늘") { day = Date() }
            else if cmd.contains("내일") { day = Calendar.current.date(byAdding: .day, value: 1, to: Date()) }
            else { day = nil }
            guard let day else {
                tab = .schedule
                return "일정 화면으로 이동할게요."
            }
            let label = Calendar.current.isDateInToday(day) ? "오늘" : "내일"
            let list = model.items(on: day)
            if list.isEmpty { return "\(label) 일정은 없어요." }
            return "\(label) 일정 \(list.count)개:\n" + list.map {
                "• \(Fmt.time.string(from: $0.startAt)) \($0.title)" + ($0.done ? " (완료)" : "")
            }.joined(separator: "\n")
        }

        if cmd.contains("안녕") { return "안녕하세요! 무엇을 도와드릴까요?" }

        if cmd.contains("시간") || cmd.contains("몇 시") {
            return "현재 시간은 \(Fmt.clock.string(from: Date())) 입니다."
        }

        if cmd.contains("날짜") || cmd.contains("며칠") || cmd.contains("무슨 요일") {
            return "오늘은 \(Fmt.fullDate.string(from: Date())) 입니다."
        }

        return "잘 못 알아들었어요. 다시 말씀해 주세요.\n예: \"메모 우유 사기\", \"내일 3시 치과 일정 추가\", \"오늘 일정\""
    }
}

/// 말풍선: 사용자는 오른쪽 보라색, 비서는 왼쪽 카드 + "말" 아이콘
struct Bubble: View {
    let message: ChatMessage

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.fromUser {
                Spacer(minLength: 60)
                Text(message.text)
                    .foregroundColor(.white)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color.brand)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                Text("말")
                    .font(.caption.bold())
                    .foregroundColor(.white)
                    .frame(width: 28, height: 28)
                    .background(Color.brand)
                    .clipShape(Circle())
                Text(message.text)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.cardBorder, lineWidth: 1))
                    .textSelection(.enabled)
                Spacer(minLength: 60)
            }
        }
    }
}
