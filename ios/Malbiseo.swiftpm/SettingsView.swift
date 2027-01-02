import SwiftUI

/// 설정 탭: 계정(이름 변경·로그아웃·탈퇴), 알림, 음성 답변, 정보
struct SettingsTabView: View {
    @EnvironmentObject var model: AppModel
    @State private var askLogout = false
    @State private var editName = false
    @State private var nameDraft = ""
    @State private var showDelete = false
    @AppStorage(Speaker.speakRepliesKey) private var speakReplies = true
    @AppStorage(Speaker.speakTypedKey) private var speakTyped = false
    @AppStorage(Reminders.dayBeforeKey) private var dayBefore = true
    @AppStorage(WakeListener.enabledKey) private var wakeOn = false
    @AppStorage(AIAssistant.enabledKey) private var aiOn = true

    /// 아이패드에 최신 파일이 들어갔는지 확인용 (zip 을 새로 보낼 때마다 올린다)
    static let build = "0102-2"

    private let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.1"

    var body: some View {
        TabScreen {
            ScreenHeader(title: "설정")

            // 계정
            HStack(spacing: 12) {
                Text(String(model.userName.prefix(1)))
                    .font(.headline).foregroundColor(.white)
                    .frame(width: 46, height: 46)
                    .background(Color.brand)
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text("\(model.userName)님").font(.headline)
                        Button { nameDraft = model.userName; editName = true } label: {
                            Image(systemName: "pencil").font(.footnote)
                                .accessibilityLabel("이름 바꾸기")
                        }
                    }
                    Text(model.loginLabel).font(.caption).foregroundColor(.subText)
                }
                Spacer()
                Button("로그아웃") { askLogout = true }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .overlay(Capsule().stroke(Color.cardBorder, lineWidth: 1))
            }
            .card()
            .padding(.horizontal, 16)

