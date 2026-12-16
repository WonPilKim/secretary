import SwiftUI

/// 설정 탭: 계정, 로그아웃, 정보
struct SettingsTabView: View {
    @EnvironmentObject var model: AppModel
    @State private var askLogout = false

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
                    Text("\(model.userName)님").font(.headline)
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

            // 정보
            VStack(alignment: .leading, spacing: 0) {
                Text("정보").font(.headline).padding(.bottom, 8)
                linkRow("개인정보처리방침", "https://malbiseo.kr/privacy")
                Divider()
                linkRow("이용약관", "https://malbiseo.kr/terms")
                Divider()
                linkRow("고객지원 · 문의", "https://malbiseo.kr/support")
                Divider()
                linkRow("회원 탈퇴 안내", "https://malbiseo.kr/delete-account")
                Divider()
                HStack {
                    Text("버전")
                    Spacer()
                    Text(version).foregroundColor(.subText)
                }
                .padding(.vertical, 12)
            }
            .card()
            .padding(.horizontal, 16)

            Text("회원 탈퇴, 이름·이메일 변경, 음성 답변 설정은 곧 iPhone·iPad에도 추가돼요. 지금은 안드로이드 앱에서 할 수 있어요.")
                .font(.footnote).foregroundColor(.subText)
                .padding(.horizontal, 20)
        }
        .alert("로그아웃", isPresented: $askLogout) {
            Button("로그아웃", role: .destructive) { model.signOut() }
            Button("취소", role: .cancel) {}
        } message: {
            Text("로그아웃할까요? 메모·회의록·일정은 계정에 안전하게 남아 있어요.")
        }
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
