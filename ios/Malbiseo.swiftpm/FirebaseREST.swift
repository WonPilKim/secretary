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
    /// 인터넷이 끊겨서 난 오류 (저장된 기록을 보여줄 때 구분)
    var offline = false
    var errorDescription: String? { message }
}

/// 메모 첨부 (사진·음성). 파일 자체는 users/{uid}/memoFiles/{id} 에 따로 저장한다
struct MemoAttachment: Identifiable, Codable, Hashable {
    let id: String
    /// "photo" 또는 "audio"
    let type: String
    /// 음성 길이(초). 사진은 0
    var sec: Int = 0
}

struct Memo: Identifiable, Codable {
    let id: String
    let text: String
    let createdAt: Date
    var attachments: [MemoAttachment]? = nil
    /// 메모 알림 시각. nil 이면 알림 없음 (한 번만 울린다)
    var remindAt: Date? = nil
}

/// 저장하기 전의 첨부 파일
struct NewMemoFile: Identifiable {
    let id: String
    let type: String
    let mime: String
    let data: Data
    var sec: Int = 0
}

struct Meeting: Identifiable, Codable {
    let id: String
    let title: String
    let transcript: String
    let summary: String?
    let durationSec: Int
    let createdAt: Date
    /// 회의에서 찾은 할 일·다음 일정. nil 이면 아직 찾지 않음
    var actions: [MeetingAction]? = nil
}

struct Schedule: Identifiable, Codable {
    let id: String
    let title: String
    let note: String
    let startAt: Date
    let remindBeforeMin: Int
    var done: Bool
}

/// 목표 (안드로이드 Goal 과 같은 필드). kind: "number" 숫자 목표, "habit" 매일 체크
struct Goal: Identifiable, Codable, Equatable {
    let id: String
    var title: String
    var kind: String = "number"
    /// 숫자 목표 단위 ("원", "kg" …)
    var unit: String = ""
    /// 숫자 목표: 목표 값, 매일 체크: 목표 일수 (0 이면 없음)
    var target: Double = 0
    /// 현재 값 방식(체중)의 시작 값
    var startValue: Double = 0
    /// true: 기록을 더해 간다 (저축), false: 그날 값으로 바뀐다 (체중)
    var cumulative: Bool = true
    /// 마감일 (1970-01-01 부터 날 수), -1 이면 없음
    var endEpochDay: Int64 = -1
    var remindOn: Bool = true
    /// 매일 알림 시각 (분, 21:00 = 1260)
    var remindMinute: Int = 21 * 60
    var createdAt: Date = Date()

    var isHabit: Bool { kind == "habit" }
}

/// 목표의 하루 기록. 문서 id = "{goalId}_{yyyy-MM-dd}"
struct GoalLog: Identifiable, Codable, Equatable {
    let goalId: String
    /// yyyy-MM-dd
    let date: String
    var value: Double?
    var done: Bool
    var note: String
    var updatedAt: Date = Date()
    /// 쌓아가기 목표의 가계부: 그날 입금(+)·출금(−) 내역. value 는 이 합계
    var entries: [GoalEntry]? = nil

    var id: String { "\(goalId)_\(date)" }

    /// 가계부 내역. 예전 기록(내역 없이 합계만 있던 것)은 입금 1건으로 본다
    var items: [GoalEntry] {
        if let entries, !entries.isEmpty { return entries }
        if let value, value != 0 { return [GoalEntry(amount: value, note: note, at: updatedAt)] }
        return []
    }
}

/// 가계부 한 줄: amount 가 + 면 입금, − 면 출금
struct GoalEntry: Codable, Equatable {
    var amount: Double
    var note: String = ""
    var at: Date = Date()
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

