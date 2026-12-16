import SwiftUI

/// 안드로이드 앱과 같은 아래 탭 5개: 비서 · 메모 · 회의록 · 일정 · 설정
enum AppTab: Hashable { case assistant, memos, meetings, schedule, settings }

struct MainTabView: View {
    @EnvironmentObject var model: AppModel
    @State private var tab: AppTab = .assistant

    var body: some View {
        TabView(selection: $tab) {
            AssistantView(tab: $tab)
                .tabItem { Label("비서", systemImage: "bubble.left.and.bubble.right.fill") }
                .tag(AppTab.assistant)
            MemoTabView()
                .tabItem { Label("메모", systemImage: "note.text") }
                .tag(AppTab.memos)
            MeetingTabView()
                .tabItem { Label("회의록", systemImage: "waveform") }
                .tag(AppTab.meetings)
            ScheduleTabView()
                .tabItem { Label("일정", systemImage: "calendar") }
                .tag(AppTab.schedule)
            SettingsTabView()
                .tabItem { Label("설정", systemImage: "gearshape.fill") }
                .tag(AppTab.settings)
        }
        .tint(.brand)
        .task { if model.memos.isEmpty && model.meetings.isEmpty && model.schedules.isEmpty { await model.reload() } }
    }
}

/// 각 탭 공통 틀: 회색 배경 + 위아래로 스크롤 + 당겨서 새로고침
struct TabScreen<Content: View>: View {
    @EnvironmentObject var model: AppModel
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                content()
                if let err = model.errorMessage {
                    Text(err).font(.footnote).foregroundColor(.red).padding(.horizontal, 20)
                }
            }
            .padding(.bottom, 32)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(Color.appBackground.ignoresSafeArea())
        .refreshable { await model.reload() }
    }
}
