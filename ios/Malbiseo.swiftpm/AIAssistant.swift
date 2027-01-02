import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// AI 비서가 한 일 하나 (말풍선 아래 카드로 보여 주고, 되돌릴 수 있게)
struct AIDone: Identifiable, Equatable {
    enum Kind: String { case schedule, memo, remind, ledger, habit, number }
    let id = UUID()
    let kind: Kind
    /// 카드 글: "1월 12일 (화) 오후 12:00 민수랑 점심"
    let label: String
    /// 일정·메모 id, 목표 id
    let targetId: String
    /// 목표 기록 날짜 (yyyy-MM-dd)
    var date: String = ""
    /// 가계부 한 줄 (되돌릴 때 찾기용)
    var amount: Double = 0
    var note: String = ""
    var undone = false

    var icon: String {
        switch kind {
        case .schedule: return "📅"
        case .memo: return "📝"
        case .remind: return "🔔"
        case .ledger: return "💸"
        case .habit: return "✅"
        case .number: return "🎯"
        }
    }
    var title: String {
        switch kind {
        case .schedule: return "일정 추가"
        case .memo: return "메모"
        case .remind: return "메모 알림"
        case .ledger: return "가계부"
        case .habit: return "목표 체크"
        case .number: return "목표 기록"
        }
    }
    /// 현재 값 목표(체중 등)는 예전 값을 알 수 없어 되돌리기를 두지 않는다
    var undoable: Bool { kind != .number }
}

/// 규칙으로 못 알아들은 말이나 여러 부탁이 섞인 말을 Apple Intelligence(기기 안 AI)가 이해해서 처리한다.
/// 무료이고, 말한 내용과 기록은 이 기기 밖으로 나가지 않는다.
/// AI 는 어떤 기능을 쓸지 고르기만 하고, 저장은 앱(AppModel)이 한다.
enum AIAssistant {
    static let enabledKey = "malbiseo.ai.assistant"

    struct Reply { var text: String; var actions: [AIDone] }

    /// 설정에서 켜 두었는지 (기본 켜짐)
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    /// 지금 AI 비서를 쓸 수 있는지
    static var isReady: Bool { enabled && AISummary.isAvailable }

    /// 규칙보다 AI 가 먼저 들어야 할 말: 길거나, 여러 부탁이 이어지거나, 기록을 비교·추론하는 질문
    static func looksComplex(_ cmd: String) -> Bool {
        if cmd.count >= 30 { return true }
        let hints = ["그리고", "하고 ", "고,", "는데", "면서", "전날", "다음날", "몇 번", "몇번", "지난달", "지난 달",
                     "이번 달", "이번달", "이번 주", "얼마나", "뭐였지", "뭐였더라", "언제였", "언제야", "나아?", "비교"]
        return hints.contains { cmd.contains($0) }
    }

    /// 대화를 이어가려고 세션을 잠깐 붙잡아 둔다 (5분 지나거나 6번 주고받으면 새로 시작)
    @MainActor private static var sessionBox: AnyObject?
    @MainActor private static var lastUsed = Date.distantPast
    @MainActor private static var turns = 0

    @MainActor static func reset() {
        sessionBox = nil
        turns = 0
    }