    /// 회원가입 (안드로이드와 같은 형식: users/{uid} 에 name, email, createdAt)
    static func signUp(name rawName: String, email rawEmail: String, password: String, confirm: String) async throws -> Session {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let email = rawEmail.trimmingCharacters(in: .whitespaces).lowercased()
        guard !name.isEmpty else { throw AppError(message: "이름을 입력해 주세요.") }
        guard email.range(of: "^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", options: .regularExpression) != nil else {
            throw AppError(message: "이메일 주소를 정확히 입력해 주세요.")
        }
        guard password.count >= 6 else { throw AppError(message: "비밀번호는 6자 이상으로 입력해 주세요.") }
        guard password == confirm else { throw AppError(message: "비밀번호가 서로 달라요.") }

        let json = try await postJSON(
            "https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=\(FirebaseConfig.apiKey)",
            body: ["email": email, "password": password, "returnSecureToken": true]
        )
        guard let uid = json["localId"] as? String, let idToken = json["idToken"] as? String,
              let refresh = json["refreshToken"] as? String else {
            let code = ((json["error"] as? [String: Any])?["message"] as? String) ?? ""
            if code.contains("EMAIL_EXISTS") { throw AppError(message: "이미 가입된 이메일이에요.") }
            if code.contains("WEAK_PASSWORD") { throw AppError(message: "비밀번호는 6자 이상으로 입력해 주세요.") }
            if code.contains("INVALID_EMAIL") { throw AppError(message: "이메일 주소를 정확히 입력해 주세요.") }
            throw AppError(message: "가입하지 못했어요. 잠시 후 다시 시도해 주세요.")
        }
        let session = Session(uid: uid, loginId: email, idToken: idToken, refreshToken: refresh,
                              expiresAt: Date().addingTimeInterval((Double(json["expiresIn"] as? String ?? "3600") ?? 3600) - 60))
        _ = try await send(session, method: "PATCH", path: "users/\(uid)", body: [
            "fields": [
                "name": ["stringValue": name],
                "email": ["stringValue": email],
                "createdAt": ["integerValue": ms(Date())],
            ] as [String: Any],
        ])
        _ = try? await postJSON(
            "https://identitytoolkit.googleapis.com/v1/accounts:update?key=\(FirebaseConfig.apiKey)",
            body: ["idToken": idToken, "displayName": name, "returnSecureToken": false]
        )
        return session
    }