            // 일정 알림
            VStack(alignment: .leading, spacing: 10) {
                Text("일정 알림").font(.headline)
                Toggle(isOn: $dayBefore) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("전날 아침 알림")
                        Text("내일 일정이 있으면 전날 아침 8시에 미리 알려 드려요. 일정마다 고른 알림도 그대로 울려요.")
                            .font(.caption).foregroundColor(.subText)
                    }
                }
                .tint(.brand)
                .onChange(of: dayBefore) { _ in Task { await model.rescheduleReminders() } }
            }
            .card()
            .padding(.horizontal, 16)

            // 아침 브리핑
            BriefingSettingsCard()
                .card()
                .padding(.horizontal, 16)

            // AI 비서 (Apple Intelligence)
            VStack(alignment: .leading, spacing: 10) {
                Text("✨ AI 비서").font(.headline)
                Toggle(isOn: $aiOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("편하게 말해도 알아듣기")
                        Text("\"다음 주 화요일 점심 민수랑 약속, 전날 저녁에 알려 줘\"처럼 길게 말하거나 여러 가지를 한 번에 부탁해도 Apple Intelligence 가 알아듣고 처리해요. 이 기기 안에서만 처리하고 밖으로 보내지 않아요. 무료예요.")
                            .font(.caption).foregroundColor(.subText)
                    }
                }
                .tint(.brand)
                .onChange(of: aiOn) { _ in AIAssistant.reset() }
                if aiOn && !AISummary.isAvailable {
                    Text(AISummary.unavailableReason.replacingOccurrences(of: "AI 요약을 쓸 수 있어요", with: "AI 비서를 쓸 수 있어요")
                        .replacingOccurrences(of: "무료 요약을 사용해요", with: "지금처럼 정해진 말로 알아들어요")
                        .replacingOccurrences(of: "AI 요약", with: "AI 비서"))
                        .font(.caption).foregroundColor(.orange)
                }
            }
            .card()
            .padding(.horizontal, 16)

            // 음성 답변
            VStack(alignment: .leading, spacing: 10) {
                Text("음성 답변").font(.headline)
                Toggle(isOn: $wakeOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\"말비서\"로 부르기")
                        Text("비서 화면을 켜 두면 \"말비서\"라는 부름을 기다려요. \"말비서, 내일 3시 치과 일정 추가 저장\"처럼 이어서 말하면 돼요. 기다리는 동안 화면이 꺼지지 않고 배터리를 더 써요. 앱을 닫거나 화면이 꺼지면 듣지 못해요.")
                            .font(.caption).foregroundColor(.subText)
                    }
                }
                .tint(.brand)
                Toggle(isOn: $speakReplies) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("답변 소리로 읽어주기")
                        Text("마이크로 말하면 비서가 대답을 소리 내어 읽어줘요. 비서 말풍선을 누르면 다시 들을 수 있어요.")
                            .font(.caption).foregroundColor(.subText)
                    }
                }
                .tint(.brand)
                .onChange(of: speakReplies) { on in if !on { Speaker.shared.stop() } }
                Toggle(isOn: $speakTyped) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("글자로 물어봐도 읽어주기")
                        Text("끄면 마이크로 물어봤을 때만 읽어줘요.").font(.caption).foregroundColor(.subText)
                    }
                }
                .tint(.brand)
                .disabled(!speakReplies)
            }
            .card()
            .padding(.horizontal, 16)

            // 정보
            VStack(alignment: .leading, spacing: 0) {
                Text("정보").font(.headline).padding(.bottom, 8)
                linkRow("개인정보처리방침", "https://malbiseo.kr/privacy")
                Divider()
                linkRow("이용약관", "https://malbiseo.kr/terms")
                Divider()
                linkRow("고객지원 · 문의", "https://malbiseo.kr/support")
                Divider()
                linkRow("말비서 평가하기 ⭐️", ReviewPrompt.writeReviewURL.absoluteString)
                Divider()
                HStack {
                    Text("버전")
                    Spacer()
                    Text("\(version) (빌드 \(Self.build))").foregroundColor(.subText)
                }
                .padding(.vertical, 12)
            }
            .card()
            .padding(.horizontal, 16)

            // 회원 탈퇴
            Button { showDelete = true } label: {
                Text("회원 탈퇴").font(.subheadline).foregroundColor(.red)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
        }
        .alert("로그아웃", isPresented: $askLogout) {
            Button("로그아웃", role: .destructive) { model.signOut() }
            Button("취소", role: .cancel) {}
        } message: {
            Text("로그아웃할까요? 메모·회의록·일정은 계정에 안전하게 남아 있어요.")
        }
        .alert("이름 변경", isPresented: $editName) {
            TextField("이름", text: $nameDraft)
            Button("저장") {
                let n = nameDraft
                Task {
                    do { try await model.updateName(n) } catch { model.errorMessage = error.localizedDescription }
                }
            }
            Button("취소", role: .cancel) {}
        }
        .sheet(isPresented: $showDelete) { DeleteAccountView() }
    }

    private func linkRow(_ title: String, _ url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack {
                Text(title).foregroundColor(.primary)
                Spacer()
                Image(systemName: "arrow.up.right").font(.footnote).foregroundColor(.subText)
            }
            .padding(.vertical, 12)
        }
    }
}

/// 회원 탈퇴: 비밀번호를 다시 확인하고 계정과 모든 데이터를 영구 삭제
struct DeleteAccountView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var deleting = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("계정과 함께 메모·회의록·일정이 모두 영구 삭제되고 되돌릴 수 없어요.")
                    SecureField("비밀번호", text: $password)
                } footer: {
                    Text("계속하려면 비밀번호를 입력해 주세요.")
                }
                if let error {
                    Text(error).foregroundColor(.red)
                }
                Section {
                    Button(role: .destructive) {
                        Task {
                            deleting = true
                            error = nil
                            do {
                                try await model.deleteAccount(password: password)
                                dismiss()
                            } catch {
                                self.error = error.localizedDescription
                            }
                            deleting = false
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if deleting { ProgressView() }
                            Text(deleting ? "삭제하는 중…" : "영구 삭제").bold()
                            Spacer()
                        }
                    }
                    .disabled(deleting || password.isEmpty)
                }
            }
            .navigationTitle("회원 탈퇴")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } } }
        }
    }
}
