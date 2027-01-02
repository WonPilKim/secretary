import SwiftUI
import UIKit
import Combine

struct ChatMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let fromUser: Bool
    /// Apple Intelligence 가 답했는지 (말풍선에 ✨ AI 표시)
    var ai = false
    /// AI 가 한 일 (카드로 보여 주고 되돌릴 수 있게)
    var actions: [AIDone] = []
}

/// 비서 탭: 안드로이드와 같은 대화 화면
/// 머리글 → 오늘 일정 카드 → 말풍선 → 빠른 명령 → 입력창
struct AssistantView: View {
    @EnvironmentObject var model: AppModel
    @Binding var tab: AppTab
    @State private var input = ""
    /// 입력창 키보드: 대화 내용을 누르거나 위로 밀면 내린다
    @FocusState private var inputFocused: Bool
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
    /// 말로 지우기: 몇 번째를 지울지 고르는 중 / 지울지 확인하는 중
    @State private var pendingDelete: DeleteTarget?
    /// 이번 답을 AI 가 했는지, AI 가 한 일
    @State private var aiUsed = false
    @State private var aiActions: [AIDone] = []
    /// AI 가 되물었으면 다음 말도 AI 가 먼저 듣는다
    @State private var aiFollowUp = false
    /// 혹시 다시 켜지지 못한 경우를 위한 확인 (3초마다)
    private let wakeTick = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    private let quickCommands = ["오늘 일정", "내일 일정", "회의 시작", "메모", "목표 어때", "지금 몇 시야"]
    /// 확인 질문 중에는 "네" / "아니요" 버튼을 보여준다 (키보드 없이도 답할 수 있게)
    private var chips: [String] {
        if let d = pendingDelete {
            return d.choosing ? (1...min(d.ids.count, 6)).map { "\($0)번" } + ["전체", "취소"] : ["네", "아니요"]
        }
        return pendingSchedule != nil ? ["네", "아니요"] : quickCommands
    }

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
                .scrollDismissesKeyboard(.interactively)
                // 대화 내용을 누르면 키보드를 내린다 (말풍선 다시 읽기와 함께 동작)
                .simultaneousGesture(TapGesture().onEnded { inputFocused = false })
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
                Text(wake.isFollowUp && wake.heard.isEmpty ? "대답을 듣고 있어요… (말비서 없이 말씀하세요)" : "말비서 듣는 중… \(wake.heard)")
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
                    .focused($inputFocused)
                    .onSubmit { send(input) }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(Color.cardBackground)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Color.cardBorder, lineWidth: 1))
                Button {
                    if !input.trimmingCharacters(in: .whitespaces).isEmpty { send(input) }
                    else if speech.listening { speech.stop() }
                    else {
                        inputFocused = false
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
                .accessibilityLabel(!input.trimmingCharacters(in: .whitespaces).isEmpty ? "보내기"
                                    : (speech.listening ? "그만 듣기" : "말로 부탁하기"))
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
            aiUsed = false
            aiActions = []
            var reply = await handle(text)
            saveIntent = false
            if autoSave, let p = pendingSchedule {
                pendingSchedule = nil
                reply = await saveAndReply(p)
            }
            model.chat.append(ChatMessage(text: reply, fromUser: false, ai: aiUsed, actions: aiActions))
            busy = false
            // 비서가 되물었으면(“추가할까요?”, “무엇을 메모할까요?”) 다음 대답은 "말비서" 없이 듣는다
            let followUp = byVoice && (pendingSchedule != nil || askingTitleFor != nil || awaitingMemo || pendingDelete != nil || aiFollowUp)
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

    // MARK: 메모 알림

    private func saveRemind(_ r: MemoRemindParser.Result) async -> String {
        guard let at = r.at else {
            return "언제 알려 드릴까요?\n예: \"내일 아침 7시에 \(r.content) 알려줘\", \"30분 뒤에 알려줘\""
        }
        if at <= Date() { return "\(describe(at))은 이미 지난 시간이에요. 다시 말씀해 주세요." }
        guard await model.addMemo(r.content, remindAt: at) else { return "메모를 저장하지 못했어요. 잠시 후 다시 시도해 주세요." }
        let guess = r.timeGuessed ? "\n(시간을 말씀하지 않아 오전 9시로 정했어요)" : ""
        return "\"\(r.content)\" 메모를 저장했어요. \(Reminders.memoLabel(at))에 알려 드릴게요.\(guess)"
    }

    private func meetingTodos() async -> String {
        guard var m = model.meetings.max(by: { $0.createdAt < $1.createdAt }) else {
            return "아직 회의록이 없어요. \"회의 시작\"이라고 말하면 기록을 시작해요."
        }
        if m.actions == nil {
            await model.findMeetingActions(m)
            m = model.meetings.first { $0.id == m.id } ?? m
        }
        let shown = (m.actions ?? []).filter { $0.status != "removed" }
        let name = m.title.isEmpty ? "최근 회의" : m.title
        if shown.isEmpty { return "\"\(name)\"에서 할 일이나 다음 일정을 찾지 못했어요." }
        let lines = shown.map { a in
            "• \(a.title)" + (a.at.map { " (\(Reminders.memoLabel($0)))" } ?? "") + (a.status == "added" ? " ✓" : "")
        }.joined(separator: "\n")
        let left = shown.filter { $0.status != "added" }.count
        let tail = left > 0 ? "\n회의록 탭의 \"\(name)\"에서 버튼 한 번으로 일정·알림·메모에 넣을 수 있어요." : "\n모두 추가했어요."
        return "\"\(name)\"에서 할 일 \(shown.count)개를 찾았어요.\n\(lines)\(tail)"
    }

    private func listMemoReminders() -> String {
        let now = Date()
        let list = model.memos.filter { ($0.remindAt ?? .distantPast) > now }
            .sorted { ($0.remindAt ?? now) < ($1.remindAt ?? now) }
        if list.isEmpty { return "남은 메모 알림이 없어요.\n\"내일 아침 7시에 우산 챙기라고 알려줘\"처럼 말해 보세요." }
        return "메모 알림 \(list.count)개가 남았어요.\n" + list.prefix(5).map {
            "• \(Reminders.memoTexts($0.text).0) (\(Reminders.memoLabel($0.remindAt ?? now)))"
        }.joined(separator: "\n")
    }

    // MARK: 말로 지우기 (일정은 그날 일정, 메모는 등록일 기준)

    struct DeleteTarget {
        enum Kind { case schedule, memo }
        let kind: Kind
        let ids: [String]
        let labels: [String]
        let when: String
        var choosing: Bool   // true: 몇 번째를 지울지 고르는 중, false: 네/아니요 확인
    }

    private static let deleteWords = "(삭제|지워|지우|없애|빼\\s*줘|취소\\s*해)"
    private static let allWords = "(전체|전부|모두|몽땅|^\\s*다(?=$|\\s|[.!요])|다\\s*(지워|지우|삭제))"
    private static let deleteNoise: Set<String> = ["삭제", "삭제해", "삭제해줘", "삭제하기", "지워", "지워줘", "지우기", "지워요", "없애", "없애줘",
        "빼줘", "취소", "취소해", "취소해줘", "해줘", "줘", "좀", "일정", "스케줄", "약속", "메모", "전체", "전부", "모두", "다", "마지막",
        "방금", "어제", "그제", "그저께", "등록한", "저장한", "쓴", "적은", "거", "것", "있는", "들어간", "관련", "관련된"]
    private static let ordinal = "(\\d{1,2}|첫|한|하나|두|둘|세|셋|네|넷|다섯|여섯|일곱|여덟|아홉|열|일|이|삼|사|오|육|칠|팔|구|십)\\s*(?:번\\s*째|번째|번|째)"
    private static let ordMap: [String: Int] = ["첫": 1, "한": 1, "하나": 1, "일": 1, "두": 2, "둘": 2, "이": 2, "세": 3, "셋": 3, "삼": 3,
        "네": 4, "넷": 4, "사": 4, "다섯": 5, "오": 5, "여섯": 6, "육": 6, "일곱": 7, "칠": 7, "여덟": 8, "팔": 8, "아홉": 9, "구": 9,
        "열": 10, "십": 10]

    private func startDelete(_ cmd: String) -> String? {
        guard matches(cmd, Self.deleteWords) else { return nil }
        let isMemo = cmd.contains("메모")
        let isSchedule = ["일정", "스케줄", "약속", "미팅", "예약"].contains { cmd.contains($0) }
        guard isMemo || isSchedule else { return nil }
        let all = matches(cmd, Self.allWords)
        let r = ScheduleParser.parse(cmd)
        let kw = deleteKeyword(r.title ?? "")
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())

        if isMemo {
            // 메모는 등록한 날짜 기준. 날짜도 찾을 말도 없으면 오늘 등록한 메모
            var day = memoDay(cmd, parsed: r.day)
            let last = cmd.contains("마지막") || cmd.contains("방금")
            if day == nil && kw.isEmpty && !last { day = today }
            var list = model.memos
            if let day { list = list.filter { cal.isDate($0.createdAt, inSameDayAs: day) } }
            if !kw.isEmpty { list = list.filter { textHas($0.text, kw) } }
            list = last ? Array(list.prefix(1)) : list.sorted { $0.createdAt < $1.createdAt }
            let when = day.map { Fmt.date.string(from: $0) } ?? ""
            let labels = list.map { m -> String in
                let text = m.text.count > 30 ? String(m.text.prefix(30)) + "…" : m.text
                let at = day == nil ? "\(Fmt.date.string(from: m.createdAt)) \(Fmt.time.string(from: m.createdAt))" : Fmt.time.string(from: m.createdAt)
                return "\"\(text)\" (\(at))"
            }
            return offerDelete(.memo, ids: list.map { $0.id }, labels: labels, when: when, all: all)
        }

        // 일정: 말한 날(없으면 오늘)의 일정. 시간·제목을 말하면 그것만
        let day = r.day ?? today
        var list = model.items(on: day).sorted { $0.startAt < $1.startAt }
        if let h = r.hour {
            list = list.filter {
                cal.component(.hour, from: $0.startAt) == h && (r.minute == nil || cal.component(.minute, from: $0.startAt) == r.minute)
            }
        }
        var when = Fmt.date.string(from: day)
        if !kw.isEmpty {
            list = list.filter { textHas($0.title, kw) }
            // 날짜를 안 말했으면 앞으로의 일정에서 찾는다 ("치과 일정 취소해 줘")
            if list.isEmpty && r.day == nil {
                list = model.schedules.filter { $0.startAt >= today && textHas($0.title, kw) }.sorted { $0.startAt < $1.startAt }
                when = ""
            }
        }
        let labels = list.map { s in
            (when.isEmpty ? "\(Fmt.date.string(from: s.startAt)) " : "") + "\(Fmt.time.string(from: s.startAt)) \(s.title)"
        }
        return offerDelete(.schedule, ids: list.map { $0.id }, labels: labels, when: when, all: all)
    }

    private func offerDelete(_ kind: DeleteTarget.Kind, ids: [String], labels: [String], when: String, all: Bool) -> String {
        let noun = kind == .memo ? "메모" : "일정"
        let subj = kind == .memo ? "메모가" : "일정이"
        let obj = kind == .memo ? "메모를" : "일정을"
        let head = when.isEmpty ? "" : "\(when) "
        guard !ids.isEmpty else {
            return when.isEmpty ? "지울 \(noun)를 찾지 못했어요." : "\(when)에는 지울 \(subj) 없어요."
        }
        if ids.count == 1 {
            pendingDelete = DeleteTarget(kind: kind, ids: ids, labels: labels, when: when, choosing: false)
            return "\(head)\(labels[0]) \(obj) 지울까요?"
        }
        if all {
            pendingDelete = DeleteTarget(kind: kind, ids: ids, labels: labels, when: when, choosing: false)
            return "\(head)\(noun) \(ids.count)개를 모두 지울까요?"
        }
        pendingDelete = DeleteTarget(kind: kind, ids: ids, labels: labels, when: when, choosing: true)
        var t = "\(head)\(subj) \(ids.count)개 있어요."
        for (i, l) in labels.enumerated() { t += "\n\(i + 1). \(l)" }
        return t + "\n몇 번째를 지울까요? 다 지우려면 \"전체\"라고 말씀해 주세요."
    }

    private func doDelete(_ d: DeleteTarget, _ idx: [Int]) async -> String {
        let ids = idx.map { d.ids[$0] }
        for id in ids {
            switch d.kind {
            case .schedule: if let s = model.schedules.first(where: { $0.id == id }) { await model.deleteSchedule(s) }
            case .memo: if let m = model.memos.first(where: { $0.id == id }) { await model.deleteMemo(m) }
            }
        }
        let left = ids.filter { id in d.kind == .memo ? model.memos.contains { $0.id == id } : model.schedules.contains { $0.id == id } }
        let noun = d.kind == .memo ? "메모" : "일정"
        if !left.isEmpty { return "\(noun) \(left.count)개를 지우지 못했어요. 잠시 후 다시 시도해 주세요." }
        if ids.count == 1 { return "\(d.labels[idx[0]]) \(d.kind == .memo ? "메모를" : "일정을") 지웠어요." }
        return "\(noun) \(ids.count)개를 지웠어요."
    }

    /// 메모 등록일: "어제", "그저께", "12월 3일", "월요일"(지난) — 말하지 않으면 nil
    private func memoDay(_ cmd: String, parsed: Date?) -> Date? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        if cmd.contains("그저께") || cmd.contains("그제") { return cal.date(byAdding: .day, value: -2, to: today) }
        if cmd.contains("어제") { return cal.date(byAdding: .day, value: -1, to: today) }
        guard var d = parsed else { return nil }
        if d > today {   // 메모는 지난 날짜로 본다
            if cmd.contains("요일") { d = cal.date(byAdding: .day, value: -7, to: d) ?? d }
            else if cmd.contains("월") { d = cal.date(byAdding: .year, value: -1, to: d) ?? d }
            else { d = cal.date(byAdding: .month, value: -1, to: d) ?? d }
        }
        return d
    }

    /// 지울 대상을 찾을 말 ("치과 일정 지워줘" → "치과")
    private func deleteKeyword(_ raw: String) -> String {
        var keep: [String] = []
        for part in raw.split(separator: " ").map(String.init) {
            var w = part.trimmingCharacters(in: CharacterSet(charactersIn: ",.?!\"'"))
            if Self.deleteNoise.contains(w) { continue }
            for p in Self.particles where w.hasSuffix(p) {
                let base = String(w.dropLast(p.count))
                if Self.deleteNoise.contains(base) || base.count >= 2 { w = base; break }
            }
            if w.isEmpty || Self.deleteNoise.contains(w) || matches(w, Self.deleteWords) { continue }
            keep.append(w)
        }
        return keep.joined(separator: " ")
    }

    private func textHas(_ text: String, _ kw: String) -> Bool {
        text.replacingOccurrences(of: " ", with: "").localizedCaseInsensitiveContains(kw.replacingOccurrences(of: " ", with: ""))
    }

    /// "2번", "두 번째", "1번 3번" → [2], [1, 3]
    private func pickNumbers(_ text: String) -> [Int] {
        var out: [Int] = []
        func add(_ n: Int) { if !out.contains(n) { out.append(n) } }
        if let re = try? NSRegularExpression(pattern: Self.ordinal) {
            for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let r = Range(m.range(at: 1), in: text) {
                    let w = String(text[r])
                    if let n = Int(w) ?? Self.ordMap[w] { add(n) }
                }
            }
        }
        if out.isEmpty, let re = try? NSRegularExpression(pattern: "\\d{1,2}") {
            for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let r = Range(m.range, in: text), let n = Int(text[r]) { add(n) }
            }
        }
        if out.isEmpty {
            let w = text.trimmingCharacters(in: CharacterSet(charactersIn: " .!?요"))
            if let n = ["하나": 1, "둘": 2, "셋": 3, "넷": 4, "다섯": 5][w] { add(n) }
        }
        return out
    }

    // MARK: 목표 (안드로이드 CommandHandler.goalCommand 와 같은 규칙)

    private static let goalAdd = "(추가|만들|새로|세우|설정)"
    private static let goalAsk = "(어때|어떻게|알려|보여|얼마|진행|현황|상황|확인|몇)"
    private static let doneWord = "(했어|했다|했음|했습니다|했어요|완료|성공|지켰|끝냈|끝났|달성|체크|했지|함$|다녀왔|갔다\\s*왔)"
    private static let notDone = "(안\\s*했|못\\s*했|실패|안\\s*지켰|못\\s*지켰)"
    private static let moneyWord = "(저축|저금|모았|모음|모아|입금|넣었|적금|벌었|아꼈)"
    private static let weightWord = "(kg|키로|킬로|체중|몸무게)"
    private static let withdrawWord = "(뺐|뺌|빼서|빼 ?썼|출금|인출|꺼냈|꺼내|찾아 ?썼|지출|썼|쓴|사용했|결제|샀|냈|나갔|소비)"

    /// "병원비로 3만 원 뺐어" 에서 "병원비"
    private static func entryNote(_ cmd: String) -> String {
        guard let re = try? NSRegularExpression(pattern: "^\\s*(?:오늘\\s*)?([^\\d\\s]{1,15}?)(?:으로|로)\\s+\\d"),
              let m = re.firstMatch(in: cmd, range: NSRange(cmd.startIndex..., in: cmd)),
              let r = Range(m.range(at: 1), in: cmd) else { return "" }
        return String(cmd[r].prefix(20))
    }
    private static let goalNoise: Set<String> = ["목표", "매일", "하루", "안에", "동안", "까지", "이내", "꾸준히", "나는", "난", "올해", "내년", "되기", "만들기"]

    private func goalCommand(_ cmd: String) async -> String? {
        if ["일정", "스케줄", "메모", "회의", "약속"].contains(where: { cmd.contains($0) }) { return nil }
        let compact = cmd.replacingOccurrences(of: " ", with: "")
        let mentionsGoal = cmd.contains("목표")
        if mentionsGoal && matches(cmd, Self.goalAdd) {
            tab = .goals
            model.openNewGoal = true
            return "목표 만들기 화면을 열게요."
        }
        let goals = model.goals
        if mentionsGoal && (matches(cmd, Self.goalAsk) || compact == "목표") {
            if goals.isEmpty {
                tab = .goals
                return "아직 목표가 없어요. 목표 화면에서 만들어 보세요."
            }
            var t = "목표 \(goals.count)개 진행 상황이에요."
            for g in goals {
                let p = GoalLogic.progress(g, model.goalLogs)
                t += "\n• \(g.title): \(GoalLogic.summary(g, p))" + (p.loggedToday ? " ✓" : " (오늘 기록 전)")
                if let plan = GoalLogic.planText(g, p) { t += "\n   \(plan)" }
            }
            return t
        }
        if goals.isEmpty {
            if mentionsGoal { tab = .goals; return "목표 화면으로 이동할게요." }
            return nil
        }

        let num = GoalLogic.parseNumber(cmd)
        let isNotDone = matches(cmd, Self.notDone)
        let candidates = goals.compactMap { g -> (Goal, Int)? in
            let score = goalScore(g, cmd, compact, num)
            let ok = g.isHabit ? (score >= 2 && (matches(cmd, Self.doneWord) || isNotDone))
                               : (num != nil && score > 0 && !isNotDone)
            return ok ? (g, score) : nil
        }.sorted { $0.1 > $1.1 }
        guard let best = candidates.first else {
            if mentionsGoal { tab = .goals; return "목표 화면으로 이동할게요." }
            return nil
        }
        if candidates.count > 1 && candidates[0].1 == candidates[1].1 {
            return "어느 목표에 기록할까요? 목표 이름을 넣어서 다시 말씀해 주세요.\n"
                + candidates.prefix(4).map { "• \($0.0.title)" }.joined(separator: "\n")
        }
        let g = best.0
        if g.isHabit && isNotDone { return "괜찮아요! \"\(g.title)\" 내일은 꼭 해 봐요 💪" }

        if g.isHabit {
            guard await model.setHabit(g, done: true) else { return "기록하지 못했어요. 잠시 후 다시 시도해 주세요." }
        } else {
            if GoalLogic.isLedger(g) {
                // "병원비로 3만 원 뺐어" → 출금 −3만 원, 메모 "병원비"
                let withdraw = matches(cmd, Self.withdrawWord)
                let note = Self.entryNote(cmd)
                guard let log = await model.addEntry(g, date: GoalLogic.todayKey(), amount: (num ?? 0) * (withdraw ? -1 : 1), note: note)
                else { return "기록하지 못했어요. 잠시 후 다시 시도해 주세요." }
                let p = GoalLogic.progress(g, model.goalLogs)
                let tail = (GoalLogic.remaining(g, p).map { "\n\($0)" } ?? "") + (GoalLogic.pace(g, p).map { "\n💡 \($0)" } ?? "")
                let sum = log.items.reduce(0) { $0 + $1.amount }
                let what = withdraw
                    ? "−\(GoalLogic.amount(num ?? 0, g.unit)) \(GoalLogic.outLabel(g.unit))\(note.isEmpty ? "" : "(\(note))")으로 적었어요."
                    : "+\(GoalLogic.amount(num ?? 0, g.unit)) \(GoalLogic.inLabel(g.unit))했어요."
                let today = "오늘 합계 \(GoalLogic.signed(sum, g.unit))" + (GoalLogic.dayCompare(g, sum).map { " · \($0)" } ?? "")
                let plan = GoalLogic.planText(g, p).map { "\n\($0)" } ?? ""
                return "\"\(g.title)\"에 \(what)\n\(today)\n지금까지 \(GoalLogic.summary(g, p))\(plan)\(tail)"
            }
            guard await model.recordNumber(g, input: num ?? 0) != nil else { return "기록하지 못했어요. 잠시 후 다시 시도해 주세요." }
        }
        let p = GoalLogic.progress(g, model.goalLogs)
        let tail = (GoalLogic.remaining(g, p).map { "\n\($0)" } ?? "") + (GoalLogic.pace(g, p).map { "\n💡 \($0)" } ?? "")
        if g.isHabit { return "\"\(g.title)\" 오늘 완료! 🔥 \(p.streak)일 연속이에요.\(tail)" }
        if g.cumulative {
            return "\"\(g.title)\"에 오늘 +\(GoalLogic.amount(num ?? 0, g.unit)) 기록했어요.\n지금까지 \(GoalLogic.summary(g, p))\(tail)"
        }
        return "\"\(g.title)\" 오늘 \(GoalLogic.amount(model.todayLog(g)?.value ?? 0, g.unit)) 기록했어요.\(tail)"
    }

    /// 말이 이 목표 이야기인지 점수 (0 이면 아님)
    private func goalScore(_ g: Goal, _ cmd: String, _ compact: String, _ num: Double?) -> Int {
        var score = 0
        for kw in goalKeywords(g.title) where compact.localizedCaseInsensitiveContains(kw) { score += 2 }
        switch g.unit {
        case "원":
            if matches(cmd, Self.moneyWord) || (matches(cmd, Self.withdrawWord) && !matches(cmd, Self.weightWord)) { score += 2 }
            if num != nil && matches(cmd, "\\d\\s*(억|만|천|백)?\\s*원") { score += 1 }
        case "kg":
            if matches(cmd, Self.weightWord) { score += 2 }
        case "":
            break
        default:
            if num != nil && compact.contains(g.unit) { score += 1 }
        }
        return score
    }

    /// 목표 제목에서 찾을 말: "매일 운동하기" → [운동], "2년 안에 1억 모으기" → [모으]
    private func goalKeywords(_ title: String) -> [String] {
        title.split(separator: " ").compactMap { raw -> String? in
            var w = String(raw).trimmingCharacters(in: CharacterSet(charactersIn: ",.!?\"'"))
            if w.contains(where: { $0.isNumber }) || Self.goalNoise.contains(w) { return nil }
            for p in Self.particles where w.hasSuffix(p) && w.count - p.count >= 2 {
                w = String(w.dropLast(p.count))
                break
            }
            for suf in ["하기", "기"] where w.hasSuffix(suf) && w.count > suf.count + 1 {
                w = String(w.dropLast(suf.count))
                break
            }
            return w.count >= 2 && !Self.goalNoise.contains(w) ? w : nil
        }
    }

    // MARK: "말비서" 호출

    /// 조건이 맞으면 호출 듣기를 (다시) 시작한다
    private func resumeWake(followUp: Bool = false) {
        guard wakeOn, tab == .assistant, scenePhase == .active, !busy, !manualMic,
              !speech.listening, !Speaker.shared.isSpeaking else { return }
        // 되물은 뒤에는 "말비서"를 기다리는 중이어도 대답 듣기로 바꾼다
        if wake.isActive && !(followUp && wake.mode == .waiting) { return }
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
        // ── 말로 지우기 이어가기: "2번", "전체", "네" ──
        if let d = pendingDelete {
            pendingDelete = nil
            if matches(cmd, Self.no) { return "지우지 않았어요." }
            if d.choosing {
                if matches(cmd, Self.allWords) { return await doDelete(d, Array(d.ids.indices)) }
                let nums = pickNumbers(cmd).filter { (1...d.ids.count).contains($0) }
                if !nums.isEmpty { return await doDelete(d, nums.map { $0 - 1 }) }
                if cmd.count <= 10 {
                    pendingDelete = d
                    return "몇 번째인지 못 알아들었어요. \"1번\"처럼 번호를 말하거나 \"전체\", \"취소\"라고 말씀해 주세요."
                }
            } else if cmd.count <= 15 && (matches(cmd, Self.yes) || matches(cmd, Self.allWords) || matches(cmd, "^\\s*(지워|삭제)")) {
                return await doDelete(d, Array(d.ids.indices))
            }
            // 그 밖의 말은 새 명령으로 처리
        }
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

        // ── AI 비서 (Apple Intelligence, 기기 안): AI 가 되물은 뒤의 대답, 길거나 여러 부탁이 섞인 말 ──
        let followingAI = aiFollowUp
        aiFollowUp = false
        if !saveIntent && AIAssistant.isReady && (followingAI || AIAssistant.looksComplex(cmd)),
           let r = await askAI(cmd) {
            return r
        }

        // 아침 브리핑: "오늘 브리핑", "브리핑 해줘", "좋은 아침"
        if !saveIntent && (cmd.contains("브리핑") || cmd.replacingOccurrences(of: " ", with: "").hasPrefix("좋은아침")) {
            return await Briefing.build(model: model).speech
        }

        // 회의 할 일: "방금 회의 할 일 뭐야?"
        if !saveIntent && cmd.contains("회의"),
           cmd.range(of: "(할\\s*일|해야\\s*할|액션|할\\s*거|숙제|뭐\\s*하기로)", options: .regularExpression) != nil {
            return await meetingTodos()
        }

        // 메모 알림: "내일 아침 7시에 우산 챙기라고 알려줘", "30분 뒤에 빨래 꺼내라고 알려줘", "알림 뭐 있어?"
        if !saveIntent {
            if MemoRemindParser.isListQuery(cmd) { return listMemoReminders() }
            if let r = MemoRemindParser.parse(cmd) { return await saveRemind(r) }
        }

        // 말로 지우기: "오늘 일정 삭제", "내일 3시 치과 일정 지워줘", "어제 메모 삭제"
        if !saveIntent, let r = startDelete(cmd) { return r }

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

        // ── 목표: "오늘 5만 원 저축했어", "운동했어", "몸무게 72키로", "목표 어때" ──
        if !saveIntent, let r = await goalCommand(cmd) { return r }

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

        // 규칙으로 못 알아들은 말은 AI 에게
        if AIAssistant.isReady, let r = await askAI(cmd) { return r }

        return "잘 못 알아들었어요. 다시 말씀해 주세요.\n예: \"메모 우유 사기\", \"내일 3시 치과 일정 추가\", \"오늘 일정\", \"오늘 5만 원 저축했어\""
    }

    /// AI 비서에게 묻기. 실패하면 nil (규칙 답을 쓴다)
    private func askAI(_ cmd: String) async -> String? {
        guard let r = await AIAssistant.respond(cmd, model: model) else { return nil }
        aiUsed = true
        aiActions = r.actions
        let t = r.text.trimmingCharacters(in: .whitespacesAndNewlines)
        aiFollowUp = r.actions.isEmpty && (t.hasSuffix("?") || t.hasSuffix("까요") || t.hasSuffix("나요"))
        return r.text
    }
}

