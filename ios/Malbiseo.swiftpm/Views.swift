import SwiftUI


// MARK: - 로그인
// 안드로이드 로그인 화면처럼: 가운데 정렬, 입력칸·버튼이 같은 폭

struct LoginView: View {
    @EnvironmentObject var model: AppModel
    @State private var loginId = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @State private var showReset = false
    @State private var signUp = false
    @State private var name = ""
    @State private var confirm = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // 로고
                VStack(spacing: 10) {
                    Text("말")
                        .font(.system(size: 44, weight: .black))
                        .foregroundColor(.white)
                        .frame(width: 88, height: 88)
                        .background(Color.brand)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    Text("말비서").font(.title.bold())
                    Text("말하면, 정리됩니다.").font(.subheadline).foregroundColor(.subText)
                }
                .padding(.top, 56)
                .padding(.bottom, 12)

                // 로그인 / 회원가입 (안드로이드와 같은 전환)
                Picker("", selection: $signUp) {
                    Text("로그인").tag(false)
                    Text("회원가입").tag(true)
                }
                .pickerStyle(.segmented)
                .onChange(of: signUp) { _ in error = nil }

                // 입력칸 (같은 폭, 같은 모양)
                VStack(spacing: 10) {
                    if signUp {
                        LoginField(placeholder: "이름", text: $name, secure: false, email: false)
                    }
                    LoginField(placeholder: signUp ? "이메일" : "이메일 (예전 아이디 계정은 아이디)", text: $loginId, secure: false)
                    LoginField(placeholder: signUp ? "비밀번호 (6자 이상)" : "비밀번호", text: $password, secure: true)
                    if signUp {
                        LoginField(placeholder: "비밀번호 확인", text: $confirm, secure: true)
                    }
                }

                if let error {
                    Text(error).font(.footnote).foregroundColor(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                // 로그인 버튼 (입력칸과 같은 폭)
                Button {
                    Task { await signIn() }
                } label: {
                    HStack(spacing: 8) {
                        if busy { ProgressView().tint(.white) }
                        Text(busy ? (signUp ? "가입 중…" : "로그인 중…") : (signUp ? "가입하기" : "로그인")).font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(Color.brand)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .disabled(busy)

                if !signUp {
                    Button("비밀번호를 잊으셨나요?") { showReset = true }
                        .font(.subheadline)
                        .foregroundColor(.brand)
                }

                Text(signUp ? "가입하면 어느 휴대폰에서든 같은 메모·회의록·일정을 볼 수 있어요." : "말비서 안드로이드 앱과 같은 계정으로 로그인하세요.\n키보드가 안 되면 다른 앱에서 복사해 길게 눌러 붙여넣을 수 있어요.")
                    .font(.footnote)
                    .foregroundColor(.subText)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
        }
        .background(Color.appBackground.ignoresSafeArea())
        .sheet(isPresented: $showReset) { ResetPasswordView(prefill: loginId) }
    }

    private func signIn() async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            if signUp {
                try await model.signUp(name: name, email: loginId, password: password, confirm: confirm)
            } else {
                try await model.signIn(loginId: loginId, password: password)
            }
            password = ""
            confirm = ""
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// 로그인 입력칸: 흰 카드 + 테두리, 높이 54 (버튼과 같은 높이)
struct LoginField: View {
    let placeholder: String
    @Binding var text: String
    let secure: Bool
    var email: Bool = true

    var body: some View {
        Group {
            if secure {
                SecureField(placeholder, text: $text)
            } else if email {
                TextField(placeholder, text: $text)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } else {
                TextField(placeholder, text: $text)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
        .background(Color.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.cardBorder, lineWidth: 1))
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