    /// AI 답. 쓸 수 없거나 실패하면 nil (그때는 규칙 답을 쓴다)
    @MainActor static func respond(_ text: String, model: AppModel) async -> Reply? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard isReady else { return nil }
            if Date().timeIntervalSince(lastUsed) > 300 || turns >= 6 { reset() }
            // 이어지는 대화면 같은 세션을 쓴다 (되묻고 답하기)
            if let box = sessionBox as? SessionBox {
                box.bridge.done = []
                if let r = await ask(box.session, box.bridge, text) { return r }
                reset()
            }
            let bridge = AIBridge(model: model)
            let session = makeSession(bridge)
            sessionBox = SessionBox(session: session, bridge: bridge)
            turns = 0
            return await ask(session, bridge, text)
        }
        #endif
        return nil
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private final class SessionBox {
        let session: LanguageModelSession
        let bridge: AIBridge
        init(session: LanguageModelSession, bridge: AIBridge) { self.session = session; self.bridge = bridge }
    }

    @available(iOS 26.0, *)
    @MainActor private static func ask(_ session: LanguageModelSession, _ bridge: AIBridge, _ text: String) async -> Reply? {
        let prompt = "지금: \(Stamp.now(Date()))\n사용자: \(text)"
        do {
            let response = try await session.respond(to: prompt)
            lastUsed = Date()
            turns += 1
            var out = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            out = out.replacingOccurrences(of: "**", with: "")
            if out.isEmpty {
                out = bridge.done.isEmpty ? "" : "처리했어요."
            }
            guard !out.isEmpty else { return nil }
            return Reply(text: out, actions: bridge.done)
        } catch {
            // 입력이 너무 길어졌거나(대화가 쌓임) 언어·안전 문제: 세션을 버리고 규칙으로 넘긴다
            sessionBox = nil
            // 도구가 이미 저장했다면 그 결과는 알려 준다
            if !bridge.done.isEmpty {
                return Reply(text: "처리했어요. 아래 내용을 확인해 주세요.", actions: bridge.done)
            }
            return nil
        }
    }

    @available(iOS 26.0, *)
    @MainActor private static func makeSession(_ bridge: AIBridge) -> LanguageModelSession {
        var goalNames = bridge.model?.goals.map { $0.title } ?? []
        if goalNames.count > 8 { goalNames = Array(goalNames.prefix(8)) }
        let goals = goalNames.isEmpty ? "없음" : goalNames.joined(separator: ", ")
        return LanguageModelSession(
            tools: [
                AddScheduleTool(bridge: bridge), AddMemoTool(bridge: bridge), FindSchedulesTool(bridge: bridge),
                SearchMemosTool(bridge: bridge), RecordGoalTool(bridge: bridge), GoalStatusTool(bridge: bridge),
                GoalHistoryTool(bridge: bridge)
            ],
            instructions: """
            당신은 한국어 음성 비서 '말비서'입니다. 사용자의 말을 이해해서 도구로 일정·메모·목표를 처리하고 존댓말로 짧게(1~3문장) 답하세요.
            답은 소리로 읽히니 마크다운·표·기호 목록은 쓰지 마세요. 음성 인식이라 오타가 있을 수 있으니 문맥으로 이해하세요.
            - 한 말에 부탁이 여러 개면 도구를 여러 번 부르세요.
            - "내일", "다음 주 화요일", "전날 저녁" 같은 말은 질문 앞의 '지금' 시각을 기준으로 계산하세요. 아침은 08:00, 점심은 12:00, 저녁은 20:00, 시각 없이 날짜만 있으면 09:00.
            - 날짜를 알 수 없거나 무엇을 원하는지 애매하면 도구를 부르지 말고 짧게 되물으세요.
            - 기록을 묻는 질문은 조회 도구로 찾아서 답하세요. 도구 결과에 없는 내용은 지어내지 마세요.
            - 돈을 쓰거나 벌었다는 말, 운동·공부 같은 습관을 했다는 말은 recordGoal 로 목표에 기록하세요. 사용자의 목표: \(goals)
            - 지우기·고치기는 직접 못 해요. 그런 부탁이면 "오늘 3시 치과 일정 지워 줘"처럼 따로 말해 달라고 안내하세요.
            - 도구가 실패했다고 알려 주면 저장했다고 말하지 마세요.
            """)
    }
    #endif

    /// 카드의 [되돌리기]
    @MainActor static func undo(_ a: AIDone, model: AppModel) async -> Bool {
        switch a.kind {
        case .schedule:
            guard let s = model.schedules.first(where: { $0.id == a.targetId }) else { return true }
            await model.deleteSchedule(s)
            return !model.schedules.contains { $0.id == a.targetId }
        case .memo, .remind:
            guard let m = model.memos.first(where: { $0.id == a.targetId }) else { return true }
            await model.deleteMemo(m)
            return !model.memos.contains { $0.id == a.targetId }
        case .ledger:
            guard let log = model.goalLogs.first(where: { $0.goalId == a.targetId && $0.date == a.date }),
                  let i = log.items.lastIndex(where: { $0.amount == a.amount && $0.note == a.note }) else { return true }
            await model.removeEntry(log, at: i)
            return true
        case .habit:
            guard let g = model.goals.first(where: { $0.id == a.targetId }) else { return true }
            return await model.setHabit(g, done: false, date: a.date)
        case .number:
            return false
        }
    }
}

