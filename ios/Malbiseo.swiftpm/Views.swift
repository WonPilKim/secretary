import SwiftUI

private let brand = Color(red: 0.31, green: 0.27, blue: 0.90)

// MARK: - 로그인
// iPad 기본 입력 양식(Form)으로 구성: 키보드 인식이 가장 안정적이다.

struct LoginView: View {
    @EnvironmentObject var model: AppModel
    @State private var loginId = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @State private var showReset = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 8) {
                        Text("말")
                            .font(.system(size: 40, weight: .black))
                            .foregroundColor(.white)
                            .frame(width: 76, height: 76)
                            .background(brand)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        Text("말비서").font(.title2.bold())
                        Text("말하면, 정리됩니다.").font(.subheadline).foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .listRowBackground(Color.clear)
                }

                Section {
                    TextField("이메일 (예전 아이디 계정은 아이디)", text: $loginId)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("비밀번호", text: $password)
                } header: {
                    Text("말비서 계정")
                } footer: {
                    if let error {
                        Text(error).foregroundColor(.red)
                    } else {
                        Text("말비서 안드로이드 앱과 같은 계정으로 로그인하세요.")
                    }
                }

                Section {
                    Button {
                        Task { await signIn() }
                    } label: {
                        HStack {
                            Spacer()
                            if busy { ProgressView() }
                            Text(busy ? "로그인 중…" : "로그인").bold()
                            Spacer()
                        }
                    }
                    .disabled(busy)

                    Button("비밀번호를 잊으셨나요?") { showReset = true }
                        .font(.footnote)
                        .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("로그인")
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(isPresented: $showReset) { ResetPasswordView(prefill: loginId) }
    }

    private func signIn() async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await model.signIn(loginId: loginId, password: password)
            password = ""
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - 비밀번호 찾기

struct ResetPasswordView: View {
    @Environment(\.dismiss) private var dismiss
    @State var email: String
    @State private var message: String?
    @State private var sent = false
    @State private var busy = false

    init(prefill: String) {
        _email = State(initialValue: prefill.contains("@") ? prefill : "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("가입한 이메일", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text("비밀번호를 다시 정할 수 있는 메일을 보내 드려요.")
                }
                if let message {
                    Text(message).foregroundColor(sent ? .green : .red)
                }
                Button(busy ? "보내는 중…" : "재설정 메일 보내기") {
                    Task {
                        busy = true
                        defer { busy = false }
                        do {
                            try await FirebaseREST.sendPasswordReset(email: email)
                            sent = true
                            message = "가입된 계정이 있다면 재설정 메일을 보냈어요. 메일함과 스팸함을 확인해 주세요."
                        } catch {
                            sent = false
                            message = error.localizedDescription
                        }
                    }
                }
                .disabled(busy)
            }
            .navigationTitle("비밀번호 찾기")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
        }
    }
}

// MARK: - 메모 목록 (시험용 첫 화면)

struct MemoListView: View {
    @EnvironmentObject var model: AppModel
    @State private var query = ""

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "M월 d일 (E) a h:mm"
        return f
    }()

    private var filtered: [Memo] {
        query.isEmpty ? model.memos : model.memos.filter { $0.text.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if model.loading && model.memos.isEmpty {
                    ProgressView("불러오는 중…")
                } else if let err = model.errorMessage, model.memos.isEmpty {
                    VStack(spacing: 12) {
                        Text(err).foregroundColor(.secondary)
                        Button("다시 시도") { Task { await model.reload() } }
                    }
                } else if model.memos.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "note.text").font(.largeTitle).foregroundColor(.secondary)
                        Text("아직 메모가 없어요").font(.headline)
                        Text("안드로이드 앱에서 메모를 쓰면 여기에도 보여요.")
                            .font(.footnote).foregroundColor(.secondary)
                    }
                } else {
                    List(filtered) { memo in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(memo.text)
                            Text(Self.dateFmt.string(from: memo.createdAt))
                                .font(.caption).foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                        .contextMenu {
                            Button { UIPasteboard.general.string = memo.text } label: {
                                Label("복사", systemImage: "doc.on.doc")
                            }
                        }
                    }
                    .searchable(text: $query, prompt: "메모 검색")
                }
            }
            .navigationTitle("\(model.userName.isEmpty ? "내" : model.userName + "님의") 메모")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { Task { await model.reload() } } label: { Image(systemName: "arrow.clockwise") }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("로그아웃") { model.signOut() }
                }
            }
            .refreshable { await model.reload() }
            .task { if model.memos.isEmpty { await model.reload() } }
        }
    }
}
