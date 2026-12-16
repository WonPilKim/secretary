import SwiftUI

/// 비서 탭: 인사, 오늘 일정 요약, 바로가기 (음성 비서는 다음 단계에서 추가)
struct AssistantView: View {
    @EnvironmentObject var model: AppModel
    @Binding var tab: AppTab

    private var today: [Schedule] { model.items(on: Date()) }
    private var next: Schedule? { today.first { !$0.done && $0.startAt >= Date() } }

    var body: some View {
        TabScreen {
            ScreenHeader(title: "\(model.userName.isEmpty ? "말비서" : model.userName + "님")",
                         subtitle: "\(Fmt.date.string(from: Date())) · \(Fmt.greeting())")

            // 오늘 일정 요약 (안드로이드 비서 화면과 같은 카드)
            Button { tab = .schedule } label: {
                HStack(spacing: 14) {
                    IconTile(systemName: "calendar", tint: .white, background: .brand)
                    VStack(alignment: .leading, spacing: 3) {
                        if today.isEmpty {
                            Text("오늘은 일정이 없어요").font(.headline).foregroundColor(.onBrandContainer)
                            Text("여유로운 하루 보내세요").font(.subheadline).foregroundColor(.onBrandContainer.opacity(0.75))
                        } else if let next {
                            Text("다음 일정 · \(Fmt.time.string(from: next.startAt))").font(.subheadline).foregroundColor(.onBrandContainer.opacity(0.75))
                            Text(next.title).font(.headline).foregroundColor(.onBrandContainer)
                            Text("오늘 일정 \(today.count)개 중 \(today.filter { $0.done }.count)개 완료")
                                .font(.caption).foregroundColor(.onBrandContainer.opacity(0.75))
                        } else {
                            Text("오늘 일정을 모두 마쳤어요").font(.headline).foregroundColor(.onBrandContainer)
                            Text("오늘 일정 \(today.count)개").font(.subheadline).foregroundColor(.onBrandContainer.opacity(0.75))
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundColor(.onBrandContainer.opacity(0.6))
                }
                .card(.brandContainer)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)

            // 바로가기
            HStack(spacing: 10) {
                shortcut("메모", "note.text", .memos)
                shortcut("회의록", "waveform", .meetings)
                shortcut("일정", "calendar", .schedule)
            }
            .padding(.horizontal, 16)

            // 다음 단계 안내
            VStack(alignment: .leading, spacing: 8) {
                Label("음성 비서는 곧 추가돼요", systemImage: "mic.fill").font(.headline).foregroundColor(.brand)
                Text("안드로이드 앱처럼 말로 메모하고, 일정을 추가하고, 회의를 받아 적는 기능을 iPhone·iPad에도 차례로 넣을 예정이에요.")
                    .font(.subheadline).foregroundColor(.subText)
                VStack(alignment: .leading, spacing: 4) {
                    Text("• \"메모 내일 우유 사기\"")
                    Text("• \"내일 오후 3시 치과 일정 추가\"")
                    Text("• \"회의 시작\"")
                }
                .font(.footnote).foregroundColor(.subText)
            }
            .card()
            .padding(.horizontal, 16)
        }
    }

    private func shortcut(_ title: String, _ icon: String, _ target: AppTab) -> some View {
        Button { tab = target } label: {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.title3).foregroundColor(.brand)
                Text(title).font(.subheadline.weight(.semibold)).foregroundColor(.primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Color.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.cardBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
