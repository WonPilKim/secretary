import SwiftUI
import UIKit

/// 회의록 탭: 목록(카드) → 상세(요약, 녹취록, 공유)
struct MeetingTabView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationStack {
            TabScreen {
                ScreenHeader(title: "회의록", subtitle: "받아쓰고, 요약하고")

                Label("회의 받아쓰기는 곧 추가돼요. 지금은 안드로이드 앱에서 기록한 회의록을 볼 수 있어요.",
                      systemImage: "info.circle")
                    .font(.footnote).foregroundColor(.subText)
                    .padding(.horizontal, 20)

                if model.loading && model.meetings.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
                } else if model.meetings.isEmpty {
                    EmptyStateView(systemName: "waveform", title: "아직 회의록이 없어요",
                                   message: "안드로이드 앱에서 회의 기록을 시작하면\n여기에서도 볼 수 있어요")
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(model.meetings) { m in
                            NavigationLink { MeetingDetailView(meeting: m) } label: { MeetingCard(meeting: m) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

struct MeetingCard: View {
    let meeting: Meeting

    private var preview: String {
        let base = meeting.summary ?? meeting.transcript
        // 요약 첫 줄("■ 한 줄 요약")은 미리보기에서 뺀다
        let lines = base.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        let body = lines.first?.hasPrefix("■") == true ? Array(lines.dropFirst()) : lines
        return body.joined(separator: " ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if meeting.summary != nil {
                IconTile(systemName: "sparkles", tint: .accentAmber, background: .amberContainer)
            } else {
                IconTile(systemName: "mic.fill")
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(meeting.title.isEmpty ? "제목 없는 회의" : meeting.title).font(.headline).lineLimit(1)
                    if meeting.summary != nil { Pill(text: "요약") }
                }
                Text("\(Fmt.shortDateTime.string(from: meeting.createdAt)) · \(Fmt.duration(meeting.durationSec))")
                    .font(.caption).foregroundColor(.subText)
                Text(preview).font(.subheadline).foregroundColor(.subText).lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote).foregroundColor(.subText)
        }
        .card()
    }
}

struct MeetingDetailView: View {
    let meeting: Meeting

    private var shareText: String {
        var t = "\(meeting.title)\n\(Fmt.dateTime.string(from: meeting.createdAt))\n\n"
        if let s = meeting.summary { t += s + "\n\n" }
        return t + "— 녹취록 —\n" + meeting.transcript
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(Fmt.dateTime.string(from: meeting.createdAt)) · \(Fmt.duration(meeting.durationSec))")
                    .font(.subheadline).foregroundColor(.subText)

                VStack(alignment: .leading, spacing: 8) {
                    Text("요약").font(.headline)
                    if let s = meeting.summary {
                        Text(s).textSelection(.enabled)
                    } else {
                        Text("아직 요약이 없어요. 안드로이드 앱에서 '요약하기'를 누르면 여기에도 보여요.")
                            .font(.footnote).foregroundColor(.subText)
                    }
                }
                .card(.brandContainer.opacity(0.6))

                Text("녹취록").font(.headline)
                TranscriptText(text: meeting.transcript).textSelection(.enabled)
            }
            .padding(16)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle(meeting.title.isEmpty ? "회의록" : meeting.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button { UIPasteboard.general.string = shareText } label: { Image(systemName: "doc.on.doc") }
                ShareLink(item: shareText) { Image(systemName: "square.and.arrow.up") }
            }
        }
    }
}

/// "[00:05] 내용" 형식의 녹취록에서 시간 부분을 보라색으로
struct TranscriptText: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                if line.hasPrefix("["), let end = line.firstIndex(of: "]") {
                    let stamp = String(line[line.startIndex...end])
                    let rest = String(line[line.index(after: end)...]).trimmingCharacters(in: .whitespaces)
                    (Text(stamp + " ").foregroundColor(.brand).bold() + Text(rest))
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if !line.isEmpty {
                    Text(line).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}