/// 날짜 글자 ↔ Date
enum Stamp {
    private static func f(_ pattern: String, _ locale: String = "en_US_POSIX") -> DateFormatter {
        let d = DateFormatter()
        d.locale = Locale(identifier: locale)
        d.dateFormat = pattern
        return d
    }
    private static let fullF = f("yyyy-MM-dd HH:mm")
    private static let dayF = f("yyyy-MM-dd")
    private static let spokenF = f("yyyy-MM-dd (E) HH:mm", "ko_KR")
    private static let labelF = f("M월 d일 (E) a h:mm", "ko_KR")
    private static let dayLabelF = f("M월 d일 (E)", "ko_KR")

    static func now(_ d: Date) -> String { spokenF.string(from: d) }
    static func key(_ d: Date) -> String { dayF.string(from: d) }
    static func label(_ d: Date) -> String { labelF.string(from: d) }
    static func dayLabel(_ d: Date) -> String { dayLabelF.string(from: d) }

    /// "2027-01-12 12:00" 또는 "2027-01-12" (시각이 없으면 오전 9시). timeGiven: 시각까지 있었는지
    static func parse(_ s: String?) -> (date: Date, timeGiven: Bool)? {
        guard let t = s?.trimmingCharacters(in: .whitespaces), !t.isEmpty else { return nil }
        if let d = fullF.date(from: String(t.prefix(16))) { return (d, true) }
        if let d = dayF.date(from: String(t.prefix(10))) {
            return (Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: d) ?? d, false)
        }
        return nil
    }
    static func parseDay(_ s: String?) -> Date? {
        guard let t = s?.trimmingCharacters(in: .whitespaces), t.count >= 10 else { return nil }
        return dayF.date(from: String(t.prefix(10)))
    }
}

/// 도구가 앱 데이터를 읽고 쓰는 창구. 결과(한 일)를 모아 말풍선 카드로 보여 준다
@MainActor final class AIBridge {
    weak var model: AppModel?
    var done: [AIDone] = []

    init(model: AppModel) { self.model = model }

    // MARK: 일정

