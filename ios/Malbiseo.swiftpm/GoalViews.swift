import SwiftUI

/// 목표 탭: 목표 목록(진행률·오늘 기록), 새 목표, 상세·기록 (안드로이드 GoalScreens 와 같은 구성)
struct GoalTabView: View {
    @EnvironmentObject var model: AppModel
    @State private var opened: Goal?
    @State private var recordFor: Goal?
    @State private var recordText = ""
    @State private var editing: Goal?
    @State private var goalToDelete: Goal?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            TabScreen {
                ScreenHeader(title: "목표", subtitle: "매일 조금씩, 꾸준히")

                if model.loading && model.goals.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
                } else if model.goals.isEmpty {
                    EmptyStateView(systemName: "flag",
                                   title: "아직 목표가 없어요",
                                   message: "오른쪽 아래 버튼으로 목표를 만들어 보세요.\n예: 2년 안에 1억 모으기, 체중 65kg, 매일 운동하기")
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(model.goals) { g in
                            GoalCard(goal: g, logs: model.goalLogs,
                                     onOpen: { opened = g },
                                     onEdit: { editing = g },
                                     onDelete: { goalToDelete = g },
                                     onQuick: {
                                         if g.isHabit {
                                             let done = GoalLogic.progress(g, model.goalLogs).loggedToday
                                             Task { await model.setHabit(g, done: !done) }
                                         } else {
                                             recordText = ""
                                             recordFor = g
                                         }
                                     })
                        }
                        Text("🎤 비서에게 \"오늘 5만 원 저축했어\", \"운동했어\", \"몸무게 72키로\"처럼 말해도 기록돼요.")
                            .font(.footnote).foregroundColor(.subText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 110)
                }
            }

            Button { model.openNewGoal = true } label: {
                Label("목표", systemImage: "plus")
                    .font(.headline)
                    .padding(.horizontal, 20).padding(.vertical, 14)
                    .background(Color.brand)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
            }
            .accessibilityLabel("목표 만들기")
            .padding(20)
        }
        .sheet(isPresented: $model.openNewGoal) { GoalEditView(goal: nil) }
        .sheet(item: $opened) { g in GoalDetailView(goalId: g.id) }
        .sheet(item: $editing) { g in GoalEditView(goal: g) }
        .alert("목표 삭제", isPresented: Binding(get: { goalToDelete != nil }, set: { if !$0 { goalToDelete = nil } })) {
            Button("삭제", role: .destructive) {
                if let g = goalToDelete { Task { await model.deleteGoal(g) } }
                goalToDelete = nil
            }
            Button("취소", role: .cancel) { goalToDelete = nil }
        } message: {
            if let g = goalToDelete { Text("\"\(g.title)\" 목표와 지금까지의 기록을 모두 지울까요?") }
        }
        .sheet(item: $recordFor) { g in QuickRecordSheet(goal: g) }
    }
}

/// 목록에서 [기록]을 눌렀을 때 뜨는 작은 창. 알림창 입력칸은 쉼표를 넣을 수 없어서 따로 만든다.
struct QuickRecordSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let goal: Goal
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let p = GoalLogic.progress(goal, model.goalLogs)
        let v = GoalLogic.parseNumber(text)
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text(GoalNumberText.label(goal)).font(.subheadline).foregroundColor(.subText)
                AmountInput(placeholder: goal.unit == "원" ? "예: 50,000" : "예: 72.5", text: $text, unit: goal.unit)
                    .font(.title2.weight(.bold))
                    .focused($focused)
                    .padding(12)
                    .background(Color.brandContainer.opacity(0.35))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(v.map { "= \(GoalLogic.preview($0, goal.unit))" } ?? " ")
                    .font(.footnote).foregroundColor(.subText)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                if let pace = GoalLogic.pace(goal, p) {
                    Text("💡 \(pace)").font(.footnote.weight(.semibold)).foregroundColor(.brand)
                }
                Button {
                    guard let v else { return }
                    Task {
                        await model.recordNumber(goal, input: v)
                        dismiss()
                    }
                } label: {
                    Text("기록하기").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(.brand)
                .disabled(v == nil)
                Spacer(minLength: 0)
            }
            .padding(20)
            .navigationTitle(goal.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } } }
        }
        .presentationDetents([.medium])
        .onAppear { focused = true }
    }
}

