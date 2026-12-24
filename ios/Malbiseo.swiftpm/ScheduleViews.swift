import SwiftUI

/// 일정 탭: 달력에서 날짜 선택 → 그날 일정 목록, 완료 체크, 추가·수정
struct ScheduleTabView: View {
    @EnvironmentObject var model: AppModel
    @State private var day = Date()
    @State private var editing: Schedule?
    @State private var month = Date()

    private var items: [Schedule] { model.items(on: day) }

    /// 일정 위 응원 문구 (날마다 바뀐다)
    static let cheers: [String] = ["오늘도 화이팅!", "한 걸음씩, 오늘도 잘하고 있어요", "오늘 하루도 반짝이게", "차근차근, 오늘을 채워 봐요", "좋은 일이 생길 거예요", "작은 계획이 큰 하루를 만들어요", "오늘의 나를 응원해요", "천천히 해도 괜찮아요", "오늘도 멋진 하루 보내세요", "할 수 있어요, 오늘도!"]

    static func cheer() -> String {
        let n: Int = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 0
        return cheers[n % cheers.count]
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            TabScreen {
                ScreenHeader(title: "일정", subtitle: Self.cheer())

                // 목표 기록은 목표 탭의 목표 달력에서 본다. 여기는 일정만
                MonthCalendarView(day: $day, month: $month, schedules: model.schedules)
                    .card()
                    .padding(.horizontal, 16)

                HStack {
                    Text((Calendar.current.isDateInToday(day) ? "오늘 · \(Fmt.date.string(from: day))" : Fmt.date.string(from: day))
                         + (Holidays.of(day).map { " · \($0.full)" } ?? ""))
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
                    LazyVStack(alignment: .leading, spacing: 10) {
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

/// 달력: 일정이 있는 날은 날짜 아래에 제목을 최대 2개, 더 있으면 "+N" (안드로이드와 같은 모양)
struct MonthCalendarView: View {
    @Binding var day: Date
    @Binding var month: Date
    let schedules: [Schedule]
    var goals: [Goal] = []
    var goalLogs: [GoalLog] = []
    var goalView = false
    @State private var showYearMonth = false

    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "ko_KR")
        c.firstWeekday = 1
        return c
    }

    private var monthStart: Date {
        cal.date(from: cal.dateComponents([.year, .month], from: month)) ?? month
    }

    /// 6주 × 7일 칸. 이번 달이 아닌 칸은 nil
    private var cells: [Date?] {
        let offset = cal.component(.weekday, from: monthStart) - 1
        let days = cal.range(of: .day, in: .month, for: monthStart)?.count ?? 30
        return (0..<42).map { i in
            let d = i - offset
            return (0..<days).contains(d) ? cal.date(byAdding: .day, value: d, to: monthStart) : nil
        }
    }

    private var byDay: [Date: [Schedule]] {
        Dictionary(grouping: schedules.sorted { $0.startAt < $1.startAt }) { cal.startOfDay(for: $0.startAt) }
    }

    /// 날짜(yyyy-MM-dd) → 목표 요약
    private var goalByDay: [String: GoalCellInfo] {
        let byId = Dictionary(goals.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [String: GoalCellInfo] = [:]
        for l in goalLogs {
            guard let g = byId[l.goalId], GoalLogic.hasRecord(g, l) else { continue }
            var c = out[l.date] ?? GoalCellInfo()
            if g.isHabit { c.checked = true }
            else if GoalLogic.isLedger(g) && g.unit == "원" { c.money = (c.money ?? 0) + l.items.reduce(0) { $0 + $1.amount } }
            else { c.other = true }
            out[l.date] = c
        }
        return out
    }

    var body: some View {
        let groups = byDay
        let goalCells = goalByDay
        let goalStart = goals.map { GoalLogic.startDay($0) }.min()
        VStack(spacing: 6) {
            HStack {
                Button { move(-1) } label: { Image(systemName: "chevron.left").padding(8) }
                    .accessibilityLabel("이전 달")
                Spacer()
                // 제목을 누르면 연·월 고르기 (⌄ 가 눌러진다는 표시)
                Button { showYearMonth = true } label: {
                    HStack(spacing: 4) {
                        Text(String(cal.component(.year, from: monthStart)) + "년 " + String(cal.component(.month, from: monthStart)) + "월")
                            .font(.title3.bold()).foregroundColor(.primary)
                        Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundColor(.brand)
                    }
                }
                .accessibilityLabel(String(cal.component(.year, from: monthStart)) + "년 " + String(cal.component(.month, from: monthStart)) + "월, 연·월 고르기")
                Spacer()
                Button { move(1) } label: { Image(systemName: "chevron.right").padding(8) }
                    .accessibilityLabel("다음 달")
            }
            .foregroundColor(.brand)
            .padding(.bottom, 10)

            HStack(spacing: 0) {
                ForEach(Array(["일", "월", "화", "수", "목", "금", "토"].enumerated()), id: \.offset) { i, w in
                    Text(w).font(.caption).frame(maxWidth: .infinity)
                        .foregroundColor(i == 0 ? .red : (i == 6 ? .blue : .subText))
                }
            }

            let rows = cells.chunked(7).filter { $0.contains { $0 != nil } }
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { r in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { c in
                            if let d = rows[r][c] {
                                dayCell(d, col: c, items: groups[cal.startOfDay(for: d)] ?? [],
                                        goal: goalCells[GoalLogic.key(d)], goalStart: goalStart)
                            } else {
                                Color.clear.frame(maxWidth: .infinity, minHeight: 62)
                            }
                        }
                    }
                }
            }
        }
        .gesture(DragGesture(minimumDistance: 30).onEnded { v in
            if v.translation.width < -60 { move(1) } else if v.translation.width > 60 { move(-1) }
        })
        .sheet(isPresented: $showYearMonth) { YearMonthSheet(month: $month, day: $day) }
        .onAppear { month = day }
        .onChange(of: day) { new in
            if !cal.isDate(new, equalTo: month, toGranularity: .month) { month = new }
        }
    }

    private func move(_ delta: Int) {
        withAnimation(.easeInOut(duration: 0.2)) {
            month = cal.date(byAdding: .month, value: delta, to: monthStart) ?? month
        }
    }

    private func dayCell(_ d: Date, col: Int, items: [Schedule], goal: GoalCellInfo?, goalStart: Int64?) -> some View {
        let selected = cal.isDate(d, inSameDayAs: day)
        let empty = goal == nil && goalStart != nil && d <= Date() && GoalLogic.epochDay(d) >= (goalStart ?? 0)
        let today = cal.isDateInToday(d)
        let holiday = Holidays.of(d)
        // 공휴일 이름을 먼저 보여주고, 그만큼 일정 제목은 하나 덜 보여준다
        let shown = holiday == nil ? 2 : 1
        return Button { day = d } label: {
            VStack(spacing: 2) {
                Text("\(cal.component(.day, from: d))")
                    .font(.footnote.weight(selected || today ? .bold : .regular))
                    .foregroundColor(selected ? .white : (col == 0 || holiday != nil ? .red : (col == 6 ? .blue : .primary)))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(selected ? Color.brand : Color.clear))
                    .overlay(Circle().stroke(today && !selected ? Color.brand : Color.clear, lineWidth: 1.5))
                if let h = holiday {
                    Text(h.short).font(.system(size: 9)).lineLimit(1).foregroundColor(.red)
                }
                if goalView {
                    if let v = goal?.money {
                        Text(GoalLogic.compact(v)).font(.system(size: 9, weight: .bold)).lineLimit(1)
                            .minimumScaleFactor(0.7).foregroundColor(ledgerColor(v))
                    }
                    if goal?.checked == true { Text("✓").font(.system(size: 10, weight: .bold)).foregroundColor(.green) }
                    if let g = goal, g.other, g.money == nil, !g.checked { Text("•").font(.system(size: 11)).foregroundColor(.brand) }
                    if empty { Text("·").font(.system(size: 11)).foregroundColor(.subText) }
                } else {
                ForEach(items.prefix(shown)) { s in
                    Text(s.title)
                        .font(.system(size: 9))
                        .lineLimit(1)
                        .strikethrough(s.done)
                        .foregroundColor(s.done ? .subText : .primary)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 1)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Color.accentAmber.opacity(s.done ? 0.1 : 0.22)))
                }
                if items.count > shown {
                    Text("+\(items.count - shown)").font(.system(size: 9)).foregroundColor(.subText)
                }
                }
                Spacer(minLength: 0)
            }
            .overlay(alignment: .topTrailing) {
                // 일정 보기에서는 목표를 기록한 날에 작은 깃발
                if !goalView && goal != nil { Text("🚩").font(.system(size: 8)).padding(.top, 1).padding(.trailing, 2) }
            }
            .padding(.top, 3)
            .padding(.horizontal, 1)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .top)
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.brandContainer : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(cal.component(.month, from: d))월 \(cal.component(.day, from: d))일\(holiday.map { ", \($0.full)" } ?? ""), 일정 \(items.count)개")
    }
}