    /// 이름 바꾸기 (로그인 프로필과 users/{uid} 모두)
    static func updateName(_ s: Session, name rawName: String) async throws {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw AppError(message: "이름을 입력해 주세요.") }
        _ = try? await postJSON(
            "https://identitytoolkit.googleapis.com/v1/accounts:update?key=\(FirebaseConfig.apiKey)",
            body: ["idToken": s.idToken, "displayName": name, "returnSecureToken": false]
        )
        _ = try await send(s, method: "PATCH", path: "users/\(s.uid)",
                           query: [URLQueryItem(name: "updateMask.fieldPaths", value: "name")],
                           body: ["fields": ["name": ["stringValue": name]]])
    }

    /// 회원 탈퇴: 비밀번호로 본인 확인 → 메모·회의록·일정·프로필 삭제 → 로그인 계정 삭제 (안드로이드와 같은 순서)
    static func deleteAccount(_ current: Session, password: String) async throws {
        guard !password.isEmpty else { throw AppError(message: "비밀번호를 입력해 주세요.") }
        let fresh: Session
        do {
            fresh = try await signIn(loginId: current.loginId, password: password)
        } catch {
            throw AppError(message: "비밀번호가 맞지 않아요.")
        }
        guard fresh.uid == current.uid else { throw AppError(message: "계정 정보가 맞지 않아요.") }

        let docsRoot = "projects/\(FirebaseConfig.projectId)/databases/(default)/documents/"
        for col in ["memos", "memoFiles", "meetings", "schedules", "goals", "goalLogs"] {
            let ids = try await list(fresh, col, orderBy: "__name__").map { $0.0 }
            var i = 0
            while i < ids.count {
                let chunk = ids[i..<min(i + 400, ids.count)]
                let writes = chunk.map { ["delete": docsRoot + "users/\(fresh.uid)/\(col)/\($0)"] }
                try await commit(fresh, writes: Array(writes))
                i += 400
            }
        }
        try await commit(fresh, writes: [["delete": docsRoot + "users/\(fresh.uid)"]])

        let json = try await postJSON(
            "https://identitytoolkit.googleapis.com/v1/accounts:delete?key=\(FirebaseConfig.apiKey)",
            body: ["idToken": fresh.idToken]
        )
        if json["error"] != nil { throw AppError(message: "계정을 삭제하지 못했어요. 잠시 후 다시 시도해 주세요.") }
    }

    /// 여러 문서를 한 번에 처리 (최대 500개)
    private static func commit(_ s: Session, writes: [[String: String]]) async throws {
        let url = URL(string: "https://firestore.googleapis.com/v1/projects/\(FirebaseConfig.projectId)/databases/(default)/documents:commit")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(s.idToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["writes": writes])
        let (_, resp) = try await fetch(req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw AppError(message: "데이터를 지우지 못했어요. (\(code))") }
    }

    /// 만료된 토큰을 새로 받아온다
    static func refreshed(_ s: Session) async throws -> Session {
        if Date() < s.expiresAt { return s }
        var req = URLRequest(url: URL(string: "https://securetoken.googleapis.com/v1/token?key=\(FirebaseConfig.apiKey)")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let token = s.refreshToken.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s.refreshToken
        req.httpBody = "grant_type=refresh_token&refresh_token=\(token)".data(using: .utf8)
        let (data, resp) = try await fetch(req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        // 400 은 토큰이 정말 무효(비밀번호 변경·탈퇴 등). 그 밖의 서버 오류로는 로그아웃하지 않는다.
        if code == 400 { throw AppError(message: "로그인이 만료됐어요. 다시 로그인해 주세요.") }
        guard code == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let idToken = json["id_token"] as? String,
              let refresh = json["refresh_token"] as? String else {
            throw AppError(message: "잠시 후 다시 시도해 주세요. (\(code))")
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
        try await list(s, "memos", orderBy: "createdAt desc").map { (id, f) -> Memo in
            let raw = ((f["attachments"] as? [String: Any])?["arrayValue"] as? [String: Any])?["values"] as? [[String: Any]] ?? []
            let atts = raw.compactMap { a -> MemoAttachment? in
                guard let m = (a["mapValue"] as? [String: Any])?["fields"] as? [String: Any] else { return nil }
                let aid = str(m["id"])
                return aid.isEmpty ? nil : MemoAttachment(id: aid, type: str(m["type"]), sec: Int(int(m["sec"])))
            }
            let r = int(f["remindAt"])
            return Memo(id: id, text: str(f["text"]), createdAt: date(f["createdAt"]), attachments: atts.isEmpty ? nil : atts,
                        remindAt: r > 0 ? Date(timeIntervalSince1970: Double(r) / 1000) : nil)
        }
    }

    /// 내 회의록 (최신순)
    static func meetings(_ s: Session) async throws -> [Meeting] {
        try await list(s, "meetings", orderBy: "createdAt desc").map { (id, f) -> Meeting in
            let summary = str(f["summary"])
            var actions: [MeetingAction]? = nil
            if let arr = (f["actions"] as? [String: Any])?["arrayValue"] as? [String: Any] {
                let raw = arr["values"] as? [[String: Any]] ?? []
                actions = raw.compactMap { a -> MeetingAction? in
                    guard let m = (a["mapValue"] as? [String: Any])?["fields"] as? [String: Any] else { return nil }
                    let at = int(m["at"])
                    let status = str(m["status"])
                    return MeetingAction(id: str(m["id"]), kind: str(m["kind"]).isEmpty ? "memo" : str(m["kind"]),
                                         title: str(m["title"]),
                                         at: at > 0 ? Date(timeIntervalSince1970: Double(at) / 1000) : nil,
                                         quote: str(m["quote"]), status: status.isEmpty ? "new" : status)
                }
            }
            return Meeting(id: id, title: str(f["title"]), transcript: str(f["transcript"]),
                           summary: summary.isEmpty ? nil : summary,
                           durationSec: Int(int(f["durationSec"])), createdAt: date(f["createdAt"]), actions: actions)
        }
    }

    /// 내 일정 (시간순)
    static func schedules(_ s: Session) async throws -> [Schedule] {
        try await list(s, "schedules", orderBy: "startAt").map { (id, f) -> Schedule in
            Schedule(id: id, title: str(f["title"]), note: str(f["note"]), startAt: date(f["startAt"]),
                     remindBeforeMin: Int(int(f["remindBeforeMin"], default: 10)), done: bool(f["done"]))
        }
    }

    /// 내 목표 (만든 순)
    static func goals(_ s: Session) async throws -> [Goal] {
        try await list(s, "goals", orderBy: "createdAt").map { (id, f) -> Goal in
            Goal(id: id, title: str(f["title"]), kind: str(f["kind"]).isEmpty ? "number" : str(f["kind"]),
                 unit: str(f["unit"]), target: double(f["target"]), startValue: double(f["startValue"]),
                 cumulative: (f["cumulative"] as? [String: Any])?["booleanValue"] as? Bool ?? true,
                 endEpochDay: int(f["endEpochDay"], default: -1),
                 remindOn: (f["remindOn"] as? [String: Any])?["booleanValue"] as? Bool ?? true,
                 remindMinute: Int(int(f["remindMinute"], default: 21 * 60)), createdAt: date(f["createdAt"]))
        }
    }

    /// 모든 목표의 기록
    static func goalLogs(_ s: Session) async throws -> [GoalLog] {
        try await list(s, "goalLogs", orderBy: "date").compactMap { (_, f) -> GoalLog? in
            let d = str(f["date"])
            guard !d.isEmpty, f["goalId"] != nil else { return nil }
            let v = f["value"] as? [String: Any]
            let value: Double? = (v == nil || v?["nullValue"] != nil) ? nil : double(v)
            let raw = ((f["entries"] as? [String: Any])?["arrayValue"] as? [String: Any])?["values"] as? [[String: Any]] ?? []
            let entries = raw.compactMap { e -> GoalEntry? in
                guard let m = (e["mapValue"] as? [String: Any])?["fields"] as? [String: Any], m["amount"] != nil else { return nil }
                return GoalEntry(amount: double(m["amount"]), note: str(m["note"]), at: date(m["at"]))
            }
            return GoalLog(goalId: String(int(f["goalId"])), date: d, value: value, done: bool(f["done"]),
                           note: str(f["note"]), updatedAt: date(f["updatedAt"]), entries: entries.isEmpty ? nil : entries)
        }
    }

    // MARK: Firestore 쓰기 (안드로이드 앱과 같은 필드 형식)

    /// 안드로이드와 같은 방식의 문서 ID (밀리초 × 1000 + 난수)
    static func newId() -> String {
        String(Int64(Date().timeIntervalSince1970 * 1000) * 1000 + Int64.random(in: 0..<1000))
    }

    static func addMemo(_ s: Session, text: String, files: [NewMemoFile] = [], remindAt: Date? = nil) async throws -> Memo {
        let id = newId()
        let now = Date()
        // 첨부 파일을 먼저 올리고, 메모에는 첨부 목록(id·종류·길이)만 적는다
        var atts: [MemoAttachment] = []
        for f in files {
            _ = try await send(s, method: "PATCH", path: "users/\(s.uid)/memoFiles/\(f.id)", body: [
                "fields": [
                    "memoId": ["stringValue": id],
                    "type": ["stringValue": f.type],
                    "mime": ["stringValue": f.mime],
                    "data": ["bytesValue": f.data.base64EncodedString()],
                    "sec": ["integerValue": String(f.sec)],
                    "createdAt": ["integerValue": ms(now)],
                ] as [String: Any],
            ])
            atts.append(MemoAttachment(id: f.id, type: f.type, sec: f.sec))
        }
        let attValues: [[String: Any]] = atts.map { a in
            ["mapValue": ["fields": [
                "id": ["stringValue": a.id],
                "type": ["stringValue": a.type],
                "sec": ["integerValue": String(a.sec)],
            ] as [String: Any]]]
        }
        var fields: [String: Any] = [
            "text": ["stringValue": text],
            "createdAt": ["integerValue": ms(now)],
            "updatedAt": ["nullValue": NSNull()],
        ]
        if !attValues.isEmpty { fields["attachments"] = ["arrayValue": ["values": attValues]] }
        if let remindAt { fields["remindAt"] = ["integerValue": ms(remindAt)] }
        _ = try await send(s, method: "PATCH", path: "users/\(s.uid)/memos/\(id)", body: ["fields": fields])
        return Memo(id: id, text: text, createdAt: now, attachments: atts.isEmpty ? nil : atts, remindAt: remindAt)
    }

    /// 메모 알림 시각만 바꾼다 (nil 이면 알림 끄기)
    static func setMemoRemind(_ s: Session, id: String, at: Date?) async throws {
        let value: [String: Any] = at.map { ["integerValue": ms($0)] } ?? ["nullValue": NSNull()]
        _ = try await send(s, method: "PATCH", path: "users/\(s.uid)/memos/\(id)",
                           query: [URLQueryItem(name: "updateMask.fieldPaths", value: "remindAt")],
                           body: ["fields": ["remindAt": value]])
    }

    /// 메모와 그 첨부 파일을 함께 지운다
    static func deleteMemo(_ s: Session, id: String, fileIds: [String] = []) async throws {
        let docsRoot = "projects/\(FirebaseConfig.projectId)/databases/(default)/documents/"
        var writes: [[String: String]] = fileIds.map { ["delete": docsRoot + "users/\(s.uid)/memoFiles/\($0)"] }
        writes.append(["delete": docsRoot + "users/\(s.uid)/memos/\(id)"])
        try await commit(s, writes: writes)
    }

    /// 첨부 파일 내용 (사진 JPEG, 음성 m4a 등)
    static func memoFile(_ s: Session, id: String) async throws -> Data? {
        guard let doc = try await get("users/\(s.uid)/memoFiles/\(id)", session: s),
              let fields = doc["fields"] as? [String: Any],
              let b64 = (fields["data"] as? [String: Any])?["bytesValue"] as? String else { return nil }
        return Data(base64Encoded: b64)
    }

    static func setScheduleDone(_ s: Session, id: String, done: Bool) async throws {
        _ = try await send(s, method: "PATCH", path: "users/\(s.uid)/schedules/\(id)",
                           query: [URLQueryItem(name: "updateMask.fieldPaths", value: "done")],
                           body: ["fields": ["done": ["booleanValue": done]]])
    }

    static func addMeeting(_ s: Session, title: String, transcript: String, durationSec: Int) async throws -> Meeting {
        let id = newId()
        let now = Date()
        _ = try await send(s, method: "PATCH", path: "users/\(s.uid)/meetings/\(id)", body: [
            "fields": [
                "title": ["stringValue": title],
                "transcript": ["stringValue": transcript],
                "summary": ["nullValue": NSNull()],
                "durationSec": ["integerValue": String(durationSec)],
                "createdAt": ["integerValue": ms(now)],
            ] as [String: Any],
        ])
        return Meeting(id: id, title: title, transcript: transcript, summary: nil, durationSec: durationSec, createdAt: now)
    }

    static func setMeetingSummary(_ s: Session, id: String, summary: String) async throws {
        _ = try await send(s, method: "PATCH", path: "users/\(s.uid)/meetings/\(id)",
                           query: [URLQueryItem(name: "updateMask.fieldPaths", value: "summary")],
                           body: ["fields": ["summary": ["stringValue": summary]]])
    }

    /// 회의에서 찾은 할 일 목록만 저장 (안드로이드와 같은 필드: id, kind, title, at(ms), quote, status)
    static func setMeetingActions(_ s: Session, id: String, actions: [MeetingAction]) async throws {
        let values: [[String: Any]] = actions.map { a in
            ["mapValue": ["fields": [
                "id": ["stringValue": a.id],
                "kind": ["stringValue": a.kind],
                "title": ["stringValue": a.title],
                "at": ["integerValue": a.at.map { ms($0) } ?? "0"],
                "quote": ["stringValue": a.quote],
                "status": ["stringValue": a.status],
            ] as [String: Any]]]
        }
        _ = try await send(s, method: "PATCH", path: "users/\(s.uid)/meetings/\(id)",
                           query: [URLQueryItem(name: "updateMask.fieldPaths", value: "actions")],
                           body: ["fields": ["actions": ["arrayValue": ["values": values]]]])
    }

    /// 아침 브리핑용 공공 API 키 (Firebase 콘솔의 config/briefing 문서: kmaKey 기상청, ecosKey 한국은행). 저장소에는 넣지 않는다.
    static func briefingKeys(_ s: Session) async throws -> (kma: String, ecos: String) {
        guard let doc = try await get("config/briefing", session: s),
              let f = doc["fields"] as? [String: Any] else { return ("", "") }
        return (str(f["kmaKey"]).trimmingCharacters(in: .whitespaces), str(f["ecosKey"]).trimmingCharacters(in: .whitespaces))
    }

    static func deleteMeeting(_ s: Session, id: String) async throws {
        _ = try await send(s, method: "DELETE", path: "users/\(s.uid)/meetings/\(id)")
    }

    /// 일정 저장 (새 일정이면 만들고, 있으면 통째로 바꾼다)
    static func saveSchedule(_ s: Session, _ item: Schedule) async throws {
        _ = try await send(s, method: "PATCH", path: "users/\(s.uid)/schedules/\(item.id)", body: [
            "fields": [
                "title": ["stringValue": item.title],
                "note": ["stringValue": item.note],
                "startAt": ["integerValue": ms(item.startAt)],
                "remindBeforeMin": ["integerValue": String(item.remindBeforeMin)],
                "done": ["booleanValue": item.done],
            ] as [String: Any],
        ])
    }

    static func deleteSchedule(_ s: Session, id: String) async throws {
        _ = try await send(s, method: "DELETE", path: "users/\(s.uid)/schedules/\(id)")
    }

    /// 목표 저장 (새 목표면 만들고, 있으면 통째로 바꾼다)
    static func saveGoal(_ s: Session, _ g: Goal) async throws {
        _ = try await send(s, method: "PATCH", path: "users/\(s.uid)/goals/\(g.id)", body: [
            "fields": [
                "title": ["stringValue": g.title],
                "kind": ["stringValue": g.kind],
                "unit": ["stringValue": g.unit],
                "target": ["doubleValue": g.target],
                "startValue": ["doubleValue": g.startValue],
                "cumulative": ["booleanValue": g.cumulative],
                "endEpochDay": ["integerValue": String(g.endEpochDay)],
                "remindOn": ["booleanValue": g.remindOn],
                "remindMinute": ["integerValue": String(g.remindMinute)],
                "createdAt": ["integerValue": ms(g.createdAt)],
            ] as [String: Any],
        ])
    }

    /// 목표와 그 기록을 한 번에 지운다
    static func deleteGoal(_ s: Session, id: String, logIds: [String]) async throws {
        let docsRoot = "projects/\(FirebaseConfig.projectId)/databases/(default)/documents/users/\(s.uid)/"
        var writes = [["delete": docsRoot + "goals/\(id)"]]
        writes += logIds.map { ["delete": docsRoot + "goalLogs/\($0)"] }
        var i = 0
        while i < writes.count {
            try await commit(s, writes: Array(writes[i..<min(i + 400, writes.count)]))
            i += 400
        }
    }

    static func saveGoalLog(_ s: Session, _ log: GoalLog) async throws {
        _ = try await send(s, method: "PATCH", path: "users/\(s.uid)/goalLogs/\(log.id)", body: [
            "fields": [
                "goalId": ["integerValue": log.goalId],
                "date": ["stringValue": log.date],
                "value": log.value.map { ["doubleValue": $0] as [String: Any] } ?? ["nullValue": NSNull()],
                "done": ["booleanValue": log.done],
                "note": ["stringValue": log.note],
                "updatedAt": ["integerValue": ms(log.updatedAt)],
                "entries": ["arrayValue": ["values": (log.entries ?? []).map { e -> [String: Any] in
                    ["mapValue": ["fields": [
                        "amount": ["doubleValue": e.amount],
                        "note": ["stringValue": e.note],
                        "at": ["integerValue": ms(e.at)],
                    ] as [String: Any]]]
                }]],
            ] as [String: Any],
        ])
    }

    static func deleteGoalLog(_ s: Session, id: String) async throws {
        _ = try await send(s, method: "DELETE", path: "users/\(s.uid)/goalLogs/\(id)")
    }

    private static func ms(_ d: Date) -> String { String(Int64(d.timeIntervalSince1970 * 1000)) }

    // MARK: Firestore 공통 도우미

    private static func list(_ s: Session, _ collection: String, orderBy: String) async throws -> [(String, [String: Any])] {
        var out: [(String, [String: Any])] = []
        var page: String? = nil
        repeat {
            var q = [URLQueryItem(name: "orderBy", value: orderBy), URLQueryItem(name: "pageSize", value: "300")]
            if let page { q.append(URLQueryItem(name: "pageToken", value: page)) }
            let json = try await get("users/\(s.uid)/\(collection)", query: q, session: s)
            for doc in json?["documents"] as? [[String: Any]] ?? [] {
                guard let name = doc["name"] as? String else { continue }
                out.append((String(name.split(separator: "/").last ?? ""), doc["fields"] as? [String: Any] ?? [:]))
            }
            page = json?["nextPageToken"] as? String
        } while page != nil
        return out
    }

    private static func str(_ v: Any?) -> String {
        ((v as? [String: Any])?["stringValue"] as? String) ?? ""
    }
    private static func int(_ v: Any?, default d: Int64 = 0) -> Int64 {
        guard let m = v as? [String: Any] else { return d }
        if let s = m["integerValue"] as? String, let n = Int64(s) { return n }
        if let x = m["doubleValue"] as? Double { return Int64(x) }
        return d
    }
    private static func double(_ v: Any?) -> Double {
        guard let m = v as? [String: Any] else { return 0 }
        if let x = m["doubleValue"] as? Double { return x }
        if let x = m["doubleValue"] as? NSNumber { return x.doubleValue }
        if let s = m["integerValue"] as? String, let n = Double(s) { return n }
        return 0
    }
    private static func bool(_ v: Any?) -> Bool {
        ((v as? [String: Any])?["booleanValue"] as? Bool) ?? false
    }
    private static func date(_ v: Any?) -> Date {
        Date(timeIntervalSince1970: Double(int(v)) / 1000)
    }

    private static func send(_ s: Session, method: String, path: String,
                             query: [URLQueryItem] = [], body: [String: Any]? = nil) async throws -> [String: Any]? {
        var comps = URLComponents(string: FirebaseConfig.firestoreBase + path)!
        if !query.isEmpty { comps.queryItems = query }
        var req = URLRequest(url: comps.url!)
        req.httpMethod = method
        req.setValue("Bearer \(s.idToken)", forHTTPHeaderField: "Authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, resp) = try await fetch(req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 403 { throw AppError(message: "로그인이 만료됐어요. 다시 로그인해 주세요.") }
        guard (200..<300).contains(code) else { throw AppError(message: "저장하지 못했어요. (\(code))") }
        return data.isEmpty ? nil : (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    // MARK: 공통

    /// 네트워크 요청. 인터넷이 끊기면 알아보기 쉬운 오류로 바꾼다.
    static func fetch(_ req: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await URLSession.shared.data(for: req)
        } catch let e as URLError {
            switch e.code {
            case .cancelled:
                // 화면이 바뀌며 요청이 취소된 것. 인터넷 문제가 아니다
                throw CancellationError()
            case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost,
                 .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff, .callIsActive:
                throw AppError(message: "인터넷 연결을 확인해 주세요.", offline: true)
            default:
                throw AppError(message: "서버에 연결하지 못했어요. 잠시 후 다시 시도해 주세요. (\(e.code.rawValue))")
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw AppError(message: "서버에 연결하지 못했어요. 잠시 후 다시 시도해 주세요.")
        }
    }

    private static func get(_ path: String, query: [URLQueryItem] = [], session s: Session) async throws -> [String: Any]? {
        var comps = URLComponents(string: FirebaseConfig.firestoreBase + path)!
        if !query.isEmpty { comps.queryItems = query }
        var req = URLRequest(url: comps.url!)
        req.setValue("Bearer \(s.idToken)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await fetch(req)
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
        let (data, _) = try await fetch(req)
        return ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) ?? [:]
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
