import SwiftUI
import StoreKit

/// 안드로이드 앱과 같은 아래 탭 6개: 비서 · 일정 · 목표 · 메모 · 회의록 · 설정
enum AppTab: Hashable, CaseIterable {
    case assistant, schedule, goals, memos, meetings, settings

    var title: String {
        switch self {
        case .assistant: return "비서"
        case .memos: return "메모"
        case .meetings: return "회의록"
        case .schedule: return "일정"
        case .goals: return "목표"
        case .settings: return "설정"
        }
    }

    var icon: String {
        switch self {
        case .assistant: return "bubble.left.and.bubble.right.fill"
        case .memos: return "note.text"
        case .meetings: return "waveform"
        case .schedule: return "calendar"
        case .goals: return "flag.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

/// 최신 iPadOS 는 기본 탭을 화면 위에 두기 때문에, 안드로이드처럼 아래 탭 막대를 직접 그린다.
struct MainTabView: View {
    @EnvironmentObject var model: AppModel
    @State private var tab: AppTab = .assistant
    @Environment(\.requestReview) private var requestReview
    @ObservedObject private var router = NotificationRouter.shared
    @State private var showBriefing = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            // 탭을 바꿔도 각 화면의 상태(스크롤, 입력 중인 글)가 유지되도록 모두 올려두고 보이는 것만 바꾼다
            ZStack {
                AssistantView(tab: $tab).opacity(tab == .assistant ? 1 : 0).allowsHitTesting(tab == .assistant)
                MemoTabView().opacity(tab == .memos ? 1 : 0).allowsHitTesting(tab == .memos)
                MeetingTabView().opacity(tab == .meetings ? 1 : 0).allowsHitTesting(tab == .meetings)
                ScheduleTabView().opacity(tab == .schedule ? 1 : 0).allowsHitTesting(tab == .schedule)
                GoalTabView().opacity(tab == .goals ? 1 : 0).allowsHitTesting(tab == .goals)
                SettingsTabView().opacity(tab == .settings ? 1 : 0).allowsHitTesting(tab == .settings)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            BottomBar(tab: $tab)
        }
        .background(Color.appBackground.ignoresSafeArea())
        // 메모 알림을 눌러 열었으면 메모 탭으로 (그 메모가 위에 보이게)
        .onReceive(router.$openMemoId) { id in
            guard let id else { return }
            tab = .memos
            model.highlightMemoId = id
            router.openMemoId = nil
        }
        // 아침 브리핑 알림·단축어로 열었으면 브리핑 화면을 띄워 바로 읽는다
        .onReceive(router.$openBriefing) { open in
            if open { showBriefing = true; router.openBriefing = false }
        }
        .sheet(isPresented: $showBriefing) { BriefingView().environmentObject(model) }
        // 단축어로 받은 건강 기록을 연결한 목표에 넣고, 비서 화면에 알려 준다
        .onReceive(router.$healthPending) { pending in
            guard pending else { return }
            router.healthPending = false
            Task {
                guard let r = await HealthSync.applyPending(model: model), !r.lines.isEmpty else { return }
                let head = !r.saved ? "⌚ 건강 앱 기록 \(r.days)일치를 받았어요."
                    : r.days > 1 ? "⌚ 지난 건강 기록 \(r.days)일치를 목표에 넣었어요." : "⌚ 건강 앱 기록을 목표에 넣었어요."
                model.chat.append(ChatMessage(text: head + "\n" + r.lines.joined(separator: "\n"), fromUser: false))
            }
        }
        // 앱을 열지 않고 받은 지난 기록이 있으면 열 때 넣는다
        // 단축어가 클립보드에 남긴 "말비서건강 / 말비서 브리핑" 글도 열 때 읽는다
        .onChange(of: scenePhase) { phase in
            if phase == .active { checkShortcutInbox() }
        }
        .onAppear { checkShortcutInbox() }
        .task { if model.memos.isEmpty && model.meetings.isEmpty && model.schedules.isEmpty { await model.reload() } }
        // 저장을 여러 번 해서 조건이 되면, 저장 직후가 아니라 잠깐 뒤에 별점 창을 띄운다
        .onChange(of: model.askReview) { ask in
            guard ask else { return }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                requestReview()
                ReviewPrompt.markAsked()
                model.askReview = false
            }
        }
    }

    private func checkShortcutInbox() {
        if let clip = HealthSync.readClipboard() {
            for p in clip.payloads { HealthSync.enqueue(p) }
            if clip.briefing { router.openBriefing = true }
        }
        if HealthSync.hasPending { router.healthPending = true }
    }
}

/// 안드로이드 NavigationBar 와 같은 모양: 선택된 탭은 아이콘 뒤에 연보라 캡슐
struct BottomBar: View {
    @Binding var tab: AppTab

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 0) {
                ForEach(AppTab.allCases, id: \.self) { t in
                    Button { tab = t } label: {
                        VStack(spacing: 4) {
                            Image(systemName: t.icon)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundColor(tab == t ? .onBrandContainer : .subText)
                                .frame(width: 52, height: 30)
                                .background(tab == t ? Color.brandContainer : Color.clear)
                                .clipShape(Capsule())
                            Text(t.title)
                                .font(.caption.weight(tab == t ? .bold : .regular))
                                .foregroundColor(tab == t ? .primary : .subText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                        .padding(.bottom, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .background(Color.cardBackground.ignoresSafeArea(edges: .bottom))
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
        .refreshable { await Task { await model.reload() }.value }
    }
}
