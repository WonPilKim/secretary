import SwiftUI

/// 앱 전체 상태: 로그인 정보와 불러온 기록
@MainActor
final class AppModel: ObservableObject {
    @Published var session: Session?
    @Published var userName: String = "" { didSet { persist() } }
    @Published var memos: [Memo] = [] { didSet { persist() } }
    @Published var meetings: [Meeting] = [] { didSet { persist() } }
    @Published var schedules: [Schedule] = [] { didSet { persist() } }
    /// 비서 대화 (앱이 켜져 있는 동안 유지, 탭을 바꿔도 남음)
    @Published var chat: [ChatMessage] = []
    /// 비서에서 "회의 시작" / "일정 추가" 를 말하면 해당 화면을 연다
    @Published var openRecorder = false
    @Published var openNewSchedule = false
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
        for key in [Reminders.dayBeforeKey, Speaker.speakRepliesKey, Speaker.speakTypedKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        signOut()
    }

    /// 다가오는 일정 알림을 모두 다시 예약 (전날 알림 설정을 바꿨을 때 등)
    func rescheduleReminders() async {
        await Reminders.rescheduleAll(schedules)
    }

    func signOut() {
        if let uid = session?.uid { LocalSnapshot.delete(uid: uid) }
        session = nil
        userName = ""
        memos = []
        meetings = []
        schedules = []
        chat = []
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
            let n = try await name
            // 이름이 없으면 이메일 대신 "회원" (안드로이드 앱과 같은 규칙)
            userName = (n?.isEmpty == false) ? n! : (s.loginId.contains("@") ? "회원" : s.loginId)
            memos = try await m
            meetings = try await mt
            schedules = try await sc
            // 안드로이드에서 만든 일정까지 이 기기 알림에 등록
            await Reminders.rescheduleAll(schedules)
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

    func addMemo(_ text: String) async -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return false }
        do {
            let s = try await validSession()
            let memo = try await FirebaseREST.addMemo(s, text: t)
            memos.insert(memo, at: 0)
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
            try await FirebaseREST.deleteMemo(s, id: memo.id)
            memos.removeAll { $0.id == memo.id }
        } catch {
            handle(error)
        }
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
                                  durationSec: o.durationSec, createdAt: o.createdAt)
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

    func items(on day: Date) -> [Schedule] {
        schedules.filter { Calendar.current.isDate($0.startAt, inSameDayAs: day) }
    }

    // MARK: 내부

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
        LocalSnapshot(name: userName, memos: memos, meetings: meetings, schedules: schedules).save(uid: uid)
    }
}
