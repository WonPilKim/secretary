import SwiftUI

/// 일정 탭: 달력에서 날짜 선택 → 그날 일정 목록, 완료 체크, 추가·수정
struct ScheduleTabView: View {
    @EnvironmentObject var model: AppModel
    @State private var day = Date()
    @State private var editing: Schedule?

    private var items: [Schedule] { model.items(on: day) }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            TabScreen {
                ScreenHeader(title: "일정", subtitle: Fmt.year.string(from: day))

                DatePicker("날짜", selection: $day, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .environment(\.locale, Locale(identifier: "ko_KR"))
                    .card()
                    .padding(.horizontal, 16)

                HStack {
                    Text(Calendar.current.isDateInToday(day) ? "오늘 · \(Fmt.date.string(from: day))" : Fmt.date.string(from: day))
                        .font(.headline)
                    Spacer()
                    if !items.isEmpty {
                        Text("\(items.filter { $0.done }.count)/\(items.count) 완료").font(.caption).foregroundColor(.subText)
                        Menu {
                            ShareLink(item: ShareText.day(day, items)) {
                                Label("이 날 일정 모두 공유", systemImage: "square.and.arrow.up")
                            }
                            ShareLink(item: IcsFile.url(for: items, name: "malbiseo_\(Fmt.dateTime.string(from: day).prefix(10))")) {
                                Label("이 날 일정 모두 캘린더로", systemImage: "calendar.badge.plus")
                            }
                        } label: {
                            Image(systemName: "square.and.arrow.up").font(.subheadline.weight(.semibold))
                                .accessibilityLabel("이 날 일정 공유")
                        }
                    }
                    if !Calendar.current.isDateInToday(day) {
                        Button("오늘") { day = Date() }.font(.subheadline)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)

                if items.isEmpty {
                    EmptyStateView(systemName: "calendar.badge.plus", title: "일정이 없어요",
                                   message: "오른쪽 아래 ＋ 버튼을 눌러 이 날의 일정을 추가하세요")
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(items) { s in
                            ScheduleRow(item: s).onTapGesture { editing = s }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 72)
                }
            }

            Button { model.openNewSchedule = true } label: {
                Label("일정 추가", systemImage: "plus")
                    .font(.headline)
                    .padding(.horizontal, 20).padding(.vertical, 14)
                    .background(Color.brand)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
            }
            .padding(20)
        }
        .sheet(item: $editing) { s in ScheduleEditView(existing: s, day: s.startAt) }
        .sheet(isPresented: $model.openNewSchedule) { ScheduleEditView(existing: nil, day: day) }
    }
}

struct ScheduleRow: View {
    @EnvironmentObject var model: AppModel
    let item: Schedule

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Fmt.time.string(from: item.startAt).components(separatedBy: " ").first ?? "")
                    .font(.caption2).foregroundColor(.subText)
                Text(Fmt.time.string(from: item.startAt).components(separatedBy: " ").last ?? "")
                    .font(.headline).foregroundColor(item.done ? .subText : .primary)
            }
            .frame(width: 58, alignment: .leading)

            RoundedRectangle(cornerRadius: 2)
                .fill(item.done ? Color.cardBorder : Color.brand)
                .frame(width: 4, height: 40)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.headline)
                    .strikethrough(item.done)
                    .foregroundColor(item.done ? .subText : .primary)
                    .lineLimit(1)
                let meta = ([item.remindBeforeMin >= 0 ? "🔔 \(Reminders.label(item.remindBeforeMin))" : nil,
                             item.note.isEmpty ? nil : item.note] as [String?]).compactMap { $0 }.joined(separator: " · ")
                if !meta.isEmpty {
                    Text(meta).font(.caption).foregroundColor(.subText).lineLimit(1)
                }
            }
            Spacer()
            Button {
                Task { await model.toggleDone(item) }
            } label: {
                Image(systemName: item.done ? "checkmark.square.fill" : "square")
                    .font(.title2)
                    .foregroundColor(item.done ? .brand : .subText)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(item.title) 완료")
            .accessibilityValue(item.done ? "완료됨" : "안 함")
            Menu {
                ShareLink(item: ShareText.schedule(item)) { Label("공유 (카카오톡 등)", systemImage: "square.and.arrow.up") }
                ShareLink(item: IcsFile.url(for: [item], name: "malbiseo_\(item.id)")) {
                    Label("캘린더에 추가", systemImage: "calendar.badge.plus")
                }
            } label: {
                Image(systemName: "ellipsis").foregroundColor(.subText).padding(8)
                    .accessibilityLabel("일정 메뉴")
            }
        }
        .contentShape(Rectangle())
        .card()
    }
}

// MARK: - 일정 추가 / 수정