enum GoalNumberText {
    static func label(_ g: Goal) -> String { GoalLogic.todayLabel(g) }
}

/// 숫자 입력칸: 원이면 천 단위 쉼표를 자동으로 넣고, 단위는 칸 오른쪽 끝에 붙인다
struct AmountInput: View {
    let placeholder: String
    @Binding var text: String
    let unit: String
    var trailing = true

    var body: some View {
        HStack(spacing: 6) {
            TextField(placeholder, text: $text)
                .keyboardType(unit == "원" ? .numberPad : .decimalPad)
                .multilineTextAlignment(trailing ? .trailing : .leading)
                .onChange(of: text) { new in
                    guard unit == "원" else { return }
                    let f = GoalLogic.formatInput(new)
                    if f != new { text = f }
                }
            if !unit.isEmpty { Text(unit).foregroundColor(.subText) }
        }
    }
}

struct GoalCard: View {
    let goal: Goal
    let logs: [GoalLog]
    let onOpen: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onQuick: () -> Void

    var body: some View {
        let p = GoalLogic.progress(goal, logs)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Button(action: onOpen) {
                    Text(goal.title).font(.headline).foregroundColor(.primary)
                        .multilineTextAlignment(.leading).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if let d = GoalLogic.dDay(goal) { Pill(text: d) }
                Menu {
                    Button { onEdit() } label: { Label("수정", systemImage: "pencil") }
                    Button(role: .destructive) { onDelete() } label: { Label("삭제", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis").foregroundColor(.subText)
                        .frame(width: 32, height: 24).contentShape(Rectangle())
                }
                .accessibilityLabel("목표 메뉴")
            }
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 8) {
                    if !goal.isHabit || goal.target > 0 { GoalProgressBar(ratio: p.ratio) }
                    if goal.isHabit { GoalDaysRow(goal: goal, logs: logs, days: 7) }
                    Text(GoalLogic.summary(goal, p)).font(.subheadline).foregroundColor(.subText)
                    if let pace = GoalLogic.pace(goal, p) {
                        Text("💡 \(pace)").font(.footnote.weight(.semibold)).foregroundColor(.brand)
                    } else if GoalLogic.needsDeadline(goal) {
                        Text("기한을 정하면 하루에 얼마씩 하면 되는지 알려 드려요 (⋯ → 수정)")
                            .font(.footnote).foregroundColor(.subText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack {
                Text(p.loggedToday ? "✓ 오늘 기록했어요" : "오늘 아직 기록 안 했어요")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(p.loggedToday ? .brand : .subText)
                Spacer()
                Button(action: onQuick) {
                    Text(!goal.isHabit ? "기록" : (p.loggedToday ? "체크 취소" : "오늘 했어요"))
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Color.brandContainer)
                        .foregroundColor(.onBrandContainer)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .card()
    }
}

struct GoalProgressBar: View {
    let ratio: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.cardBorder)
                Capsule().fill(Color.brand).frame(width: max(0, min(1, ratio)) * geo.size.width)
            }
        }
        .frame(height: 8)
        .accessibilityElement()
        .accessibilityLabel("진행률")
        .accessibilityValue("\(Int(ratio * 100))퍼센트")
    }
}

/// 매일 체크 목표: 최근 며칠 동그라미 (한 날은 채움)
struct GoalDaysRow: View {
    let goal: Goal
    let logs: [GoalLog]
    let days: Int

    private static let weekday: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "E"
        return f
    }()

    var body: some View {
        let done = Set(logs.filter { $0.goalId == goal.id && $0.done }.map { $0.date })
        let cal = Calendar.current
        HStack(spacing: 6) {
            ForEach((0..<days).reversed(), id: \.self) { i in
                let d = cal.date(byAdding: .day, value: -i, to: Date()) ?? Date()
                let on = done.contains(GoalLogic.key(d))
                VStack(spacing: 2) {
                    ZStack {
                        Circle().fill(on ? Color.brand : Color.cardBorder).frame(width: 26, height: 26)
                        if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundColor(.white) }
                    }
                    Text(Self.weekday.string(from: d)).font(.system(size: 10))
                        .foregroundColor(i == 0 ? .brand : .subText)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Fmt.date.string(from: d)) \(on ? "했어요" : "안 했어요")")
            }
        }
    }
}