/// 날짜를 눌렀을 때 보이는 목표 기록 한 건
struct DayGoal: Identifiable {
    let goal: Goal
    let log: GoalLog
    var id: String { log.id }
}

/// 달력 칸에 보일 목표 요약
struct GoalCellInfo {
    /// 저축(원) 목표들의 그날 합계
    var money: Double?
    /// 매일 체크를 한 날
    var checked = false
    /// 그 밖의 기록 (체중 등)
    var other = false
}

private extension Array {
    func chunked(_ n: Int) -> [[Element]] {
        stride(from: 0, to: count, by: n).map { Array(self[$0..<Swift.min($0 + n, count)]) }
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
        return t + "\n말비서에서 보냄 · malbiseo.kr/app"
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

/// 달력 제목을 눌렀을 때: 연·월 두 줄 휠로 골라 이동
struct YearMonthSheet: View {
    @Binding var month: Date
    @Binding var day: Date
    @Environment(\.dismiss) private var dismiss
    @State private var year = 2026
    @State private var mon = 1

    var body: some View {
        let years: [Int] = Array((Calendar.current.component(.year, from: Date()) - 10)...(Calendar.current.component(.year, from: Date()) + 10))
        NavigationStack {
            VStack(spacing: 16) {
                HStack(spacing: 0) {
                    Picker("연도", selection: $year) {
                        ForEach(years, id: \.self) { y in Text(String(y) + "년").tag(y) }
                    }
                    .pickerStyle(.wheel)
                    Picker("월", selection: $mon) {
                        ForEach(1...12, id: \.self) { m in Text(String(m) + "월").tag(m) }
                    }
                    .pickerStyle(.wheel)
                }
                Button {
                    if let d = Calendar.current.date(from: DateComponents(year: year, month: mon, day: 1)) {
                        withAnimation { month = d }
                    }
                    dismiss()
                } label: {
                    Text(String(year) + "년 " + String(mon) + "월로 이동").font(.headline)
                        .frame(maxWidth: .infinity).padding(.vertical, 13)
                        .background(Color.brand).foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .padding(.horizontal, 20)
            }
            .navigationTitle("연·월 고르기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("오늘") {
                        day = Date()
                        month = Date()
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear {
            year = Calendar.current.component(.year, from: month)
            mon = Calendar.current.component(.month, from: month)
        }
    }
}
