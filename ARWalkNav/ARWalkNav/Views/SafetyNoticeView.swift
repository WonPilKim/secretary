import SwiftUI

/// 처음 길안내를 시작할 때 한 번 보여주는 안전 안내
struct SafetyNoticeView: View {
    var onAccept: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("걷기 전에 확인해 주세요", systemImage: "exclamationmark.shield.fill")
                .font(.title3.bold())
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 10) {
                row("eye", "화면보다 주변을 먼저 보세요. 길을 건널 때는 화면을 보지 마세요.")
                row("figure.walk", "걸으면서는 음성 안내를 듣고, 멈춰서 화면을 확인하세요.")
                row("location.slash", "GPS·나침반 오차로 화살표가 어긋날 수 있어요. 실제 도로 표지와 신호를 따르세요.")
                row("car", "차량이나 자전거로 이동할 때는 사용하지 마세요.")
            }

            Spacer(minLength: 0)

            Button(action: onAccept) {
                Text("확인했어요").frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(24)
    }

    private func row(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.teal)
        }
    }
}
