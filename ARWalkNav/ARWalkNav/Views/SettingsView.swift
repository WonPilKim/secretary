import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppSettings.routeSourceKey) private var routeSourceRaw = RouteSource.automatic.rawValue
    @AppStorage(AppSettings.voiceEnabledKey) private var voiceEnabled = true
    @AppStorage(AppSettings.safetyAcceptedKey) private var safetyAccepted = false

    @State private var tmapKey = KeychainStore.tmapAppKey ?? ""
    @State private var savedMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("경로 검색") {
                    Picker("경로 제공", selection: $routeSourceRaw) {
                        ForEach(RouteSource.allCases) { source in
                            Text(source.label).tag(source.rawValue)
                        }
                    }
                }

                Section {
                    SecureField("TMAP 앱 키", text: $tmapKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("키 저장") {
                        let trimmed = tmapKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        KeychainStore.tmapAppKey = trimmed
                        savedMessage = trimmed.isEmpty ? "키를 지웠어요." : "저장했어요."
                    }
                    if let savedMessage {
                        Text(savedMessage).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("TMAP (선택)")
                } footer: {
                    Text("국내에서는 TMAP 보행자 경로가 더 정확해요. SK open API(openapi.sk.com)에서 앱을 만들고 'TMAP 보행자 경로안내'를 사용 신청한 뒤 앱 키를 넣으세요. 키는 이 기기의 키체인에만 저장돼요.")
                }

                Section("안내") {
                    Toggle("음성 안내", isOn: $voiceEnabled)
                    Button("안전 안내 다시 보기") { safetyAccepted = false }
                }

                Section("정확도 팁") {
                    Label("휴대폰을 세워서 정면을 비추면 AR 화살표가 잘 맞아요.", systemImage: "iphone")
                    Label("화살표가 틀어지면 '재보정'을 누르거나 8자로 흔들어 나침반을 보정하세요.", systemImage: "arrow.triangle.2.circlepath")
                    Label("높은 건물 사이에서는 GPS 오차가 커질 수 있어요.", systemImage: "building.2")
                }
            }
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }
                }
            }
        }
    }
}