    func addSchedule(title: String, start: String) async -> String {
        guard let model else { return "실패: 앱 데이터를 읽지 못했어요." }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "실패: 일정 제목이 없어요. 무슨 일정인지 물어보세요." }
        guard let when = Stamp.parse(start) else { return "실패: 날짜를 알 수 없어요. 언제인지 물어보세요." }
        let at = when.date
        if let same = done.first(where: { $0.kind == .schedule && $0.label.hasSuffix(t) }) {
            return "이미 추가했어요: \(same.label)"
        }
        let s = Schedule(id: FirebaseREST.newId(), title: t, note: "", startAt: at, remindBeforeMin: 10, done: false)
        guard await model.saveSchedule(s) else { return "실패: 저장하지 못했어요 (인터넷 연결 확인)." }
        let label = "\(Stamp.label(at)) \(t)"
        done.append(AIDone(kind: .schedule, label: label, targetId: s.id))
        return "추가함: \(label), 10분 전에 알림" + (at < Date() ? " (이미 지난 시간)" : "")
    }

    func findSchedules(from: String, to: String?, keyword: String?) -> String {
        guard let model else { return "실패: 앱 데이터를 읽지 못했어요." }
        guard let start = Stamp.parseDay(from) else { return "실패: 시작 날짜를 알 수 없어요." }
        var end = Stamp.parseDay(to) ?? start
        if end < start { end = start }
        let cal = Calendar.current
        guard let endNext = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: end)) else { return "실패" }
        let kw = keyword?.trimmingCharacters(in: .whitespaces) ?? ""
        let list = model.schedules
            .filter { $0.startAt >= cal.startOfDay(for: start) && $0.startAt < endNext }
            .filter { kw.isEmpty || $0.title.contains(kw) || $0.note.contains(kw) }
            .sorted { $0.startAt < $1.startAt }
        let range = cal.isDate(start, inSameDayAs: end) ? Stamp.dayLabel(start) : "\(Stamp.dayLabel(start))~\(Stamp.dayLabel(end))"
        if list.isEmpty { return "\(range) 일정 없음" + (kw.isEmpty ? "" : " ('\(kw)' 포함)") }
        return "\(range) 일정 \(list.count)개:\n" + list.prefix(12).map {
            "\(Stamp.label($0.startAt)) \($0.title)" + ($0.done ? " (완료)" : "")
        }.joined(separator: "\n")
    }

    // MARK: 메모

    func addMemo(text: String, remindAt: String?) async -> String {
        guard let model else { return "실패: 앱 데이터를 읽지 못했어요." }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "실패: 메모 내용이 없어요." }
        var at: Date?
        if let r = remindAt, !r.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let p = Stamp.parse(r) else { return "실패: 알림 시각을 알 수 없어요. 언제 알려 줄지 물어보세요." }
            if p.date <= Date() { return "실패: 알림 시각(\(Stamp.label(p.date)))이 이미 지났어요." }
            at = p.date
        }
        guard await model.addMemo(t, remindAt: at), let m = model.memos.first else {
            return "실패: 저장하지 못했어요 (인터넷 연결 확인)."
        }
        if let at {
            done.append(AIDone(kind: .remind, label: "\(Stamp.label(at)) \(t)", targetId: m.id))
            return "메모 저장, \(Stamp.label(at))에 알림: \(t)"
        }
        done.append(AIDone(kind: .memo, label: t, targetId: m.id))
        return "메모 저장: \(t)"
    }

    func searchMemos(keyword: String) -> String {
        guard let model else { return "실패: 앱 데이터를 읽지 못했어요." }
        let words = keyword.split(separator: " ").map(String.init).filter { $0.count >= 1 }
        let hits = model.memos.filter { m in
            words.isEmpty || words.contains { w in m.text.localizedCaseInsensitiveContains(w) }
        }
        // 낱말이 많이 맞는 메모부터
        let ranked = hits.sorted { a, b in
            let sa = words.filter { a.text.localizedCaseInsensitiveContains($0) }.count
            let sb = words.filter { b.text.localizedCaseInsensitiveContains($0) }.count
            return sa != sb ? sa > sb : a.createdAt > b.createdAt
        }
        if ranked.isEmpty { return "'\(keyword)' 메모 없음. 메모 \(model.memos.count)개 중 찾지 못함" }
        return "찾은 메모 \(ranked.count)개:\n" + ranked.prefix(5).map {
            "\(Stamp.dayLabel($0.createdAt)): \(String($0.text.prefix(120)))"
        }.joined(separator: "\n")
    }

    // MARK: 목표

    private func goal(_ name: String) -> Goal? {
        guard let model else { return nil }
        let n = name.replacingOccurrences(of: " ", with: "")
        guard !n.isEmpty else { return nil }
        return model.goals.first { $0.title.replacingOccurrences(of: " ", with: "") == n }
            ?? model.goals.first {
                let t = $0.title.replacingOccurrences(of: " ", with: "")
                return t.contains(n) || n.contains(t)
            }
    }

    private var goalList: String {
        let names = model?.goals.map { $0.title } ?? []
        return names.isEmpty ? "목표가 없음 (목표 화면에서 만들어야 함)" : "목표: " + names.joined(separator: ", ")
    }

    func recordGoal(name: String, amount: Double?, spent: Bool, note: String?, date: String?) async -> String {
        guard let model else { return "실패: 앱 데이터를 읽지 못했어요." }
        guard let g = goal(name) else { return "실패: '\(name)' 목표를 찾지 못함. \(goalList)" }
        let day = Stamp.parseDay(date).map(Stamp.key) ?? GoalLogic.todayKey()
        let dayText = day == GoalLogic.todayKey() ? "오늘" : (Stamp.parseDay(day).map(Stamp.dayLabel) ?? day)
        if g.isHabit {
            guard await model.setHabit(g, done: true, date: day) else { return "실패: 저장하지 못했어요." }
            let p = GoalLogic.progress(g, model.goalLogs)
            done.append(AIDone(kind: .habit, label: "\(dayText) \(g.title) 완료", targetId: g.id, date: day))
            return "\(g.title) \(dayText) 완료 기록. \(p.streak)일 연속"
        }
        guard let a = amount, a != 0 else { return "실패: 숫자(금액·양)를 알 수 없어요. 얼마인지 물어보세요." }
        if GoalLogic.isLedger(g) {
            let value = abs(a) * (spent ? -1 : 1)
            let memo = (note ?? "").trimmingCharacters(in: .whitespaces)
            guard await model.addEntry(g, date: day, amount: value, note: memo) != nil else { return "실패: 저장하지 못했어요." }
            let p = GoalLogic.progress(g, model.goalLogs)
            let label = "\(dayText) \(memo.isEmpty ? "" : memo + " ")\(GoalLogic.amount(abs(a), g.unit)) \(spent ? GoalLogic.outLabel(g.unit) : GoalLogic.inLabel(g.unit))"
            done.append(AIDone(kind: .ledger, label: label, targetId: g.id, date: day, amount: value, note: memo))
            return "\(g.title)에 기록: \(label). 지금까지 \(GoalLogic.summary(g, p))"
        }
        guard await model.recordNumber(g, input: a, date: day) != nil else { return "실패: 저장하지 못했어요." }
        let p = GoalLogic.progress(g, model.goalLogs)
        done.append(AIDone(kind: .number, label: "\(dayText) \(g.title) \(GoalLogic.amount(a, g.unit))", targetId: g.id, date: day))
        return "\(g.title) \(dayText) \(GoalLogic.amount(a, g.unit)) 기록. 지금까지 \(GoalLogic.summary(g, p))"
    }

    func goalStatus() -> String {
        guard let model else { return "실패: 앱 데이터를 읽지 못했어요." }
        if model.goals.isEmpty { return goalList }
        return model.goals.map { g in
            let p = GoalLogic.progress(g, model.goalLogs)
            return "\(g.title): \(GoalLogic.summary(g, p))" + (p.loggedToday ? ", 오늘 기록함" : ", 오늘 기록 전")
        }.joined(separator: "\n")
    }

    func goalHistory(name: String, from: String, to: String?) -> String {
        guard let model else { return "실패: 앱 데이터를 읽지 못했어요." }
        guard let g = goal(name) else { return "실패: '\(name)' 목표를 찾지 못함. \(goalList)" }
        guard let s = Stamp.parseDay(from) else { return "실패: 시작 날짜를 알 수 없어요." }
        let e = Stamp.parseDay(to) ?? Date()
        let a = Stamp.key(s), b = Stamp.key(max(s, e))
        let logs = model.goalLogs.filter { $0.goalId == g.id && $0.date >= a && $0.date <= b }
        let range = "\(Stamp.dayLabel(s))~\(Stamp.dayLabel(max(s, e)))"
        if g.isHabit {
            let n = logs.filter { $0.done }.count
            return "\(g.title) \(range): \(n)일 함"
        }
        if GoalLogic.isLedger(g) {
            let items = logs.flatMap { $0.items }
            let plus = items.filter { $0.amount > 0 }.reduce(0) { $0 + $1.amount }
            let minus = items.filter { $0.amount < 0 }.reduce(0) { $0 - $1.amount }
            return "\(g.title) \(range): \(GoalLogic.inLabel(g.unit)) \(GoalLogic.amount(plus, g.unit)), \(GoalLogic.outLabel(g.unit)) \(GoalLogic.amount(minus, g.unit)), 기록한 날 \(logs.count)일"
        }
        let values = logs.sorted { $0.date < $1.date }.compactMap { l in l.value.map { "\(l.date) \(GoalLogic.amount($0, g.unit))" } }
        if values.isEmpty { return "\(g.title) \(range): 기록 없음" }
        return "\(g.title) \(range) 기록 \(values.count)개: " + values.suffix(10).joined(separator: ", ")
    }
}