/// 말풍선: 사용자는 오른쪽 보라색, 비서는 왼쪽 카드 + "말" 아이콘
struct Bubble: View {
    @EnvironmentObject var model: AppModel
    let message: ChatMessage
    @State private var undoing: UUID?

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
                VStack(alignment: .leading, spacing: 6) {
                    VStack(alignment: .leading, spacing: 4) {
                        if message.ai {
                            Text("✨ AI")
                                .font(.caption2.weight(.bold))
                                .foregroundColor(.purple)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Color.purple.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        Text(message.text)
                            .textSelection(.enabled)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.cardBorder, lineWidth: 1))
                    ForEach(message.actions) { a in actionCard(a) }
                }
                Spacer(minLength: 60)
            }
        }
    }

    /// AI 가 한 일 카드: 📅 일정 추가 · 1월 12일 (화) 오후 12:00 민수랑 점심 [되돌리기]
    private func actionCard(_ a: AIDone) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(a.icon)
            (Text(a.title).bold().foregroundColor(.brand) + Text(" · \(a.label)"))
                .font(.footnote)
                .strikethrough(a.undone)
                .foregroundColor(a.undone ? .subText : .primary)
            Spacer(minLength: 4)
            if a.undone {
                Text("되돌림").font(.footnote).foregroundColor(.subText)
            } else if a.undoable {
                Button {
                    undoing = a.id
                    Task {
                        let ok = await AIAssistant.undo(a, model: model)
                        if ok, let i = model.chat.firstIndex(where: { $0.id == message.id }),
                           let j = model.chat[i].actions.firstIndex(where: { $0.id == a.id }) {
                            model.chat[i].actions[j].undone = true
                        }
                        undoing = nil
                    }
                } label: {
                    Text(undoing == a.id ? "되돌리는 중" : "되돌리기").font(.footnote.weight(.semibold))
                }
                .disabled(undoing != nil)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Color.brand.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.brand.opacity(0.2), lineWidth: 1))
    }
}
