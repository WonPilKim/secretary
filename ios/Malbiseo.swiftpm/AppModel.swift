import SwiftUI

/// 앱 전체 상태: 로그인 정보와 불러온 기록
@MainActor
final class AppModel: ObservableObject {
    @Published var session: Session?
    @Published var userName: String = "" { didSet { persist() } }
    @Published var memos: [Memo] = [] { didSet { persist() } }
    @Published var meetings: [Meeting] = [] { didSet { persist() } }
    @Published var schedules: [Schedule] = [] { didSet { persist() } }
    @Published var goals: [Goal] = [] { didSet { persist() } }
    @Published var goalLogs: [GoalLog] = [] { didSet { persist() } }
    /// 비서 대화 (앱이 켜져 있는 동안 유지, 탭을 바꿔도 남음)
    @Published var chat: [ChatMessage] = []
    /// 비서에서 "회의 시작" / "일정 추가" 를 말하면 해당 화면을 연다
    @Published var openRecorder = false
    @Published var openNewSchedule = false
    @Published var openNewGoal = false
    /// 메모 알림을 눌러 열었을 때 강조할 메모
    @Published var highlightMemoId: String?
    @Published var loading = false
    @Published var errorMessage: String?
    /// true 가 되면 메인 화면이 App Store 별점 창을 띄운다 (ReviewPrompt 조건 충족 시)
    @Published var askReview = false

    private let storeKey = "malbiseo.session"
    /// 저장된 기록을 불러오는 중에는 다시 저장하지 않는다
    private var restoring = false

    init() {
        // 예전 버전은 UserDefaults 에 저장했다 → 키체인으로 옮긴다
        if SecureStore.load(storeKey) == nil, let old = UserDefaults.standard.data(forKey: storeKey) {
            SecureStore.save(old, for: storeKey)
        }
        UserDefaults.standard.removeObject(forKey: storeKey)
        if let data = SecureStore.load(storeKey),
           let s = try? JSONDecoder().decode(Session.self, from: data) {
            session = s
            // 인터넷이 없어도 마지막으로 본 기록을 바로 보여준다
            if let snap = LocalSnapshot.load(uid: s.uid) {
                restoring = true
                userName = snap.name
                memos = snap.memos
                meetings = snap.meetings
                schedules = snap.schedules
                goals = snap.goals ?? []
                goalLogs = snap.goalLogs ?? []
                restoring = false
            }
        }
    }

    /// 화면에 보여줄 로그인 정보 (예전 아이디 계정은 아이디)
    var loginLabel: String { session?.loginId ?? "" }

    func signIn(loginId: String, password: String) async throws {
        let s = try await FirebaseREST.signIn(loginId: loginId, password: password)
        save(s)
        await reload()
    }

    func signUp(name: String, email: String, password: String, confirm: String) async throws {
        let s = try await FirebaseREST.signUp(name: name, email: email, password: password, confirm: confirm)
        save(s)
        await reload()
    }