// MARK: 도구 (Apple Intelligence 가 골라 부른다)

#if canImport(FoundationModels)
@available(iOS 26.0, *)
struct AddScheduleTool: Tool {
    let name = "addSchedule"
    let description = "날짜(와 시각)가 정해진 약속·회의·만남을 일정에 추가한다."
    let bridge: AIBridge

    @Generable
    struct Arguments {
        @Guide(description: "짧은 일정 제목. 예: 민수랑 점심, 치과")
        var title: String
        @Guide(description: "시작 시각. yyyy-MM-dd HH:mm 형식")
        var start: String
    }

    func call(arguments: Arguments) async throws -> String {
        await bridge.addSchedule(title: arguments.title, start: arguments.start)
    }
}

@available(iOS 26.0, *)
struct AddMemoTool: Tool {
    let name = "addMemo"
    let description = "메모를 저장한다. '…에 알려 줘'처럼 알림 시각이 있으면 remindAt 에 넣는다."
    let bridge: AIBridge

    @Generable
    struct Arguments {
        @Guide(description: "메모 내용. 예: 우산 챙기기")
        var text: String
        @Guide(description: "알림 시각 yyyy-MM-dd HH:mm. 알림이 필요 없으면 빈 문자열")
        var remindAt: String
    }

    func call(arguments: Arguments) async throws -> String {
        await bridge.addMemo(text: arguments.text, remindAt: arguments.remindAt)
    }
}

