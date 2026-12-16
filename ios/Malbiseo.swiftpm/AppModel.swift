import SwiftUI

/// 앱 전체 상태: 로그인 정보와 불러온 기록
@MainActor
final class AppModel: ObservableObject {
    @Published var session: Session?
    @Published var userName: String = ""
    @Published var memos: [Memo] = []
    @Published var meetings: [Meeting] = []
    @Published var schedules: [Schedule] = []
    /// 비서 대화 (앱이 켜져 있는 동안 유지, 탭을 바꿔도 남음)
    @Published var chat: [ChatMessage] = []
    @Published var loading = false
    @Published var errorMessage: String?

    private let storeKey = "malbiseo.session"

    init() {
        if let data = UserDefaults.standard.data(forKey: storeKey),
           let s = try? JSONDecoder().decode(Session.self, from: data) {
            session = s
        }
    }

    /// 화면에 보여줄 로그인 정보 (예전 아이디 계정은 아이디)
    var loginLabel: String { session?.loginId ?? "" }

    func signIn(loginId: String, password: String) async throws {
        let s = try await FirebaseREST.signIn(loginId: loginId, password: password)
        save(s)
        await reload()
    }

    func signOut() {
        session = nil
        userName = ""
        memos = []
        meetings = []
        schedules = []
        chat = []
        UserDefaults.standard.removeObject(forKey: storeKey)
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
        } catch {
            handle(error)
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

    // MARK: 일정

    func toggleDone(_ item: Schedule) async {
        guard let i = schedules.firstIndex(where: { $0.id == item.id }) else { return }
        let newValue = !schedules[i].done
        schedules[i].done = newValue
        do {
            let s = try await validSession()
            try await FirebaseREST.setScheduleDone(s, id: item.id, done: newValue)
        } catch {
            if let j = schedules.firstIndex(where: { $0.id == item.id }) { schedules[j].done = !newValue }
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

    private func handle(_ error: Error) {
        errorMessage = error.localizedDescription
        if error.localizedDescription.contains("다시 로그인") { signOut() }
    }

    private func save(_ s: Session) {
        session = s
        if let data = try? JSONEncoder().encode(s) {
            UserDefaults.standard.set(data, forKey: storeKey)
        }
    }
}