    func updateName(_ name: String) async throws {
        let s = try await validSession()
        try await FirebaseREST.updateName(s, name: name)
        userName = name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 회원 탈퇴: 계정과 모든 데이터를 지우고, 이 기기의 알림·대화·설정도 정리한다
    func deleteAccount(password: String) async throws {
        let s = try await validSession()
        try await FirebaseREST.deleteAccount(s, password: password)
        Reminders.cancelAll()
        for key in [Reminders.dayBeforeKey, Speaker.speakRepliesKey, Speaker.speakTypedKey, AIAssistant.enabledKey] + Briefing.allKeys + HealthSync.allKeys {
            UserDefaults.standard.removeObject(forKey: key)
        }
        signOut()
    }

    /// 다가오는 일정 알림을 모두 다시 예약 (전날 알림 설정을 바꿨을 때 등)
    func rescheduleReminders() async {
        await Reminders.rescheduleAll(schedules)
        await Reminders.scheduleGoals(goals, logs: goalLogs)
        await Reminders.scheduleMemos(memos)
        await Briefing.schedule()
    }

    func signOut() {
        if let uid = session?.uid { LocalSnapshot.delete(uid: uid) }
        MemoFileCache.clearAll()
        session = nil
        userName = ""
        memos = []
        meetings = []
        schedules = []
        goals = []
        goalLogs = []
        chat = []
        AIAssistant.reset()
        for key in [HealthSync.pendingKey, HealthSync.lastKey, HealthSync.linksKey] { UserDefaults.standard.removeObject(forKey: key) }
        Reminders.cancelAll()
        SecureStore.delete(storeKey)
    }

    /// 이름·메모·회의록·일정을 모두 새로 불러온다
    func reload() async {
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            let s = try await validSession()
            async let name = FirebaseREST.profileName(s)
            async let m = FirebaseREST.memos(s)
            async let mt = FirebaseREST.meetings(s)
            async let sc = FirebaseREST.schedules(s)
            async let gs = FirebaseREST.goals(s)
            async let gl = FirebaseREST.goalLogs(s)
            let n = try await name
            // 이름이 없으면 이메일 대신 "회원" (안드로이드 앱과 같은 규칙)
            userName = (n?.isEmpty == false) ? n! : (s.loginId.contains("@") ? "회원" : s.loginId)
            memos = try await m
            meetings = try await mt
            schedules = try await sc
            goals = try await gs
            goalLogs = try await gl
            // 안드로이드에서 만든 일정까지 이 기기 알림에 등록
            await Reminders.rescheduleAll(schedules)
            await Reminders.scheduleGoals(goals, logs: goalLogs)
            await Reminders.scheduleMemos(memos)
            await Briefing.schedule()
        } catch is CancellationError {
            // 당겨서 새로고침 도중 화면이 바뀌어 취소된 것: 오류를 띄우지 않는다
            return
        } catch {
            // 인터넷이 끊겼으면 저장해 둔 기록을 그대로 보여준다
            if let e = error as? AppError, e.offline, !(memos.isEmpty && meetings.isEmpty && schedules.isEmpty) {
                errorMessage = "인터넷 연결이 없어 마지막으로 불러온 기록을 보여 드려요. 아래로 당기면 다시 불러와요."
            } else {
                handle(error)
            }
        }
    }

    // MARK: 메모