struct ScheduleEditView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let existing: Schedule?

    @State private var title: String
    @State private var note: String
    @State private var start: Date
    @State private var remind: Int
    @State private var saving = false
    @State private var error: String?
    @State private var askDelete = false
    @StateObject private var speech = SpeechRecorder()
    /// 음성으로 날짜·시간을 맞췄을 때 보여주는 안내
    @State private var voiceNote: String?

    init(existing: Schedule?, day: Date) {
        self.existing = existing
        _title = State(initialValue: existing?.title ?? "")
        _note = State(initialValue: existing?.note ?? "")
        _remind = State(initialValue: existing?.remindBeforeMin ?? 10)
        if let e = existing {
            _start = State(initialValue: e.startAt)
        } else {
            // 기본: 고른 날짜의 다음 정시
            let cal = Calendar.current
            let nextHour = (cal.component(.hour, from: Date()) + 1) % 24
            let d = cal.date(bySettingHour: nextHour, minute: 0, second: 0, of: day) ?? day
            _start = State(initialValue: d)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("일정 제목", text: $title)
                        Button {
                            if speech.listening { speech.stop() } else { Task { await speech.start(continuous: false) } }
                        } label: {
                            Image(systemName: speech.listening ? "stop.fill" : "mic.fill").foregroundColor(.brand)
                                .accessibilityLabel(speech.listening ? "그만 듣기" : "말로 입력하기")
                        }
                        .buttonStyle(.plain)
                    }
                    if speech.listening {
                        Text("듣는 중… \(speech.partial)").font(.footnote).foregroundColor(.brand)
                    }
                    if let n = voiceNote { Text(n).font(.footnote).foregroundColor(.brand) }
                    if let e = speech.errorMessage { Text(e).font(.footnote).foregroundColor(.red) }
                } footer: {
                    Text("🎤 날짜·시간·제목을 한 번에 말하면 모두 채워져요. 끝에 \"저장\"이라고 하면 바로 저장돼요.\n예: \"내일 오후 3시 치과 예약 저장\"")
                }

                Section {
                    DatePicker("날짜와 시간", selection: $start)
                        .environment(\.locale, Locale(identifier: "ko_KR"))
                    Picker("알림", selection: $remind) {
                        ForEach(Reminders.options, id: \.0) { opt in Text(opt.1).tag(opt.0) }
                    }
                }

                Section("메모 (선택)") {
                    TextEditor(text: $note).frame(minHeight: 100)
                }

                if let error { Text(error).foregroundColor(.red) }

                if existing != nil {
                    Section {
                        ShareLink(item: shareText) { Label("공유 (카카오톡 등)", systemImage: "square.and.arrow.up") }
                        Button(role: .destructive) { askDelete = true } label: { Label("일정 삭제", systemImage: "trash") }
                    }
                }
            }
            .navigationTitle(existing == nil ? "일정 추가" : "일정 수정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "저장 중…" : "저장") { Task { await save() } }.disabled(saving)
                }
            }
            .alert("일정 삭제", isPresented: $askDelete) {
                Button("삭제", role: .destructive) {
                    if let e = existing { Task { await model.deleteSchedule(e); dismiss() } }
                }
                Button("취소", role: .cancel) {}
            } message: {
                Text("이 일정을 삭제할까요?")
            }
        }
        .onAppear {
            speech.onFinal = { text in applyVoice(text) }
            // "… 저장"으로 끝나면 채운 뒤 바로 저장
            speech.onSaveWord = { text in
                if !text.isEmpty { applyVoice(text) }
                Task { await save() }
            }
        }
        .onDisappear { speech.stop() }
    }

    /// "내일 오후 3시 치과 예약" → 날짜·시간은 달력에, 나머지는 제목에
    private func applyVoice(_ text: String) {
        let r = ScheduleParser.parse(text)
        guard r.hasWhen else { title = text; voiceNote = nil; return }
        if let t = r.title { title = t }
        let cal = Calendar.current
        let day = r.day ?? cal.startOfDay(for: start)              // 날짜를 안 말하면 고른 날짜 그대로
        let hour = r.hour ?? cal.component(.hour, from: start)      // 시간을 안 말하면 지금 시간 그대로
        let minute = r.hour == nil ? cal.component(.minute, from: start) : (r.minute ?? 0)
        if let d = cal.date(bySettingHour: hour, minute: minute, second: 0, of: day) { start = d }
        voiceNote = "날짜·시간을 \(Fmt.date.string(from: start)) \(Fmt.time.string(from: start))(으)로 맞췄어요."
    }

    private var shareText: String {
        var t = "[일정] \(title)\n일시: \(Fmt.date.string(from: start)) \(Fmt.time.string(from: start))\n"
        if !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { t += "메모: \(note)\n" }
        return t + "\n말비서에서 보냄 · malbiseo.kr"
    }

    private func save() async {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { error = "제목을 입력해 주세요."; return }
        saving = true
        let item = Schedule(id: existing?.id ?? FirebaseREST.newId(), title: t,
                            note: note.trimmingCharacters(in: .whitespacesAndNewlines), startAt: start,
                            remindBeforeMin: remind, done: existing?.done ?? false)
        if await model.saveSchedule(item) { dismiss() } else { error = model.errorMessage ?? "저장하지 못했어요." }
        saving = false
    }
}
