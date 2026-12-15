import SwiftUI

/// 앱 전체 상태: 로그인 정보와 불러온 기록
@MainActor
final class AppModel: ObservableObject {
    @Published var session: Session?
    @Published var userName: String = ""
    @Published var memos: [Memo] = []
    @Published var loading = false
    @Published var errorMessage: String?

    private let storeKey = "malbiseo.session"

    init() {
        if let data = UserDefaults.standard.data(forKey: storeKey),
           let s = try? JSONDecoder().decode(Session.self, from: data) {
            session = s
        }
    }

    func signIn(loginId: String, password: String) async throws {
        let s = try await FirebaseREST.signIn(loginId: loginId, password: password)
        save(s)
        await reload()
    }

    func signOut() {
        session = nil
        userName = ""
        memos = []
        UserDefaults.standard.removeObject(forKey: storeKey)
    }

    func reload() async {
        guard var s = session else { return }
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            s = try await FirebaseREST.refreshed(s)
            save(s)
            let name = try await FirebaseREST.profileName(s)
            // 이름이 없으면 이메일 대신 "회원" (안드로이드 앱과 같은 규칙)
            userName = name?.isEmpty == false ? name! : (s.loginId.contains("@") ? "회원" : s.loginId)
            memos = try await FirebaseREST.memos(s)
        } catch {
            errorMessage = error.localizedDescription
            if error.localizedDescription.contains("다시 로그인") { signOut() }
        }
    }

    private func save(_ s: Session) {
        session = s
        if let data = try? JSONEncoder().encode(s) {
            UserDefaults.standard.set(data, forKey: storeKey)
        }
    }
}
