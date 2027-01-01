import SwiftUI
import UIKit

/// 회의록 탭: 목록(카드) → 상세(요약, 녹취록, 공유) / 오른쪽 아래 "회의 기록"
struct MeetingTabView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                TabScreen {
                    ScreenHeader(title: "회의록", subtitle: "받아쓰고, 요약하고")

                    if model.loading && model.meetings.isEmpty {
                        ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
                    } else if model.meetings.isEmpty {
                        EmptyStateView(systemName: "waveform", title: "아직 회의록이 없어요",
                                       message: "회의 기록을 누르면 말하는 내용을 받아 적고\n핵심만 정리해 드려요")
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(model.meetings) { m in
                                NavigationLink { MeetingDetailView(meetingId: m.id) } label: { MeetingCard(meeting: m) }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        ShareLink(item: ShareText.meeting(m)) {
                                            Label("공유 (카카오톡 등)", systemImage: "square.and.arrow.up")
                                        }
                                        Button { UIPasteboard.general.string = ShareText.meeting(m) } label: {
                                            Label("전체 복사", systemImage: "doc.on.doc")
                                        }
                                    }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 72)
                    }
                }

                Button { model.openRecorder = true } label: {
                    Label("회의 기록", systemImage: "mic.fill")
                        .font(.headline)
                        .padding(.horizontal, 20).padding(.vertical, 14)
                        .background(Color.brand)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
                }
                .padding(20)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .fullScreenCover(isPresented: $model.openRecorder) { MeetingRecordView() }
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

// MARK: - 회의 기록 (실시간 받아쓰기)

struct MeetingRecordView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var speech = SpeechRecorder()
    @State private var title = "회의 " + Fmt.dateTime.string(from: Date())
    @State private var lines: [String] = []
    @State private var elapsed = 0
    @State private var saving = false
    @State private var askDiscard = false
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                TextField("회의 제목", text: $title)
                    .padding(14)
                    .background(Color.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.cardBorder, lineWidth: 1))

                HStack(spacing: 12) {
                    Text(Fmt.duration(elapsed)).font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                    if speech.listening {
                        Circle().fill(Color.red).frame(width: 10, height: 10)
                        Text("듣는 중").foregroundColor(.brand)
                        ProgressView(value: Double(speech.level)).tint(.brand).frame(maxWidth: 240)
                    } else if saving {
                        ProgressView()
                        Text("저장 중…").foregroundColor(.subText)
                    } else {
                        Text(lines.isEmpty ? "시작을 누르세요" : "일시정지됨").foregroundColor(.subText)
                    }
                    Spacer()
                }

                if let err = speech.errorMessage {
                    Text(err).font(.footnote).foregroundColor(.red)
                }

                // 실시간 받아쓰기
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            if lines.isEmpty && speech.partial.isEmpty {
                                Text(speech.listening ? "말씀하시면 여기에 실시간으로 적혀요" : "시작을 누르면 말하는 내용이\n실시간으로 받아 적혀요")
                                    .foregroundColor(.subText)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 60)
                            }
                            TranscriptText(text: lines.joined(separator: "\n"))
                            if !speech.partial.isEmpty {
                                (Text("[\(Fmt.duration(elapsed))] ").foregroundColor(.brand).bold()
                                 + Text(speech.partial).italic().foregroundColor(.subText)
                                 + Text(" ▍").foregroundColor(.brand))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            Color.clear.frame(height: 1).id("end")
                        }
                        .padding(16)
                    }
                    .background(Color.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.cardBorder, lineWidth: 1))
                    .onChange(of: lines.count) { _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
                    .onChange(of: speech.partial) { _ in proxy.scrollTo("end", anchor: .bottom) }
                }

                HStack(spacing: 12) {
                    Button {
                        if speech.listening { speech.stop() } else { Task { await speech.start(continuous: true) } }
                    } label: {
                        Label(speech.listening ? "일시정지" : (lines.isEmpty ? "시작" : "계속"),
                              systemImage: speech.listening ? "pause.fill" : "mic.fill")
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .overlay(Capsule().stroke(Color.brand, lineWidth: 1.5))
                    }
                    .disabled(saving)
                    Button { Task { await save() } } label: {
                        Text("종료 및 저장").bold()
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Color.brand).foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                    .disabled(saving)
                }
            }
            .padding(16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
            .background(Color.appBackground.ignoresSafeArea())
            .navigationTitle("회의 기록")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { if lines.isEmpty && speech.partial.isEmpty { close() } else { askDiscard = true } }
                }
            }
            .alert("기록 취소", isPresented: $askDiscard) {
                Button("나가기", role: .destructive) { close() }
                Button("계속 기록", role: .cancel) {}
            } message: {
                Text("저장하지 않은 회의 기록이 사라져요. 나갈까요?")
            }
        }
        .onAppear {
            speech.onFinal = { text in lines.append("[\(Fmt.duration(elapsed))] \(text)") }
        }
        .onReceive(ticker) { _ in if speech.listening { elapsed += 1 } }
        .onDisappear { speech.stop() }
    }

    private func close() {
        speech.stop()
        dismiss()
    }

    private func save() async {
        saving = true
        if speech.listening { speech.stop() }
        // 마지막 문장이 확정될 시간 (최대 2초)
        var waited = 0
        while !speech.partial.isEmpty && waited < 20 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            waited += 1
        }
        guard !lines.isEmpty else {
            saving = false
            speech.errorMessage = "기록된 내용이 없어요."
            return
        }
        if await model.addMeeting(title: title, transcript: lines.joined(separator: "\n"), durationSec: elapsed) != nil {
            dismiss()
        }
        saving = false
    }
}

