import Foundation

/// Firebase 를 공식 라이브러리 없이 REST 로 사용한다 (Swift Playgrounds 에서도 동작하도록).
/// 웹사이트 malbiseo.kr/my 와 같은 방식. 로그인 계정·데이터는 안드로이드 앱과 같다.
enum FirebaseConfig {
    static let apiKey = "AIzaSyDb_alfaWKBb4dMLj9MSojEmJEu_LFpObI"
    static let projectId = "malbiseo-6edb9"
    /// 예전 '아이디' 계정은 내부적으로 아이디@malbiseo.app 이메일로 저장돼 있다
    static let legacyDomain = "malbiseo.app"
    static var firestoreBase: String {
        "https://firestore.googleapis.com/v1/projects/\(projectId)/databases/(default)/documents/"
    }
}

/// 로그인 정보 (기기에 저장해 앱을 다시 켜도 유지)
struct Session: Codable {
    var uid: String
    var loginId: String
    var idToken: String
    var refreshToken: String
    var expiresAt: Date
}

struct AppError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct Memo: Identifiable {
    let id: String
    let text: String
    let createdAt: Date
}

enum FirebaseREST {

    // MARK: 로그인

    static func signIn(loginId rawId: String, password: String) async throws -> Session {
        let id = rawId.trimmingCharacters(in: .whitespaces).lowercased()
        guard !id.isEmpty, !password.isEmpty else { throw AppError(message: "이메일과 비밀번호를 입력해 주세요.") }
        let email = id.contains("@") ? id : "\(id)@\(FirebaseConfig.legacyDomain)"

        let json = try await postJSON(
            "https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=\(FirebaseConfig.apiKey)",
            body: ["email": email, "password": password, "returnSecureToken": true]
        )
        guard let uid = json["localId"] as? String,
              let idToken = json["idToken"] as? String,
              let refresh = json["refreshToken"] as? String else {
            throw AppError(message: friendlyAuthError(json))
        }
        let expires = Double(json["expiresIn"] as? String ?? "3600") ?? 3600
        return Session(uid: uid, loginId: id, idToken: idToken, refreshToken: refresh,
                       expiresAt: Date().addingTimeInterval(expires - 60))
    }

    /// 만료된 토큰을 새로 받아온다
    static func refreshed(_ s: Session) async throws -> Session {
        if Date() < s.expiresAt { return s }
        var req = URLRequest(url: URL(string: "https://securetoken.googleapis.com/v1/token?key=\(FirebaseConfig.apiKey)")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let token = s.refreshToken.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s.refreshToken
        req.httpBody = "grant_type=refresh_token&refresh_token=\(token)".data(using: .utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let idToken = json["id_token"] as? String,
              let refresh = json["refresh_token"] as? String else {
            throw AppError(message: "로그인이 만료됐어요. 다시 로그인해 주세요.")
        }
        var n = s
        n.idToken = idToken
        n.refreshToken = refresh
        n.expiresAt = Date().addingTimeInterval((Double(json["expires_in"] as? String ?? "3600") ?? 3600) - 60)
        return n
    }

    /// 비밀번호 재설정 메일 (가입 여부는 알려주지 않는다)
    static func sendPasswordReset(email rawEmail: String) async throws {
        let email = rawEmail.trimmingCharacters(in: .whitespaces).lowercased()
        guard email.contains("@"), !email.hasSuffix("@\(FirebaseConfig.legacyDomain)") else {
            throw AppError(message: "가입한 이메일 주소를 입력해 주세요.")
        }
        let json = try await postJSON(
            "https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key=\(FirebaseConfig.apiKey)",
            body: ["requestType": "PASSWORD_RESET", "email": email],
            headers: ["X-Firebase-Locale": "ko"]
        )
        if let err = (json["error"] as? [String: Any])?["message"] as? String, !err.contains("EMAIL_NOT_FOUND") {
            throw AppError(message: err.contains("TOO_MANY") ? "요청이 너무 많아요. 잠시 후 다시 시도해 주세요." : "메일을 보내지 못했어요.")
        }
    }

    // MARK: Firestore 읽기

    /// users/{uid} 의 이름
    static func profileName(_ s: Session) async throws -> String? {
        let doc = try await get("users/\(s.uid)", session: s)
        let fields = doc?["fields"] as? [String: Any]
        return (fields?["name"] as? [String: Any])?["stringValue"] as? String
    }

    /// 내 메모 (최신순)
    static func memos(_ s: Session) async throws -> [Memo] {
        let json = try await get(
            "users/\(s.uid)/memos",
            query: [URLQueryItem(name: "orderBy", value: "createdAt desc"), URLQueryItem(name: "pageSize", value: "300")],
            session: s
        )
        let docs = json?["documents"] as? [[String: Any]] ?? []
        return docs.compactMap { doc in
            guard let name = doc["name"] as? String, let f = doc["fields"] as? [String: Any] else { return nil }
            let text = (f["text"] as? [String: Any])?["stringValue"] as? String ?? ""
            let ms = Double((f["createdAt"] as? [String: Any])?["integerValue"] as? String ?? "0") ?? 0
            return Memo(id: String(name.split(separator: "/").last ?? ""), text: text,
                        createdAt: Date(timeIntervalSince1970: ms / 1000))
        }
    }

    // MARK: 공통

    private static func get(_ path: String, query: [URLQueryItem] = [], session s: Session) async throws -> [String: Any]? {
        var comps = URLComponents(string: FirebaseConfig.firestoreBase + path)!
        if !query.isEmpty { comps.queryItems = query }
        var req = URLRequest(url: comps.url!)
        req.setValue("Bearer \(s.idToken)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { return nil }
        if code == 401 || code == 403 { throw AppError(message: "로그인이 만료됐어요. 다시 로그인해 주세요.") }
        guard code == 200 else { throw AppError(message: "기록을 불러오지 못했어요. (\(code))") }
        return try JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func postJSON(_ url: String, body: [String: Any], headers: [String: String] = [:]) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: url)!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        headers.forEach { req.setValue($0.value, forHTTPHeaderField: $0.key) }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        } catch {
            throw AppError(message: "인터넷 연결을 확인해 주세요.")
        }
    }

    private static func friendlyAuthError(_ json: [String: Any]) -> String {
        let code = ((json["error"] as? [String: Any])?["message"] as? String) ?? ""
        if code.contains("INVALID_LOGIN_CREDENTIALS") || code.contains("INVALID_PASSWORD")
            || code.contains("EMAIL_NOT_FOUND") || code.contains("INVALID_EMAIL") {
            return "이메일 또는 비밀번호가 맞지 않아요."
        }
        if code.contains("TOO_MANY_ATTEMPTS") { return "시도가 너무 많아요. 잠시 후 다시 시도해 주세요." }
        if code.contains("USER_DISABLED") { return "사용할 수 없는 계정이에요." }
        return "로그인하지 못했어요. 잠시 후 다시 시도해 주세요."
    }
}