// MARK: 상세

struct GoalDetailView: View {
    let goalId: String
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var showEdit = false
    @State private var amountText = ""
    @State private var note = ""
    @State private var toDelete: GoalLog?
    @State private var askDeleteGoal = false

    private var goal: Goal? { model.goals.first { $0.id == goalId } }

    var body: some View {
        NavigationStack {
            Group {
                if let g = goal { content(g) } else { Text("목표를 찾을 수 없어요.").foregroundColor(.subText) }
            }
            .background(Color.appBackground.ignoresSafeArea())
            .navigationTitle(goal?.title ?? "목표")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { askDeleteGoal = true } label: { Image(systemName: "trash") }
                        .accessibilityLabel("목표 삭제")
                        .disabled(goal == nil)
                    Button("수정") { showEdit = true }.disabled(goal == nil)
                }
            }
            .alert("목표 삭제", isPresented: $askDeleteGoal) {
                Button("삭제", role: .destructive) {
                    if let g = goal {
                        Task {
                            await model.deleteGoal(g)
                            dismiss()
                        }
                    }
                }
                Button("취소", role: .cancel) {}
            } message: {
                Text("이 목표와 지금까지의 기록을 모두 지울까요?")
            }
            .sheet(isPresented: $showEdit) {
                if let g = goal { GoalEditView(goal: g, onDeleted: { dismiss() }) }
            }
            .alert("기록 삭제", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } })) {
                Button("삭제", role: .destructive) {
                    if let l = toDelete { Task { await model.deleteGoalLog(l) } }
                    toDelete = nil
                }
                Button("취소", role: .cancel) { toDelete = nil }
            } message: {
                if let l = toDelete { Text("\(dayLabel(l.date)) 기록을 지울까요?") }
            }
            .onAppear { note = goal.flatMap { model.todayLog($0)?.note } ?? "" }
        }
    }

    private func dayLabel(_ key: String) -> String {
        GoalLogic.date(fromKey: key).map { Fmt.date.string(from: $0) } ?? key
    }

    @ViewBuilder
    private func content(_ g: Goal) -> some View {
        let p = GoalLogic.progress(g, model.goalLogs)
        let logs = model.goalLogs.filter { $0.goalId == g.id }.sorted { $0.date > $1.date }
        let today = model.todayLog(g)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // 진행 상황
                VStack(alignment: .leading, spacing: 8) {
                    Text(g.isHabit && g.target <= 0 ? "🔥 \(p.streak)일 연속" : "\(Int(p.ratio * 100))%")
                        .font(.system(size: 34, weight: .bold)).foregroundColor(.brand)
                    if !g.isHabit || g.target > 0 { GoalProgressBar(ratio: p.ratio) }
                    Text(GoalLogic.summary(g, p)).font(.subheadline)
                    if let r = GoalLogic.remaining(g, p) { Text(r).font(.subheadline).foregroundColor(.brand) }
                    if let pace = GoalLogic.pace(g, p) {
                        Text("💡 \(pace)").font(.subheadline.weight(.bold)).foregroundColor(.brand)
                    }
                    Text(periodText(g)).font(.footnote).foregroundColor(.subText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16).card()

                // 오늘 기록
                VStack(alignment: .leading, spacing: 10) {
                    Text("오늘 기록").font(.headline)
                    if g.isHabit {
                        let done = today?.done == true
                        Button {
                            Task { await model.setHabit(g, done: !done, note: note.trimmingCharacters(in: .whitespaces)) }
                        } label: {
                            Label(done ? "오늘 했어요 ✓ (누르면 취소)" : "오늘 했어요", systemImage: "checkmark")
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                                .background(done ? Color.brandContainer : Color.brand)
                                .foregroundColor(done ? .onBrandContainer : .white)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        HStack {
                            TextField("한 줄 메모 (선택)", text: $note).textFieldStyle(.roundedBorder)
                            if note.trimmingCharacters(in: .whitespaces) != (today?.note ?? "") {
                                Button("저장") {
                                    Task { await model.setHabit(g, done: done, note: note.trimmingCharacters(in: .whitespaces)) }
                                }
                            }
                        }
                    } else {
                        if let v = today?.value {
                            Text((g.cumulative ? "오늘 지금까지 +" : "오늘 기록: ") + GoalLogic.amount(v, g.unit))
                                .font(.subheadline).foregroundColor(.brand)
                        }
                        AmountInput(placeholder: GoalLogic.todayLabel(g), text: $amountText,
                                    unit: g.unit, trailing: false)
                            .textFieldStyle(.roundedBorder)
                        if let v = GoalLogic.parseNumber(amountText) {
                            Text("= \(GoalLogic.preview(v, g.unit))").font(.caption).foregroundColor(.subText)
                        }
                        TextField("한 줄 메모 (선택)", text: $note).textFieldStyle(.roundedBorder)
                        Button {
                            guard let v = GoalLogic.parseNumber(amountText) else { return }
                            let n = note.trimmingCharacters(in: .whitespaces)
                            Task {
                                if await model.recordNumber(g, input: v, note: n) != nil { amountText = "" }
                            }
                        } label: {
                            Text("기록하기").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                                .background(GoalLogic.parseNumber(amountText) == nil ? Color.brand.opacity(0.4) : Color.brand)
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .disabled(GoalLogic.parseNumber(amountText) == nil)
                    }
                }
                .padding(16).card()

                if g.isHabit {
                    Text("최근 4주").font(.headline).padding(.top, 4)
                    GoalWeeksGrid(goal: g, logs: model.goalLogs)
                }

                Text("기록").font(.headline).padding(.top, 4)
                if logs.isEmpty {
                    Text("아직 기록이 없어요.").foregroundColor(.subText)
                }
                ForEach(logs.prefix(60)) { log in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(dayLabel(log.date)).font(.subheadline.weight(.semibold))
                            Text(logText(g, log)).font(.subheadline).foregroundColor(.subText)
                        }
                        Spacer()
                        Button { toDelete = log } label: {
                            Image(systemName: "trash").foregroundColor(.subText)
                        }
                        .accessibilityLabel("\(dayLabel(log.date)) 기록 삭제")
                    }
                    .padding(.vertical, 6)
                    Divider()
                }
            }
            .padding(16)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
    }

    private func periodText(_ g: Goal) -> String {
        var t = "기한 없음"
        if g.endEpochDay >= 0 {
            let end = GoalLogic.date(fromEpochDay: g.endEpochDay)
            t = "\(Fmt.year.string(from: end)) \(Fmt.date.string(from: end))까지 · \(GoalLogic.dDay(g) ?? "")"
        }
        if g.remindOn { t += " · 매일 \(GoalEditView.timeText(g.remindMinute)) 알림" }
        return t
    }

    private func logText(_ g: Goal, _ log: GoalLog) -> String {
        let v: String
        if g.isHabit { v = log.done ? "✓ 했어요" : "안 했어요" }
        else if let x = log.value { v = g.cumulative ? "+" + GoalLogic.amount(x, g.unit) : GoalLogic.amount(x, g.unit) }
        else { v = "" }
        return [v, log.note].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// 매일 체크: 최근 4주 (맨 아래 줄이 이번 주)
struct GoalWeeksGrid: View {
    let goal: Goal
    let logs: [GoalLog]

    var body: some View {
        let done = Set(logs.filter { $0.goalId == goal.id && $0.done }.map { $0.date })
        let cal = Calendar.current
        VStack(alignment: .leading, spacing: 6) {
            ForEach((0..<4).reversed(), id: \.self) { week in
                HStack(spacing: 6) {
                    ForEach((0..<7).reversed(), id: \.self) { i in
                        let d = cal.date(byAdding: .day, value: -(week * 7 + i), to: Date()) ?? Date()
                        let on = done.contains(GoalLogic.key(d))
                        Text("\(cal.component(.day, from: d))")
                            .font(.system(size: 11, weight: cal.isDateInToday(d) ? .bold : .regular))
                            .foregroundColor(on ? .white : .subText)
                            .frame(width: 34, height: 34)
                            .background(on ? Color.brand : Color.cardBorder)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .accessibilityLabel("\(Fmt.date.string(from: d)) \(on ? "했어요" : "안 했어요")")
                    }
                }
            }
        }
    }
}

// MARK: 만들기 / 수정

struct GoalEditView: View {
    let goal: Goal?
    var onDeleted: (() -> Void)? = nil
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var habit = false
    @State private var cumulative = true
    @State private var unit = "원"
    @State private var customUnit = false
    /// 기록 방식을 바꾸려 할 때 확인 창: "habit" / "number" / "cumulative" / "current"
    @State private var pendingMode: String?
    @State private var targetText = ""
    @State private var startText = ""
    @State private var hasEnd = false
    @State private var endDate = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    @State private var remindOn = true
    @State private var remindTime = Calendar.current.date(bySettingHour: 21, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var error: String?
    @State private var saving = false
    @State private var askDelete = false

    static func timeText(_ minute: Int) -> String {
        let d = Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
        return Fmt.time.string(from: d)
    }

    var body: some View {
        let guess = GoalGuess.from(title)
        NavigationStack {
            Form {
                Section {
                    TextField("예: 2년 안에 1억 모으기", text: $title)
                    if goal == nil && guess.useful {
                        Button { apply(guess) } label: {
                            Label("자동으로 채우기: \(guess.label)", systemImage: "sparkles").font(.subheadline)
                        }
                    }
                } header: { Text("목표") }

                Section {
                    Picker("기록 방식", selection: Binding(get: { habit }, set: { askMode($0 ? "habit" : "number") })) {
                        Text("숫자 목표").tag(false)
                        Text("매일 체크").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if !habit {
                        Picker("방식", selection: Binding(get: { cumulative }, set: { askMode($0 ? "cumulative" : "current") })) {
                            Text("쌓아가기 (저축)").tag(true)
                            Text("현재 값 (체중)").tag(false)
                        }
                        .pickerStyle(.segmented)
                        Text(cumulative ? "매일 넣은 만큼 더해서 목표까지 얼마나 왔는지 보여 줘요."
                                        : "매일 그날 값을 적으면, 시작 값에서 목표 값까지 얼마나 왔는지 보여 줘요.")
                            .font(.footnote).foregroundColor(.subText)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("단위")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(Self.unitPresets, id: \.self) { u in
                                        Button(u) { pickUnit(u) }
                                            .buttonStyle(.bordered)
                                            .tint(!customUnit && unit == u ? Color.brand : Color.gray)
                                    }
                                    Button("직접 입력") {
                                        customUnit = true
                                        unit = ""
                                        targetText = targetText.replacingOccurrences(of: ",", with: "")
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(customUnit ? Color.brand : Color.gray)
                                }
                            }
                        }
                        if customUnit {
                            HStack {
                                Text("단위 직접 입력")
                                TextField("예: 보, 권, 시간", text: $unit).multilineTextAlignment(.trailing)
                            }
                        }
                        if !cumulative {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(GoalLogic.startLabel(unit))
                                AmountInput(placeholder: "예: 75", text: $startText, unit: unit, trailing: false)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text(GoalLogic.targetLabel(unit, cumulative: cumulative))
                            AmountInput(placeholder: GoalLogic.targetPlaceholder(unit, cumulative: cumulative),
                                        text: $targetText, unit: unit, trailing: false)
                                .textFieldStyle(.roundedBorder)
                            if let v = GoalLogic.parseNumber(targetText) {
                                Text("= \(GoalLogic.preview(v, unit))").font(.footnote).foregroundColor(.subText)
                            }
                            if !cumulative, let hint = GoalLogic.changeHint(start: GoalLogic.parseNumber(startText),
                                                                            target: GoalLogic.parseNumber(targetText), unit: unit) {
                                Text(hint).font(.footnote).foregroundColor(.brand)
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("며칠 동안 해 보시겠어요? (선택)")
                            TextField("예: 100", text: $targetText)
                                .keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                            Text("비워 두면 기간 없이 매일 체크해요").font(.footnote).foregroundColor(.subText)
                        }
                    }
                } header: { Text("기록 방식") }

                Section {
                    Toggle("기한 정하기", isOn: $hasEnd)
                    if !hasEnd && !habit && cumulative {
                        Text("기한을 정하면 하루에 얼마씩 모으면 되는지 알려 드려요.")
                            .font(.footnote).foregroundColor(.subText)
                    }
                    if hasEnd {
                        DatePicker("마감일", selection: $endDate, in: Date()..., displayedComponents: .date)
                            .environment(\.locale, Locale(identifier: "ko_KR"))
                        HStack(spacing: 6) {
                            quickEnd("6개월", months: 6)
                            quickEnd("1년", months: 12)
                            quickEnd("2년", months: 24)
                        }
                    }
                } header: { Text("기한") }

                // 기한과 목표 값이 있으면 하루에 얼마씩 해야 하는지 미리 보여 준다 (새 목표 기준)
                if goal == nil, let pace = draftPace {
                    Section {
                        Text("💡 \(pace)").font(.subheadline.weight(.bold)).foregroundColor(.brand)
                    }
                }

                Section {
                    Toggle("매일 알림", isOn: $remindOn)
                    if remindOn {
                        DatePicker("시각", selection: $remindTime, displayedComponents: .hourAndMinute)
                            .environment(\.locale, Locale(identifier: "ko_KR"))
                    }
                } header: { Text("알림") } footer: { Text("오늘 기록하지 않았을 때만 알려 드려요.") }

                if let error {
                    Section { Text(error).foregroundColor(.red) }
                }

                if goal != nil {
                    Section {
                        Button("목표 삭제", role: .destructive) { askDelete = true }
                    }
                }
            }
            .navigationTitle(goal == nil ? "목표 만들기" : "목표 수정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") { Task { await save() } }.disabled(saving)
                }
            }
            .alert("기록 방식을 바꿀까요?", isPresented: Binding(get: { pendingMode != nil }, set: { if !$0 { pendingMode = nil } })) {
                Button("바꾸기") {
                    if let m = pendingMode { applyMode(m) }
                    pendingMode = nil
                }
                Button("취소", role: .cancel) { pendingMode = nil }
            } message: {
                Text(modeMessage(pendingMode ?? ""))
            }
            .alert("목표 삭제", isPresented: $askDelete) {
                Button("삭제", role: .destructive) {
                    if let g = goal {
                        Task {
                            await model.deleteGoal(g)
                            dismiss()
                            onDeleted?()
                        }
                    }
                }
                Button("취소", role: .cancel) {}
            } message: {
                Text("이 목표와 지금까지의 기록을 모두 지울까요?")
            }
            .onAppear(perform: load)
        }
    }

    private func quickEnd(_ label: String, months: Int) -> some View {
        Button(label) { endDate = Calendar.current.date(byAdding: .month, value: months, to: Date()) ?? endDate }
            .buttonStyle(.bordered)
            .tint(.brand)
    }

    static let unitPresets = ["원", "kg", "km", "쪽", "회"]

    private func askMode(_ mode: String) {
        let same: Bool
        switch mode {
        case "habit": same = habit
        case "number": same = !habit
        case "cumulative": same = cumulative
        default: same = !cumulative
        }
        if same { return }
        // 아무것도 안 적었으면 묻지 않고 바로 바꾼다
        if targetText.trimmingCharacters(in: .whitespaces).isEmpty && startText.trimmingCharacters(in: .whitespaces).isEmpty {
            applyMode(mode)
        } else {
            pendingMode = mode
        }
    }

    private func applyMode(_ mode: String) {
        switch mode {
        case "habit": habit = true
        case "number": habit = false
        case "cumulative": cumulative = true
        default: cumulative = false
        }
        targetText = ""
        startText = ""
        if mode == "habit" || mode == "number" {
            unit = "원"
            customUnit = false
        }
        error = nil
    }

    private func modeMessage(_ mode: String) -> String {
        let text: String
        switch mode {
        case "habit": text = "숫자 목표에서 매일 체크로 바꾸면 지금 적은 목표 값, 단위, 시작 값이 지워져요."
        case "number": text = "매일 체크에서 숫자 목표로 바꾸면 지금 적은 목표 일수가 지워져요."
        case "cumulative": text = "현재 값에서 쌓아가기로 바꾸면 지금 적은 목표 값과 시작 값이 지워져요."
        default: text = "쌓아가기에서 현재 값으로 바꾸면 지금 적은 목표 값과 시작 값이 지워져요."
        }
        return goal == nil ? text : text + "\n지금까지의 기록은 그대로 남아요."
    }

    private func pickUnit(_ u: String) {
        unit = u
        customUnit = false
        targetText = u == "원" ? GoalLogic.formatInput(targetText) : targetText.replacingOccurrences(of: ",", with: "")
    }

    private var draftPace: String? {
        let t = GoalLogic.parseNumber(targetText) ?? 0
        guard !habit, t > 0, hasEnd else { return nil }
        let start = GoalLogic.parseNumber(startText) ?? 0
        let draft = Goal(id: "draft", title: title, unit: unit, target: t, startValue: start, cumulative: cumulative,
                         endEpochDay: GoalLogic.epochDay(endDate))
        return GoalLogic.pace(draft, GoalLogic.Progress(ratio: 0, current: cumulative ? 0 : start, streak: 0, loggedToday: false))
    }

    private func load() {
        guard let g = goal else { return }
        title = g.title
        habit = g.isHabit
        cumulative = g.cumulative
        unit = g.unit
        customUnit = !g.unit.isEmpty && !Self.unitPresets.contains(g.unit)
        targetText = g.target > 0 ? GoalLogic.formatInput(GoalLogic.plain(g.target)) : ""
        startText = g.cumulative ? "" : GoalLogic.plain(g.startValue)
        hasEnd = g.endEpochDay >= 0
        if hasEnd { endDate = GoalLogic.date(fromEpochDay: g.endEpochDay) }
        remindOn = g.remindOn
        remindTime = Calendar.current.date(bySettingHour: g.remindMinute / 60, minute: g.remindMinute % 60,
                                           second: 0, of: Date()) ?? remindTime
    }

    private func apply(_ guess: GoalGuess) {
        habit = guess.habit
        if !guess.habit {
            if let u = guess.unit { unit = u }
            cumulative = guess.cumulative
            if let u = guess.unit { customUnit = !Self.unitPresets.contains(u) }
            if let t = guess.target { targetText = GoalLogic.formatInput(GoalLogic.plain(t)) }
        }
        if let e = guess.endDate {
            hasEnd = true
            endDate = e
        }
    }

    private func save() async {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { error = "목표를 적어 주세요."; return }
        let target = GoalLogic.parseNumber(targetText) ?? 0
        let start = GoalLogic.parseNumber(startText) ?? 0
        if !habit && target <= 0 { error = "목표 값을 숫자로 적어 주세요."; return }
        if !habit && !cumulative && startText.trimmingCharacters(in: .whitespaces).isEmpty {
            error = "지금 값을 적어 주세요. (예: 지금 체중)"; return
        }
        let c = Calendar.current.dateComponents([.hour, .minute], from: remindTime)
        var g = goal ?? Goal(id: FirebaseREST.newId(), title: t)
        g.title = t
        g.kind = habit ? "habit" : "number"
        g.unit = habit ? "" : unit.trimmingCharacters(in: .whitespaces)
        g.target = target
        g.startValue = (!habit && !cumulative) ? start : 0
        g.cumulative = habit || cumulative
        // 제목에 "2년 안에"처럼 기간이 있는데 기한을 안 켰으면 제목 기간을 쓴다 (새 목표만)
        if goal == nil, !hasEnd, !habit, let end = GoalGuess.from(t).endDate {
            hasEnd = true
            endDate = end
        }
        g.endEpochDay = hasEnd ? GoalLogic.epochDay(endDate) : -1
        g.remindOn = remindOn
        g.remindMinute = (c.hour ?? 21) * 60 + (c.minute ?? 0)
        saving = true
        defer { saving = false }
        if await model.saveGoal(g) { dismiss() } else { error = model.errorMessage ?? "저장하지 못했어요." }
    }
}
