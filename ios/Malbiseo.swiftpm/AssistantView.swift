import SwiftUI

struct ChatMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let fromUser: Bool
}

/// 비서 탭: 안드로이드와 같은 대화 화면
/// 머리글 → 오늘 일정 카드 → 말풍선 → 빠른 명령 → 입력창
struct AssistantView: View {
    @EnvironmentObject var model: AppModel
    @Binding var tab: AppTab
    @State private var input = ""
    @StateObject private var speech = SpeechRecorder()

    private let quickCommands = ["오늘 일정", "내일 일정", "회의 시작", "메모", "지금 몇 시야"]

    private var today: [Schedule] { model.items(on: Date()) }
    private var next: Schedule? { today.first { !$0.done && $0.startAt >= Date() } }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                ScreenHeader(title: model.userName.isEmpty ? "말비서" : "\(model.userName)님",
                             subtitle: "\(Fmt.date.string(from: Date())) · \(Fmt.greeting())")
                todayCard.padding(.horizontal, 16)
            }
            .frame(maxWidth: 900)

            // 말풍선
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(model.chat) { msg in Bubble(message: msg).id(msg.id) }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .frame(maxWidth: 900)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: model.chat.count) { _ in
                    if let last = model.chat.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }

            // 빠른 명령
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickCommands, id: \.self) { cmd in
                        Button { send(cmd) } label: {
                            Text(cmd)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(Color.cardBackground)
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(Color.cardBorder, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            .frame(maxWidth: 900)
            .padding(.bottom, 8)

            if speech.listening || !speech.partial.isEmpty {
                Text("듣는 중… \(speech.partial)")
                    .font(.footnote).foregroundColor(.brand)
                    .frame(maxWidth: 900, alignment: .leading)
                    .padding(.horizontal, 16).padding(.bottom, 6)
            }
            if let e = speech.errorMessage {
                Text(e).font(.footnote).foregroundColor(.red)
                    .frame(maxWidth: 900, alignment: .leading)
                    .padding(.horizontal, 16).padding(.bottom, 6)
            }

            // 입력창
            HStack(spacing: 8) {
                TextField("말비서에게 부탁하기", text: $input)
                    .onSubmit { send(input) }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(Color.cardBackground)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Color.cardBorder, lineWidth: 1))
                Button {
                    if !input.trimmingCharacters(in: .whitespaces).isEmpty { send(input) }
                    else if speech.listening { speech.stop() }
                    else { Task { await speech.start(continuous: false) } }
                } label: {
                    Image(systemName: !input.trimmingCharacters(in: .whitespaces).isEmpty ? "arrow.up"
                          : (speech.listening ? "stop.fill" : "mic.fill"))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 46, height: 46)
                        .background(Color.brand)
                        .clipShape(Circle())
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
            .frame(maxWidth: 900)
        }
        .frame(maxWidth: .infinity)
        .background(Color.appBackground.ignoresSafeArea())
        .onAppear {
            speech.onFinal = { text in send(text) }
            if model.chat.isEmpty {
                model.chat.append(ChatMessage(text: greetingText(), fromUser: false))
            }
        }
        .onChange(of: model.userName) { _ in
            // 이름이 늦게 들어오면 대화가 없는 인사말만 새 이름으로 바꾼다 (안드로이드와 같은 동작)
            if model.chat.count == 1, model.chat.first?.fromUser == false {
                model.chat = [ChatMessage(text: greetingText(), fromUser: false)]
            }
        }
    }

    // 안드로이드와 같은 오늘 일정 카드
    private var todayCard: some View {
        Button { tab = .schedule } label: {
            HStack(spacing: 12) {
                IconTile(systemName: "calendar", tint: .white, background: .brand)
                VStack(alignment: .leading, spacing: 2) {
                    Text(today.isEmpty ? "오늘은 일정이 없어요"
                         : "오늘 일정 \(today.count)개 · 완료 \(today.filter { $0.done }.count)개")
                        .font(.subheadline.weight(.semibold)).foregroundColor(.onBrandContainer)
                    Text(next.map { "다음 · \(Fmt.time.string(from: $0.startAt)) \($0.title)" } ?? "여유로운 하루 보내세요")
                        .font(.subheadline).foregroundColor(.onBrandContainer.opacity(0.8)).lineLimit(1)
                }
                Spacer()
            }
            .card(.brandContainer)
        }
        .buttonStyle(.plain)
    }

    private func greetingText() -> String {
        let tail = "무엇을 도와드릴까요? 마이크를 누르고 편하게 말씀해 주세요."
        let n = model.userName
        return (n.isEmpty || n == "회원" || n.contains("@")) ? tail : "\(n)님, \(tail)"
    }

    private func send(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        input = ""
        model.chat.append(ChatMessage(text: text, fromUser: true))
        Task {
            let reply = await handle(text)
            model.chat.append(ChatMessage(text: reply, fromUser: false))
        }
    }

    /// 안드로이드 CommandHandler 의 주요 명령 (일정 추가·음성은 다음 단계)
    private func handle(_ cmd: String) async -> String {
        // "메모" → 메모 탭, "메모 우유 사기" → 바로 저장
        if cmd.hasPrefix("메모") {
            var content = String(cmd.dropFirst(2)).trimmingCharacters(in: CharacterSet(charactersIn: " :,"))
            for p in ["해줘", "해 줘"] where content.hasPrefix(p) {
                content = String(content.dropFirst(p.count)).trimmingCharacters(in: .whitespaces)
            }
            if content.isEmpty {
                tab = .memos
                return "메모 화면으로 이동할게요."
            }
            return await model.addMemo(content) ? "메모했어요: \"\(content)\"" : "메모를 저장하지 못했어요. 잠시 후 다시 시도해 주세요."
        }

        if cmd.contains("회의") {
            tab = .meetings
            if cmd.contains("시작") || cmd.contains("녹음") || cmd.contains("기록") {
                model.openRecorder = true
                return "회의 기록을 시작할게요."
            }
            return "회의록 목록으로 이동할게요."
        }

        if cmd.contains("일정") || cmd.contains("스케줄") {
            if ["추가", "등록", "잡아", "넣어"].contains(where: { cmd.contains($0) }) {
                tab = .schedule
                model.openNewSchedule = true
                return "일정 추가 화면을 열게요. 제목과 시간을 정해 주세요."
            }
            let day: Date?
            if cmd.contains("오늘") { day = Date() }
            else if cmd.contains("내일") { day = Calendar.current.date(byAdding: .day, value: 1, to: Date()) }
            else { day = nil }
            guard let day else {
                tab = .schedule
                return "일정 화면으로 이동할게요."
            }
            let label = Calendar.current.isDateInToday(day) ? "오늘" : "내일"
            let list = model.items(on: day)
            if list.isEmpty { return "\(label) 일정은 없어요." }
            return "\(label) 일정 \(list.count)개:\n" + list.map {
                "• \(Fmt.time.string(from: $0.startAt)) \($0.title)" + ($0.done ? " (완료)" : "")
            }.joined(separator: "\n")
        }

        if cmd.contains("안녕") { return "안녕하세요! 무엇을 도와드릴까요?" }

        if cmd.contains("시간") || cmd.contains("몇 시") {
            return "현재 시간은 \(Fmt.clock.string(from: Date())) 입니다."
        }

        if cmd.contains("날짜") || cmd.contains("며칠") || cmd.contains("무슨 요일") {
            return "오늘은 \(Fmt.fullDate.string(from: Date())) 입니다."
        }

        return """
        아직 이해하지 못했어요. 이렇게 말해 보세요:
        • "메모 내일 우유 사기"
        • "오늘 일정" / "내일 일정"
        • "회의 시작"
        • "지금 몇 시야"
        """
    }
}

/// 말풍선: 사용자는 오른쪽 보라색, 비서는 왼쪽 카드 + "말" 아이콘
struct Bubble: View {
    let message: ChatMessage

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.fromUser {
                Spacer(minLength: 60)
                Text(message.text)
                    .foregroundColor(.white)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color.brand)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                Text("말")
                    .font(.caption.bold())
                    .foregroundColor(.white)
                    .frame(width: 28, height: 28)
                    .background(Color.brand)
                    .clipShape(Circle())
                Text(message.text)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.cardBorder, lineWidth: 1))
                    .textSelection(.enabled)
                Spacer(minLength: 60)
            }
        }
    }
}