// MARK: - 상세

struct MeetingDetailView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let meetingId: String
    @State private var summarizing = false
    @State private var error: String?
    @State private var askDelete = false
    @State private var findingActions = false

    private var meeting: Meeting? { model.meetings.first { $0.id == meetingId } }

    var body: some View {
        Group {
            if let meeting { content(meeting) } else { Text("회의록을 찾을 수 없어요").foregroundColor(.subText) }
        }
        .background(Color.appBackground.ignoresSafeArea())
        // 처음 열 때 회의 속 할 일·다음 일정을 한 번 찾아 둔다 (기기 안에서)
        .task(id: meetingId) {
            guard let m = meeting, m.actions == nil,
                  !m.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            findingActions = true
            await model.findMeetingActions(m)
            findingActions = false
        }
    }

    /// 요약 실행. AI 요약이 실패하면 무료 요약으로 대신한다.
    private func run(_ m: Meeting, ai: Bool) {
        Task {
            summarizing = true
            error = nil
            do {
                try await model.summarize(m, useAI: ai)
            } catch {
                if ai {
                    do {
                        try await model.summarize(m, useAI: false)
                        self.error = "AI 요약을 하지 못해 무료 요약으로 정리했어요. (\(error.localizedDescription))"
                    } catch {
                        self.error = error.localizedDescription
                    }
                } else {
                    self.error = error.localizedDescription
                }
            }
            summarizing = false
        }
    }

    private func shareText(_ m: Meeting) -> String {
        var t = "\(m.title)\n\(Fmt.dateTime.string(from: m.createdAt))\n\n"
        if let s = m.summary { t += s + "\n\n" }
        return t + "— 녹취록 —\n" + m.transcript
    }

    private func content(_ m: Meeting) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(Fmt.dateTime.string(from: m.createdAt)) · \(Fmt.duration(m.durationSec))")
                    .font(.subheadline).foregroundColor(.subText)

                // 요약 (무료, 기기 안에서 처리)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("요약").font(.headline)
                        Spacer()
                        if summarizing {
                            ProgressView()
                        } else {
                            if AISummary.isAvailable {
                                // AI 요약 (Apple Intelligence) + 무료 요약 선택
                                Menu {
                                    Button { run(m, ai: true) } label: { Label("AI 요약 (Apple Intelligence)", systemImage: "sparkles") }
                                    Button { run(m, ai: false) } label: { Label("무료 요약 (핵심 문장 추출)", systemImage: "text.alignleft") }
                                } label: {
                                    Label(m.summary == nil ? "AI 요약" : "다시 요약", systemImage: "sparkles")
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 12).padding(.vertical, 6)
                                        .background(Color.cardBackground)
                                        .clipShape(Capsule())
                                } primaryAction: {
                                    run(m, ai: true)
                                }
                            } else {
                                Button { run(m, ai: false) } label: {
                                    Label(m.summary == nil ? "요약하기" : "다시 요약", systemImage: "sparkles")
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 12).padding(.vertical, 6)
                                        .background(Color.cardBackground)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                    }
                    if let error { Text(error).font(.footnote).foregroundColor(.red) }
                    if let s = m.summary {
                        Text(s).textSelection(.enabled)
                    } else if error == nil && !summarizing {
                        Text(AISummary.isAvailable
                             ? "버튼을 누르면 Apple Intelligence 가 이 기기 안에서 무료로 정리해 드려요. (길게 누르면 무료 요약 선택)"
                             : "버튼을 누르면 논의 내용·결정 사항·할 일을 무료로 정리해 드려요.\n" + AISummary.unavailableReason)
                            .font(.footnote).foregroundColor(.subText)
                    }
                }
                .card(.brandContainer.opacity(0.6))

                // 회의에서 찾은 할 일 → 일정 · 메모 알림 · 메모
                if !m.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    MeetingActionsCard(meeting: m, finding: $findingActions)
                }

                Text("녹취록").font(.headline)
                TranscriptText(text: m.transcript).textSelection(.enabled)
            }
            .padding(16)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(m.title.isEmpty ? "회의록" : m.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                ShareLink(item: ShareText.meeting(m)) { Label("공유", systemImage: "square.and.arrow.up") }
                Button(role: .destructive) { askDelete = true } label: { Image(systemName: "trash") }
                    .accessibilityLabel("회의록 삭제")
            }
        }
        .alert("회의록 삭제", isPresented: $askDelete) {
            Button("삭제", role: .destructive) {
                Task { await model.deleteMeeting(m); dismiss() }
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("이 회의록을 삭제할까요? 되돌릴 수 없어요.")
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