    func addMemo(_ text: String, files: [NewMemoFile] = [], remindAt: Date? = nil) async -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty || !files.isEmpty else { return false }
        do {
            let s = try await validSession()
            for f in files { MemoFileCache.save(f.data, id: f.id) }
            let memo = try await FirebaseREST.addMemo(s, text: t, files: files, remindAt: remindAt)
            memos.insert(memo, at: 0)
            if memo.remindAt != nil { await Reminders.scheduleMemos(memos) }
            noteSuccess()
            return true
        } catch {
            handle(error)
            return false
        }
    }

    func deleteMemo(_ memo: Memo) async {
        do {
            let s = try await validSession()
            let ids: [String] = (memo.attachments ?? []).map { $0.id }
            try await FirebaseREST.deleteMemo(s, id: memo.id, fileIds: ids)
            memos.removeAll { $0.id == memo.id }
            for i in ids { MemoFileCache.remove(i) }
            if memo.remindAt != nil { await Reminders.scheduleMemos(memos) }
        } catch {
            handle(error)
        }
    }

    /// 메모 알림 시각 바꾸기 (nil 이면 끄기)
    func setMemoRemind(_ memo: Memo, at: Date?) async -> Bool {
        do {
            let s = try await validSession()
            try await FirebaseREST.setMemoRemind(s, id: memo.id, at: at)
            if let i = memos.firstIndex(where: { $0.id == memo.id }) { memos[i].remindAt = at }
            await Reminders.scheduleMemos(memos)
            return true
        } catch {
            handle(error)
            return false
        }
    }

    /// 첨부 파일: 기기에 저장된 것이 있으면 그것을, 없으면 받아서 저장
    func memoFile(_ id: String) async -> Data? {
        if let d = MemoFileCache.load(id) { return d }
        guard let s = try? await validSession(),
              let d = try? await FirebaseREST.memoFile(s, id: id) else { return nil }
        MemoFileCache.save(d, id: id)
        return d
    }

    // MARK: 회의록

    func addMeeting(title: String, transcript: String, durationSec: Int) async -> Meeting? {
        do {
            let s = try await validSession()
            let t = title.trimmingCharacters(in: .whitespaces)
            let m = try await FirebaseREST.addMeeting(s, title: t.isEmpty ? "제목 없는 회의" : t,
                                                      transcript: transcript, durationSec: durationSec)
            meetings.insert(m, at: 0)
            noteSuccess()
            return m
        } catch {
            handle(error)
            return nil
        }
    }

    /// 요약 후 저장. useAI 면 Apple Intelligence(기기 내장 AI), 아니면 무료 규칙 요약. 둘 다 외부 전송 없음.
    func summarize(_ m: Meeting, useAI: Bool) async throws {
        let summary: String
        if useAI {
            summary = try await AISummary.summarize(title: m.title, transcript: m.transcript)
        } else {
            summary = try LocalSummarizer.summarize(title: m.title, transcript: m.transcript)
        }
        let s = try await validSession()
        try await FirebaseREST.setMeetingSummary(s, id: m.id, summary: summary)
        if let i = meetings.firstIndex(where: { $0.id == m.id }) {
            let o = meetings[i]
            meetings[i] = Meeting(id: o.id, title: o.title, transcript: o.transcript, summary: summary,
                                  durationSec: o.durationSec, createdAt: o.createdAt, actions: o.actions)
        }
    }

    /// 회의에서 할 일·다음 일정을 찾아 저장한다. 이미 추가한 항목은 남겨 둔다.
    /// Apple Intelligence 가 되면 AI 로, 아니면 규칙으로 (둘 다 기기 안에서, 외부 전송 없음)
    func findMeetingActions(_ m: Meeting) async {
        let found = await MeetingActions.find(title: m.title, transcript: m.transcript, meetingAt: m.createdAt)
        let added = (m.actions ?? []).filter { $0.status == "added" }
        let fresh = found.filter { f in !added.contains { $0.kind == f.kind && $0.title == f.title } }
        var list = added + fresh
        for i in list.indices { list[i].id = "a\(i + 1)" }
        await setMeetingActions(m.id, list)
    }

    func setMeetingActions(_ meetingId: String, _ list: [MeetingAction]) async {
        if let i = meetings.firstIndex(where: { $0.id == meetingId }) { meetings[i].actions = list }
        do {
            let s = try await validSession()
            try await FirebaseREST.setMeetingActions(s, id: meetingId, actions: list)
        } catch {
            handle(error)
        }
    }

    func deleteMeeting(_ m: Meeting) async {
        do {
            let s = try await validSession()
            try await FirebaseREST.deleteMeeting(s, id: m.id)
            meetings.removeAll { $0.id == m.id }
        } catch {
            handle(error)
        }
    }

    // MARK: 일정

    func toggleDone(_ item: Schedule) async {
        guard let i = schedules.firstIndex(where: { $0.id == item.id }) else { return }
        let newValue = !schedules[i].done
        schedules[i].done = newValue
        do {
            let s = try await validSession()
            try await FirebaseREST.setScheduleDone(s, id: item.id, done: newValue)
            if let j = schedules.firstIndex(where: { $0.id == item.id }) { await Reminders.schedule(schedules[j]) }
        } catch {
            if let j = schedules.firstIndex(where: { $0.id == item.id }) { schedules[j].done = !newValue }
            handle(error)
        }
    }

    func saveSchedule(_ item: Schedule) async -> Bool {
        do {
            let s = try await validSession()
            try await FirebaseREST.saveSchedule(s, item)
            schedules.removeAll { $0.id == item.id }
            schedules.append(item)
            schedules.sort { $0.startAt < $1.startAt }
            await Reminders.schedule(item)
            noteSuccess()
            return true
        } catch {
            handle(error)
            return false
        }
    }

    func deleteSchedule(_ item: Schedule) async {
        do {
            let s = try await validSession()
            try await FirebaseREST.deleteSchedule(s, id: item.id)
            schedules.removeAll { $0.id == item.id }
            Reminders.cancel(item.id)
        } catch {
            handle(error)
        }
    }

    // MARK: 목표

    func todayLog(_ g: Goal) -> GoalLog? {
        let k = GoalLogic.todayKey()
        return goalLogs.first { $0.goalId == g.id && $0.date == k }
    }

    func saveGoal(_ g: Goal) async -> Bool {
        do {
            let s = try await validSession()
            try await FirebaseREST.saveGoal(s, g)
            if let i = goals.firstIndex(where: { $0.id == g.id }) { goals[i] = g } else { goals.append(g) }
            await Reminders.scheduleGoals(goals, logs: goalLogs)
            return true
        } catch {
            handle(error)
            return false
        }
    }

    func deleteGoal(_ g: Goal) async {
        do {
            let s = try await validSession()
            let logIds = goalLogs.filter { $0.goalId == g.id }.map { $0.id }
            try await FirebaseREST.deleteGoal(s, id: g.id, logIds: logIds)
            goals.removeAll { $0.id == g.id }
            goalLogs.removeAll { $0.goalId == g.id }
            await Reminders.scheduleGoals(goals, logs: goalLogs)
        } catch {
            handle(error)
        }
    }

    /// 숫자 기록: 쌓아가기(저축)는 오늘 값에 더하고, 현재 값(체중)은 오늘 값으로 바꾼다
    @discardableResult
    func recordNumber(_ g: Goal, input: Double, note: String? = nil, date: String? = nil) async -> GoalLog? {
        let k = date ?? GoalLogic.todayKey()
        if g.cumulative { return await addEntry(g, date: k, amount: input, note: note ?? "") }
        let old = goalLogs.first { $0.goalId == g.id && $0.date == k }
        let v = input
        let log = GoalLog(goalId: g.id, date: k, value: v, done: true, note: note ?? old?.note ?? "")
        return await storeLog(log) ? log : nil
    }

    /// 가계부에 한 줄 더하기 (amount: + 입금, − 출금). date 는 yyyy-MM-dd, 지난 날짜도 된다
    @discardableResult
    func addEntry(_ g: Goal, date: String, amount: Double, note: String, at: Date? = nil) async -> GoalLog? {
        let old = goalLogs.first { $0.goalId == g.id && $0.date == date }
        let entry = GoalEntry(amount: amount, note: note.trimmingCharacters(in: .whitespaces), at: at ?? GoalLogic.entryTime(date))
        let entries = (old?.items ?? []) + [entry]
        let log = GoalLog(goalId: g.id, date: date, value: entries.reduce(0) { $0 + $1.amount }, done: true, note: "",
                          entries: entries)
        return await storeLog(log) ? log : nil
    }

    /// 가계부 한 줄 고치기: 입금↔출금, 금액, 메모, 날짜. 날짜가 바뀌면 그날로 옮긴다
    @discardableResult
    func updateEntry(_ g: Goal, log snap: GoalLog, at index: Int, date: String, amount: Double, note: String) async -> Bool {
        let log = goalLogs.first { $0.id == snap.id } ?? snap
        var entries = log.items
        guard entries.indices.contains(index) else { return false }
        let n = note.trimmingCharacters(in: .whitespaces)
        if date == log.date {
            entries[index] = GoalEntry(amount: amount, note: n, at: entries[index].at)
            var l = log
            l.entries = entries
            l.value = entries.reduce(0) { $0 + $1.amount }
            l.note = ""
            l.updatedAt = Date()
            return await storeLog(l)
        }
        // 다른 날로 옮기기: 시각은 그대로 두고 날짜만 바꿔 새 날에 먼저 넣고, 성공하면 원래 날에서 뺀다
        let at = GoalLogic.moveTime(entries[index].at, to: date)
        guard await addEntry(g, date: date, amount: amount, note: n, at: at) != nil else { return false }
        if let cur = goalLogs.first(where: { $0.id == log.id }) {
            await removeEntry(cur, at: index)
        }
        return true
    }

    /// 가계부 한 줄 지우기. 그날 내역이 다 없어지면 그날 기록도 지운다
    func removeEntry(_ log: GoalLog, at index: Int) async {
        var entries = log.items
        guard entries.indices.contains(index) else { return }
        entries.remove(at: index)
        if entries.isEmpty {
            await deleteGoalLog(log)
            return
        }
        var l = log
        l.entries = entries
        l.value = entries.reduce(0) { $0 + $1.amount }
        l.note = ""
        l.updatedAt = Date()
        _ = await storeLog(l)
    }

    /// 매일 체크: 오늘 했어요 / 취소
    @discardableResult
    func setHabit(_ g: Goal, done: Bool, note: String? = nil, date: String? = nil) async -> Bool {
        let k = date ?? GoalLogic.todayKey()
        let n = note ?? goalLogs.first(where: { $0.goalId == g.id && $0.date == k })?.note ?? ""
        let log = GoalLog(goalId: g.id, date: k, value: nil, done: done, note: n)
        if !done && n.trimmingCharacters(in: .whitespaces).isEmpty {
            await deleteGoalLog(log)
            return true
        }
        return await storeLog(log)
    }

    func deleteGoalLog(_ log: GoalLog) async {
        do {
            let s = try await validSession()
            try await FirebaseREST.deleteGoalLog(s, id: log.id)
            goalLogs.removeAll { $0.id == log.id }
            await Reminders.scheduleGoals(goals, logs: goalLogs)
        } catch {
            handle(error)
        }
    }

    private func storeLog(_ log: GoalLog) async -> Bool {
        do {
            let s = try await validSession()
            try await FirebaseREST.saveGoalLog(s, log)
            if let i = goalLogs.firstIndex(where: { $0.id == log.id }) { goalLogs[i] = log } else { goalLogs.append(log) }
            noteSuccess()
            await Reminders.scheduleGoals(goals, logs: goalLogs)
            return true
        } catch {
            handle(error)
            return false
        }
    }

    func items(on day: Date) -> [Schedule] {
        schedules.filter { Calendar.current.isDate($0.startAt, inSameDayAs: day) }
    }

    // MARK: 내부

    /// 아침 브리핑용 API 키 (한 번 받으면 앱을 켜 둔 동안 다시 쓰기)
    private var briefingKeyCache: (kma: String, ecos: String)?
    func briefingKeys() async -> (kma: String, ecos: String) {
        if let k = briefingKeyCache, !(k.kma.isEmpty && k.ecos.isEmpty) { return k }
        guard let s = try? await validSession(), let k = try? await FirebaseREST.briefingKeys(s) else { return ("", "") }
        briefingKeyCache = k
        return k
    }

    private func validSession() async throws -> Session {
        guard let s = session else { throw AppError(message: "로그인이 필요해요.") }
        let fresh = try await FirebaseREST.refreshed(s)
        save(fresh)
        return fresh
    }

    /// 저장 성공 횟수를 세고, 별점 요청 조건이 되면 메인 화면에 알린다
    private func noteSuccess() {
        if ReviewPrompt.recordSuccess() { askReview = true }
    }

    private func handle(_ error: Error) {
        if error is CancellationError { return }
        errorMessage = error.localizedDescription
        if error.localizedDescription.contains("다시 로그인") { signOut() }
    }

    private func save(_ s: Session) {
        session = s
        if let data = try? JSONEncoder().encode(s) {
            SecureStore.save(data, for: storeKey)
        }
    }

    /// 지금 기록을 폰에 보관 (로그인 중일 때만)
    private func persist() {
        guard !restoring, let uid = session?.uid else { return }
        LocalSnapshot(name: userName, memos: memos, meetings: meetings, schedules: schedules,
                      goals: goals, goalLogs: goalLogs).save(uid: uid)
    }
}