@available(iOS 26.0, *)
struct FindSchedulesTool: Tool {
    let name = "findSchedules"
    let description = "기간 안의 일정을 찾는다. 하루만 볼 때는 from 과 to 를 같게."
    let bridge: AIBridge

    @Generable
    struct Arguments {
        @Guide(description: "시작 날짜 yyyy-MM-dd")
        var from: String
        @Guide(description: "끝 날짜 yyyy-MM-dd")
        var to: String
        @Guide(description: "제목에 들어간 낱말로 좁힐 때. 없으면 빈 문자열")
        var keyword: String
    }

    func call(arguments: Arguments) async throws -> String {
        await bridge.findSchedules(from: arguments.from, to: arguments.to, keyword: arguments.keyword)
    }
}

@available(iOS 26.0, *)
struct SearchMemosTool: Tool {
    let name = "searchMemos"
    let description = "저장한 메모에서 낱말로 찾는다. 예: 와이파이 비번 → '와이파이 비번'"
    let bridge: AIBridge

    @Generable
    struct Arguments {
        @Guide(description: "찾을 낱말들, 띄어쓰기로 구분")
        var keyword: String
    }

    func call(arguments: Arguments) async throws -> String {
        await bridge.searchMemos(keyword: arguments.keyword)
    }
}

@available(iOS 26.0, *)
struct RecordGoalTool: Tool {
    let name = "recordGoal"
    let description = "목표에 기록한다: 돈 쓴 것·번 것·저축(가계부), 운동처럼 매일 체크, 몸무게 같은 숫자."
    let bridge: AIBridge

    @Generable
    struct Arguments {
        @Guide(description: "목표 이름 (사용자의 목표 중 하나)")
        var goal: String
        @Guide(description: "금액이나 양 (원 단위 숫자). 매일 체크 목표면 0")
        var amount: Double
        @Guide(description: "돈을 쓰거나 나간 것이면 true, 벌거나 모은 것이면 false")
        var spent: Bool
        @Guide(description: "내용. 예: 택시비. 없으면 빈 문자열")
        var note: String
        @Guide(description: "있었던 날 yyyy-MM-dd")
        var date: String
    }

    func call(arguments: Arguments) async throws -> String {
        await bridge.recordGoal(name: arguments.goal, amount: arguments.amount, spent: arguments.spent,
                                note: arguments.note, date: arguments.date)
    }
}

@available(iOS 26.0, *)
struct GoalStatusTool: Tool {
    let name = "goalStatus"
    let description = "모든 목표의 지금까지 진행 상황을 본다."
    let bridge: AIBridge

    @Generable
    struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        await bridge.goalStatus()
    }
}

@available(iOS 26.0, *)
struct GoalHistoryTool: Tool {
    let name = "goalHistory"
    let description = "목표 하나의 기간별 기록을 본다. 예: 이번 달 운동 몇 번, 지난달 지출 합계."
    let bridge: AIBridge

    @Generable
    struct Arguments {
        @Guide(description: "목표 이름")
        var goal: String
        @Guide(description: "시작 날짜 yyyy-MM-dd")
        var from: String
        @Guide(description: "끝 날짜 yyyy-MM-dd")
        var to: String
    }

    func call(arguments: Arguments) async throws -> String {
        await bridge.goalHistory(name: arguments.goal, from: arguments.from, to: arguments.to)
    }
}
#endif
