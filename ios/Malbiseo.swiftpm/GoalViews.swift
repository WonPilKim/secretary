import SwiftUI

/// 목표 탭: 목표 목록(진행률·오늘 기록), 새 목표, 상세·기록 (안드로이드 GoalScreens 와 같은 구성)
struct GoalTabView: View {
    @EnvironmentObject var model: AppModel
    /// 목표 상세는 팝업이 아니라 옆으로 넘어가는 페이지
    @State private var path: [String] = []
    @State private var recordFor: Goal?
    @State private var recordText = ""
    @State private var editing: Goal?
    @State private var goalToDelete: Goal?
    /// 목표 달력: 고른 목표(nil 이면 전체) · 고른 날 · 보는 달
    @State private var focusId: String?
    @State private var day = Date()
    @State private var month = Date()
    @State private var dayRecord: DayRecordRequest?

    var body: some View {
        NavigationStack(path: $path) {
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
                    let focus: Goal? = model.goals.first { $0.id == focusId }
                    GoalChips(goals: model.goals, selected: $focusId)
                    GoalMonthCalendar(goals: model.goals, logs: model.goalLogs, focus: focus, day: $day, month: $month)
                        .card()
                        .padding(.horizontal, 16)
                    if let f = focus {
                        GoalFocusStats(goal: f, logs: model.goalLogs, month: month, color: GoalStyle.color(f, in: model.goals))
                            .padding(.horizontal, 16)
                    }
                    GoalDayPanel(goals: model.goals, focus: focus, day: day,
                                 onOpen: { g in path.append(g.id) },
                                 onRecord: { r in dayRecord = r })
                        .padding(.horizontal, 16)
                    Text("내 목표").font(.headline).padding(.horizontal, 20).padding(.top, 6)
                    LazyVStack(spacing: 10) {
                        ForEach(model.goals) { g in
                            GoalCard(goal: g, logs: model.goalLogs,
                                     onOpen: { path.append(g.id) },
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
                        Text("🎤 비서에게 \"오늘 5만 원 저축했어\", \"병원비로 3만 원 뺐어\", \"운동했어\", \"몸무게 72키로\"처럼 말해도 기록돼요.")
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
        .navigationDestination(for: String.self) { id in GoalDetailView(goalId: id) }
        }
        .sheet(isPresented: $model.openNewGoal) { GoalEditView(goal: nil) }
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
        .sheet(item: $dayRecord) { r in
            if GoalLogic.isLedger(r.goal) { EntrySheet(goal: r.goal, outgoing: r.outgoing, edit: r.edit, day: r.day) }
            else { QuickRecordSheet(goal: r.goal, date: r.day) }
        }
        .onChange(of: model.goals.map { $0.id }) { ids in
            if let f = focusId, !ids.contains(f) { focusId = nil }
        }
        .sheet(item: $recordFor) { g in
            if GoalLogic.isLedger(g) { EntrySheet(goal: g, outgoing: false) } else { QuickRecordSheet(goal: g) }
        }
    }
}

/// 목록에서 [기록]을 눌렀을 때 뜨는 작은 창. 알림창 입력칸은 쉼표를 넣을 수 없어서 따로 만든다.
struct QuickRecordSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let goal: Goal
    /// 기록할 날 (달력에서 지난 날을 고르면 그 날)
    var date = Date()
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
                        await model.recordNumber(goal, input: v, date: GoalLogic.key(date))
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
            .navigationTitle(Calendar.current.isDateInToday(date) ? goal.title : Fmt.date.string(from: date) + " 기록")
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
    @State private var showPlan = false
    @State private var entryRequest: EntryRequest?
    @State private var entryToDelete: EntryRef?

    private var goal: Goal? { model.goals.first { $0.id == goalId } }

    var body: some View {
        Group {
            if let g = goal { content(g) } else { Text("목표를 찾을 수 없어요.").foregroundColor(.subText) }
        }
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle(goal?.title ?? "목표")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // 수정 · 자세한 계획 · 삭제는 ⋯ 메뉴 하나에 (버튼 여러 개가 한 덩어리로 묶여 잘못 눌리는 일을 막는다)
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { showEdit = true } label: { Label("목표 수정", systemImage: "pencil") }
                    if let g = goal, !g.isHabit {
                        Button { showPlan = true } label: { Label("자세한 계획 보기", systemImage: "chart.bar") }
                    }
                    Divider()
                    Button(role: .destructive) { askDeleteGoal = true } label: { Label("목표 삭제", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("목표 메뉴")
                .disabled(goal == nil)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let g = goal, GoalLogic.isLedger(g) {
                // 입금·출금 버튼은 화면 아래에 고정
                HStack(spacing: 8) {
                    Button { entryRequest = EntryRequest(outgoing: false) } label: {
                        Text("+ \(GoalLogic.inLabel(g.unit))").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(ledgerPlus).foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    Button { entryRequest = EntryRequest(outgoing: true) } label: {
                        Text("− \(GoalLogic.outLabel(g.unit))").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13)
                            .foregroundColor(ledgerMinus)
                            .background(Color.appBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ledgerMinus, lineWidth: 1.5))
                    }
                }
                .buttonStyle(.plain)
                .frame(maxWidth: 700)
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 6)
                .frame(maxWidth: .infinity)
                .background(Color.appBackground.opacity(0.96))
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
            if let g = goal { GoalEditView(goal: g) }
        }
        .sheet(isPresented: $showPlan) {
            if let g = goal { GoalPlanSheet(goal: g) }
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
        .sheet(item: $entryRequest) { r in
            if let g = goal { EntrySheet(goal: g, outgoing: r.outgoing, edit: r.edit) }
        }
        .alert("내역 삭제", isPresented: Binding(get: { entryToDelete != nil }, set: { if !$0 { entryToDelete = nil } })) {
            Button("삭제", role: .destructive) {
                if let r = entryToDelete { Task { await model.removeEntry(r.log, at: r.index) } }
                entryToDelete = nil
            }
            Button("취소", role: .cancel) { entryToDelete = nil }
        } message: {
            if let r = entryToDelete, let g = goal, r.log.items.indices.contains(r.index) {
                let e = r.log.items[r.index]
                Text("\(dayLabel(r.log.date)) \(e.note.isEmpty ? "" : e.note + " ")\(GoalLogic.signed(e.amount, g.unit)) 내역을 지울까요?")
            }
        }
        .onAppear { note = goal.flatMap { model.todayLog($0)?.note } ?? "" }
    }

    private func dayLabel(_ key: String) -> String {
        GoalLogic.date(fromKey: key).map { Fmt.date.string(from: $0) } ?? key
    }

    @ViewBuilder
    private func content(_ g: Goal) -> some View {
        let p = GoalLogic.progress(g, model.goalLogs)
        let logs = model.goalLogs.filter { $0.goalId == g.id }.sorted { $0.date > $1.date }
        let today = model.todayLog(g)
        let ledger = GoalLogic.isLedger(g)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if ledger {
                    // 위: 핵심 숫자 · 아래: 은행 내역식 가계부 (요약/가계부 탭을 하나로)
                    GoalLedgerHero(goal: g, logs: model.goalLogs, today: today)
                    GoalLedgerList(goal: g, logs: logs,
                                   onEdit: { log, i in entryRequest = EntryRequest(outgoing: (log.items[safe: i]?.amount ?? 0) < 0, edit: EntryRef(log: log, index: i)) },
                                   onDelete: { log, i in entryToDelete = EntryRef(log: log, index: i) })
                } else {
                // 진행 상황
                VStack(alignment: .leading, spacing: 8) {
                    Text(g.isHabit && g.target <= 0 ? "🔥 \(p.streak)일 연속" : "\(Int(p.ratio * 100))%")
                        .font(.system(size: 34, weight: .bold)).foregroundColor(.brand)
                    if !g.isHabit || g.target > 0 { GoalProgressBar(ratio: p.ratio) }
                    if let base = GoalLogic.dailyBase(g) {
                        KeyValueRow(key: "하루 기준", value: GoalLogic.amount(base, g.unit))
                        KeyValueRow(key: "오늘까지 계획 (\(GoalLogic.dayNumber(g))일째)",
                                    value: GoalLogic.amount(GoalLogic.planned(g) ?? 0, g.unit))
                        KeyValueRow(key: g.unit == "원" ? "실제 모은 돈" : "실제 기록",
                                    value: GoalLogic.amount(p.current, g.unit), color: .brand)
                        if let t = GoalLogic.planText(g, p) { GoalBadge(text: t, good: !t.contains("뒤처져")) }
                    }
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
                    } else if ledger {
                        GoalLedgerToday(goal: g, today: today,
                                        onIn: { entryRequest = EntryRequest(outgoing: false) },
                                        onOut: { entryRequest = EntryRequest(outgoing: true) },
                                        onEdit: { i in
                                            if let t = today {
                                                entryRequest = EntryRequest(outgoing: (t.items[safe: i]?.amount ?? 0) < 0,
                                                                            edit: EntryRef(log: t, index: i))
                                            }
                                        })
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

                if !ledger {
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

struct EntryRequest: Identifiable {
    let id = UUID()
    let outgoing: Bool
    var edit: EntryRef? = nil
}

struct EntryRef {
    let log: GoalLog
    let index: Int
}

let ledgerPlus = Color(red: 0x25 / 255, green: 0x63 / 255, blue: 0xEB / 255)
let ledgerMinus = Color(red: 0xE1 / 255, green: 0x1D / 255, blue: 0x48 / 255)

func ledgerColor(_ v: Double) -> Color { v > 0 ? ledgerPlus : (v < 0 ? ledgerMinus : .subText) }

enum KoDate {
    static let weekday: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "M월 d일 (E)"
        return f
    }()
}

struct KeyValueRow: View {
    let key: String
    let value: String
    var color: Color = .primary

    var body: some View {
        HStack {
            Text(key).font(.subheadline)
            Spacer()
            Text(value).font(.subheadline.weight(.bold)).foregroundColor(color)
        }
    }
}

struct GoalBadge: View {
    let text: String
    let good: Bool

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.bold))
            .foregroundColor(good ? .onBrandContainer : ledgerMinus)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(good ? Color.brandContainer : ledgerMinus.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// 오늘 카드 (가계부 목표): 오늘 기준 · 오늘 합계 · 비교 · [+ 입금] [− 출금]
struct GoalLedgerToday: View {
    let goal: Goal
    let today: GoalLog?
    let onIn: () -> Void
    let onOut: () -> Void
    var onEdit: (Int) -> Void = { _ in }

    var body: some View {
        let items = today?.items ?? []
        let sum = items.reduce(0) { $0 + $1.amount }
        VStack(alignment: .leading, spacing: 8) {
            if let base = GoalLogic.dailyBase(goal) { KeyValueRow(key: "오늘 기준", value: GoalLogic.amount(base, goal.unit)) }
            KeyValueRow(key: "오늘 합계", value: today == nil ? "아직 없어요" : GoalLogic.signed(sum, goal.unit), color: ledgerColor(sum))
            if let c = GoalLogic.dayCompare(goal, sum) {
                GoalBadge(text: c, good: !c.contains("부족") && !c.contains("남았"))
            }
            ForEach(Array(items.enumerated()), id: \.offset) { i, e in
                Button { onEdit(i) } label: {
                    HStack {
                        Text(e.note.isEmpty ? (e.amount >= 0 ? GoalLogic.inLabel(goal.unit) : GoalLogic.outLabel(goal.unit)) : e.note)
                            .font(.footnote).foregroundColor(.primary)
                        Spacer()
                        Text(GoalLogic.signed(e.amount, goal.unit)).font(.footnote).foregroundColor(ledgerColor(e.amount))
                        Image(systemName: "pencil").font(.caption2).foregroundColor(.subText)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("내역 수정")
            }
            HStack(spacing: 8) {
                Button(action: onIn) {
                    Text("+ \(GoalLogic.inLabel(goal.unit))").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(ledgerPlus).foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                Button(action: onOut) {
                    Text("− \(GoalLogic.outLabel(goal.unit))").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                        .foregroundColor(ledgerMinus)
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(ledgerMinus, lineWidth: 1.5))
                }
            }
            .buttonStyle(.plain)
        }
    }
}

/// 상세 페이지 위쪽: 모은 돈 · 진행 막대 · D-day / 하루 기준 · 오늘 · 계획 대비 / 💡 한 줄
struct GoalLedgerHero: View {
    let goal: Goal
    let logs: [GoalLog]
    let today: GoalLog?

    var body: some View {
        let p: GoalLogic.Progress = GoalLogic.progress(goal, logs)
        let money: Bool = goal.unit == "원"
        let pct: String = String(Int(p.ratio * 100)) + "% · 목표 " + GoalLogic.amount(goal.target, goal.unit)
        let dday: String = heroDday()
        let base: Double? = GoalLogic.dailyBase(goal)
        let todaySum: Double = todayTotal()
        let planned: Double? = GoalLogic.planned(goal)
        let diff: Double? = planned.map { p.current - $0 }
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(money ? "지금까지 모은 돈" : "지금까지 쌓은 기록").font(.caption).opacity(0.85)
                Text(GoalLogic.total(p.current, goal.unit)).font(.system(size: 30, weight: .heavy))
                    .minimumScaleFactor(0.6).lineLimit(1)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.25))
                        Capsule().fill(Color(red: 0.99, green: 0.83, blue: 0.30))
                            .frame(width: max(0, min(1, p.ratio)) * geo.size.width)
                    }
                }
                .frame(height: 8)
                .padding(.top, 4)
                HStack {
                    Text(pct)
                    Spacer()
                    Text(dday)
                }
                .font(.caption.weight(.semibold))
            }
            .foregroundColor(.white)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [Color(red: 0.36, green: 0.33, blue: 0.94), Color(red: 0.26, green: 0.22, blue: 0.79)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            HStack(spacing: 8) {
                stat("하루 기준", base.map { GoalLogic.plainAmount($0) } ?? "—", .primary)
                stat("오늘", today == nil ? "—" : GoalLogic.signedPlain(todaySum), today == nil ? .subText : ledgerColor(todaySum))
                stat("계획 대비", diff.map { GoalLogic.signedPlain($0) } ?? "—", diff.map { ledgerColor($0) } ?? .subText)
            }

            if let pace = GoalLogic.pace(goal, p) {
                Text("💡 " + pace)
                    .font(.footnote.weight(.semibold)).foregroundColor(.onBrandContainer)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(Color.brandContainer)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else if goal.endEpochDay < 0 {
                Text("💡 기한을 정하면 하루에 얼마씩 해야 하는지 알려 드려요 (⋯ › 목표 수정)")
                    .font(.footnote).foregroundColor(.subText)
            }
        }
    }

    private func todayTotal() -> Double {
        var t: Double = 0
        for e in today?.items ?? [] { t += e.amount }
        return t
    }

    private func heroDday() -> String {
        guard goal.endEpochDay >= 0 else { return "기한 없음" }
        let end: Date = GoalLogic.date(fromEpochDay: goal.endEpochDay)
        let d: String = GoalLogic.dDay(goal) ?? ""
        return d + " · " + Self.short.string(from: end)
    }

    private static let short: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "yyyy.M.d"
        return f
    }()

    private func stat(_ key: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(key).font(.caption2).foregroundColor(.subText)
            Text(value).font(.subheadline.weight(.heavy)).foregroundColor(color)
                .minimumScaleFactor(0.6).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 9)
        .background(Color.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.cardBorder, lineWidth: 1))
    }
}

/// ⋯ › 자세한 계획 보기
struct GoalPlanSheet: View {
    let goal: Goal
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let p: GoalLogic.Progress = GoalLogic.progress(goal, model.goalLogs)
        NavigationStack {
            List {
                Section("진행") {
                    KeyValueRow(key: "진행률", value: String(Int(p.ratio * 100)) + "%")
                    KeyValueRow(key: goal.unit == "원" ? "모은 돈" : "지금까지", value: GoalLogic.amount(p.current, goal.unit))
                    KeyValueRow(key: "목표", value: GoalLogic.amount(goal.target, goal.unit))
                    if let r = GoalLogic.remaining(goal, p) { Text(r).font(.subheadline) }
                }
                if let base = GoalLogic.dailyBase(goal) {
                    Section("계획") {
                        KeyValueRow(key: "하루 기준", value: GoalLogic.amount(base, goal.unit))
                        KeyValueRow(key: "한 달 기준 (30일)", value: GoalLogic.amount(base * 30, goal.unit))
                        KeyValueRow(key: "오늘까지 계획 (" + String(GoalLogic.dayNumber(goal)) + "일째)",
                                    value: GoalLogic.amount(GoalLogic.planned(goal) ?? 0, goal.unit))
                        if let t = GoalLogic.planText(goal, p) { Text(t).font(.subheadline.weight(.semibold)) }
                        if let pace = GoalLogic.pace(goal, p) { Text("💡 " + pace).font(.subheadline) }
                    }
                }
                Section("기간 · 알림") {
                    KeyValueRow(key: "시작", value: Fmt.date.string(from: GoalLogic.date(fromEpochDay: GoalLogic.startDay(goal))))
                    KeyValueRow(key: "기한", value: goal.endEpochDay >= 0
                                ? Fmt.year.string(from: GoalLogic.date(fromEpochDay: goal.endEpochDay)) + " "
                                    + Fmt.date.string(from: GoalLogic.date(fromEpochDay: goal.endEpochDay)) + " · " + (GoalLogic.dDay(goal) ?? "")
                                : "기한 없음")
                    KeyValueRow(key: "매일 알림", value: goal.remindOn ? GoalEditView.timeText(goal.remindMinute) : "끔")
                }
            }
            .navigationTitle("자세한 계획")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

struct LedgerDay: Identifiable {
    let key: String
    let rows: [GoalLogic.LedgerRow]
    var id: String { key }
}

/// 가계부 탭: 은행 입출금 내역처럼. 잔액 카드 · 입금/출금 버튼 · 걸러 보기 · 날짜별 묶음 · 줄마다 잔액
struct GoalLedgerList: View {
    let goal: Goal
    let logs: [GoalLog]
    let onEdit: (GoalLog, Int) -> Void
    let onDelete: (GoalLog, Int) -> Void
    @State private var kind = 0          // 0 전체 · 1 입금 · 2 출금
    @State private var month = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date())) ?? Date()

    private static let monthFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "yyyy년 M월"
        return f
    }()

    var body: some View {
        let all: [GoalLogic.LedgerRow] = GoalLogic.statement(goal, logs)
        let cal = Calendar.current
        let inMonth: [GoalLogic.LedgerRow] = rows(all, in: month)
        let shown: [GoalLogic.LedgerRow] = filtered(inMonth)
        let thisMonth: Bool = cal.isDate(month, equalTo: Date(), toGranularity: .month)
        let days: [LedgerDay] = group(shown)
        let kindLabel: String = kind == 1 ? GoalLogic.inLabel(goal.unit) : GoalLogic.outLabel(goal.unit)
        let emptyText: String = all.isEmpty ? "아직 기록이 없어요. 위의 버튼으로 첫 기록을 남겨 보세요."
            : (kind == 0 ? "이 달에는 기록이 없어요." : "이 달에는 " + kindLabel + " 내역이 없어요.")

        VStack(alignment: .leading, spacing: 10) {
            Text("가계부").font(.headline).padding(.top, 4)
            // 걸러 보기 · 달 고르기
            HStack(spacing: 6) {
                filterChip("전체", 0)
                filterChip(GoalLogic.inLabel(goal.unit), 1)
                filterChip(GoalLogic.outLabel(goal.unit), 2)
                Spacer()
                Button { month = cal.date(byAdding: .month, value: -1, to: month) ?? month } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("이전 달")
                Text(Self.monthFmt.string(from: month)).font(.footnote.weight(.bold))
                Button { month = cal.date(byAdding: .month, value: 1, to: month) ?? month } label: { Image(systemName: "chevron.right") }
                    .disabled(thisMonth)
                    .accessibilityLabel("다음 달")
            }
            .buttonStyle(.plain)
            .foregroundColor(.brand)

            if kind != 0 && !shown.isEmpty {
                let fsum: Double = sum(shown)
                HStack {
                    Text(kindLabel + " 내역만 · " + String(shown.count) + "건")
                        .font(.footnote.weight(.semibold))
                    Spacer()
                    Text("합계 " + GoalLogic.signed(fsum, goal.unit)).font(.footnote.weight(.heavy)).foregroundColor(ledgerColor(fsum))
                }
                .padding(.horizontal, 4)
            }
            if shown.isEmpty {
                Text(emptyText)
                    .font(.subheadline).foregroundColor(.subText).padding(.vertical, 20)
                    .frame(maxWidth: .infinity)
            }

            ForEach(days) { day in
                let net: Double = sum(day.rows)
                let d: Date = GoalLogic.date(fromKey: day.key) ?? Date()
                let dayTitle: String = KoDate.weekday.string(from: d) + (day.key == GoalLogic.todayKey() ? " · 오늘" : "")
                VStack(spacing: 0) {
                    HStack {
                        Text(dayTitle)
                            .font(.caption.weight(.bold)).foregroundColor(.subText)
                        Spacer()
                        Text(GoalLogic.signed(net, goal.unit)).font(.caption.weight(.bold)).foregroundColor(ledgerColor(net))
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    ForEach(day.rows) { r in
                        Divider()
                        Button { onEdit(r.log, r.index) } label: { row(r) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button { onEdit(r.log, r.index) } label: { Label("고치기", systemImage: "pencil") }
                                Button(role: .destructive) { onDelete(r.log, r.index) } label: { Label("삭제", systemImage: "trash") }
                            }
                            .accessibilityHint("누르면 고치고, 길게 누르면 삭제할 수 있어요")
                    }
                }
                .card()
            }
            if !shown.isEmpty {
                Text("줄을 누르면 고칠 수 있고, 길게 누르면 삭제할 수 있어요.")
                    .font(.caption2).foregroundColor(.subText).frame(maxWidth: .infinity)
            }
        }
    }

    private func rows(_ all: [GoalLogic.LedgerRow], in m: Date) -> [GoalLogic.LedgerRow] {
        let cal = Calendar.current
        var out: [GoalLogic.LedgerRow] = []
        for r in all {
            if let d = GoalLogic.date(fromKey: r.log.date), cal.isDate(d, equalTo: m, toGranularity: .month) { out.append(r) }
        }
        return out
    }

    private func filtered(_ list: [GoalLogic.LedgerRow]) -> [GoalLogic.LedgerRow] {
        if kind == 0 { return list }
        var out: [GoalLogic.LedgerRow] = []
        for r in list {
            let plus: Bool = r.entry.amount >= 0
            if (kind == 1) == plus { out.append(r) }
        }
        return out
    }

    private func total(_ list: [GoalLogic.LedgerRow], positive: Bool) -> Double {
        var t: Double = 0
        for r in list where (positive ? r.entry.amount > 0 : r.entry.amount < 0) { t += r.entry.amount }
        return t
    }

    private func sum(_ list: [GoalLogic.LedgerRow]) -> Double {
        var t: Double = 0
        for r in list { t += r.entry.amount }
        return t
    }

    private func group(_ list: [GoalLogic.LedgerRow]) -> [LedgerDay] {
        var byDate: [String: [GoalLogic.LedgerRow]] = [:]
        var order: [String] = []
        for r in list {
            if byDate[r.log.date] == nil { order.append(r.log.date) }
            byDate[r.log.date, default: []].append(r)
        }
        order.sort(by: >)
        return order.map { (k: String) -> LedgerDay in LedgerDay(key: k, rows: byDate[k] ?? []) }
    }

    private func row(_ r: GoalLogic.LedgerRow) -> some View {
        let plus = r.entry.amount >= 0
        let label = plus ? GoalLogic.inLabel(goal.unit) : GoalLogic.outLabel(goal.unit)
        return HStack(spacing: 10) {
            Text(r.timeText ?? "").font(.caption2).foregroundColor(.subText).frame(width: 38, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(label).font(.caption2.weight(.heavy))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .foregroundColor(plus ? ledgerPlus : ledgerMinus)
                        .background((plus ? ledgerPlus : ledgerMinus).opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    Text(r.entry.note.isEmpty ? label : r.entry.note).font(.subheadline.weight(.semibold)).foregroundColor(.primary)
                }
                Text("잔액 " + GoalLogic.total(r.balance, goal.unit)).font(.caption2).foregroundColor(.subText)
            }
            Spacer()
            Text(GoalLogic.signed(r.entry.amount, goal.unit)).font(.subheadline.weight(.heavy)).foregroundColor(ledgerColor(r.entry.amount))
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func filterChip(_ title: String, _ k: Int) -> some View {
        Button { kind = k } label: {
            Text(title).font(.caption.weight(.bold))
                .padding(.horizontal, 11).padding(.vertical, 5)
                .foregroundColor(kind == k ? .white : .primary)
                .background(kind == k ? Color.brand : Color.cardBackground)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Color.cardBorder, lineWidth: kind == k ? 0 : 1))
        }
    }
}

/// 입금·출금 적기: 금액, 빠른 금액 버튼, 메모, 날짜 (지난 날짜도)
struct EntrySheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let goal: Goal
    @State private var out: Bool
    @State private var text = ""
    @State private var note = ""
    @State private var day = Date()
    @State private var saving = false
    @FocusState private var focused: Bool
    @State private var askDelete = false
    let edit: EntryRef?

    init(goal: Goal, outgoing: Bool, edit: EntryRef? = nil, day: Date? = nil) {
        self.goal = goal
        self.edit = edit
        _out = State(initialValue: outgoing)
        if let day { _day = State(initialValue: min(day, Date())) }
        if let edit, let e = edit.log.items[safe: edit.index] {
            let a = abs(e.amount)
            let raw = a == a.rounded() ? String(Int64(a)) : String(a)
            _text = State(initialValue: GoalLogic.formatInput(raw))
            _note = State(initialValue: e.note)
            _day = State(initialValue: GoalLogic.date(fromKey: edit.log.date) ?? Date())
        }
    }

    var body: some View {
        let money = goal.unit == "원"
        let v = GoalLogic.parseNumber(text)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("종류", selection: $out) {
                        Text("+ \(GoalLogic.inLabel(goal.unit))").tag(false)
                        Text("− \(GoalLogic.outLabel(goal.unit))").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Text(out ? (money ? "얼마를 빼셨어요?" : "얼마나 빼시겠어요?") : GoalLogic.todayLabel(goal))
                        .font(.subheadline).foregroundColor(.subText)
                    AmountInput(placeholder: money ? "예: 50,000" : "예: 5", text: $text, unit: goal.unit)
                        .font(.title.weight(.heavy))
                        .foregroundColor(out ? ledgerMinus : ledgerPlus)
                        .focused($focused)
                        .padding(.vertical, 6)
                    Rectangle().fill(out ? ledgerMinus : ledgerPlus).frame(height: 2)
                    Text(v.map { "= \(GoalLogic.preview($0, goal.unit))" } ?? " ")
                        .font(.footnote).foregroundColor(.subText)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    if money {
                        HStack(spacing: 6) {
                            quick("+1만", 10_000)
                            quick("+5만", 50_000)
                            quick("+10만", 100_000)
                            if let base = GoalLogic.dailyBase(goal) {
                                Button("기준액") { text = GoalLogic.formatInput(String(Int64(base))) }
                                    .buttonStyle(.bordered).tint(.brand)
                            }
                        }
                    }
                    TextField(out ? "메모 (예: 병원비)" : "메모 (예: 월급 일부)", text: $note)
                        .textFieldStyle(.roundedBorder)
                    DatePicker("날짜", selection: $day, in: ...Date(), displayedComponents: .date)
                        .environment(\.locale, Locale(identifier: "ko_KR"))
                    Button {
                        guard let v, v > 0 else { return }
                        saving = true
                        Task {
                            let amt = out ? -v : v
                            let n = String(note.prefix(30))
                            let ok: Bool
                            if let edit {
                                ok = await model.updateEntry(goal, log: edit.log, at: edit.index,
                                                             date: GoalLogic.key(day), amount: amt, note: n)
                            } else {
                                ok = await model.addEntry(goal, date: GoalLogic.key(day), amount: amt, note: n) != nil
                            }
                            saving = false
                            if ok { dismiss() }
                        }
                    } label: {
                        Text(edit != nil ? "\(out ? GoalLogic.outLabel(goal.unit) : GoalLogic.inLabel(goal.unit)) · 수정 완료"
                                         : "\(out ? GoalLogic.outLabel(goal.unit) : GoalLogic.inLabel(goal.unit)) 기록하기")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background((v ?? 0) > 0 ? (out ? ledgerMinus : ledgerPlus) : Color.gray.opacity(0.4))
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled((v ?? 0) <= 0 || saving)
                    if edit != nil {
                        Button(role: .destructive) { askDelete = true } label: {
                            Label("이 내역 삭제", systemImage: "trash").font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity).padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered).tint(.red)
                        .padding(.top, 8)
                    }
                }
                .padding(20)
            }
            .alert("내역 삭제", isPresented: $askDelete) {
                Button("삭제", role: .destructive) {
                    if let edit {
                        Task {
                            let cur = model.goalLogs.first { $0.id == edit.log.id } ?? edit.log
                            await model.removeEntry(cur, at: edit.index)
                            dismiss()
                        }
                    }
                }
                Button("취소", role: .cancel) {}
            } message: {
                Text("이 내역을 지울까요? 잔액도 다시 계산돼요.")
            }
            .navigationTitle(edit != nil ? "내역 고치기" : goal.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } } }
        }
        .presentationDetents([.large])
        .onAppear { focused = edit == nil }
    }

    private func quick(_ label: String, _ add: Double) -> some View {
        Button(label) {
            let cur = GoalLogic.parseNumber(text) ?? 0
            text = GoalLogic.formatInput(String(Int64(cur + add)))
        }
        .buttonStyle(.bordered).tint(.brand)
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
                                    ForEach(cumulative ? GoalLogic.cumulativeUnits : GoalLogic.currentUnits, id: \.self) { u in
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
                                AmountInput(placeholder: GoalLogic.startPlaceholder(unit), text: $startText, unit: unit, trailing: false)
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

    static let unitPresets = GoalLogic.cumulativeUnits + GoalLogic.currentUnits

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
        if mode == "habit" || mode == "number" || mode == "cumulative" {
            if !customUnit || mode != "cumulative" { unit = "원" }
            customUnit = customUnit && mode == "cumulative"
        }
        // 현재 값(체중 등)에는 원이 맞지 않는다: kg로 시작
        if mode == "current" && !customUnit && !GoalLogic.currentUnits.contains(unit) { unit = "kg" }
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
            if !cumulative && !customUnit && !GoalLogic.currentUnits.contains(unit) { unit = "kg" }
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


// MARK: 달력에서 쓰는 목표 부품

/// 목표 종류 표시: 💰 저축, ➕ 쌓아가기, ⚖️ 체중, 📈 현재 값, ✅ 매일 체크
func goalEmoji(_ g: Goal) -> String {
    if g.isHabit { return "✅" }
    if g.cumulative { return g.unit == "원" ? "💰" : "➕" }
    return g.unit == "kg" ? "⚖️" : "📈"
}

/// 달력에서 날짜를 눌렀을 때 그날 목표 기록 한 줄
struct GoalDayRow: View {
    let goal: Goal
    let log: GoalLog

    var body: some View {
        let sum = log.items.reduce(0) { $0 + $1.amount }
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("\(goalEmoji(goal)) \(goal.title)").font(.subheadline.weight(.bold)).lineLimit(1)
                Spacer()
                if goal.isHabit {
                    Text(log.done ? "했어요" : "안 했어요").font(.subheadline.weight(.bold))
                        .foregroundColor(log.done ? .green : .subText)
                } else if GoalLogic.isLedger(goal) {
                    Text(GoalLogic.signed(sum, goal.unit)).font(.subheadline.weight(.bold)).foregroundColor(ledgerColor(sum))
                } else {
                    Text(GoalLogic.amount(log.value ?? 0, goal.unit)).font(.subheadline.weight(.bold)).foregroundColor(.brand)
                }
            }
            let sub: String = {
                if GoalLogic.isLedger(goal) {
                    let parts = log.items.map { e in
                        (e.note.isEmpty ? (e.amount >= 0 ? GoalLogic.inLabel(goal.unit) : GoalLogic.outLabel(goal.unit)) : e.note)
                            + " " + GoalLogic.signed(e.amount, goal.unit).replacingOccurrences(of: "원", with: "")
                    }
                    return (parts + [GoalLogic.dayCompare(goal, sum)].compactMap { $0 }).joined(separator: " · ")
                }
                return log.note
            }()
            if !sub.isEmpty { Text(sub).font(.caption).foregroundColor(.subText) }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .contentShape(Rectangle())
    }
}

/// 달력 [목표] 보기 아래: 저축 목표의 이번 달 입금·출금·기준
struct GoalMonthSummary: View {
    let goal: Goal
    let logs: [GoalLog]
    let month: Date

    var body: some View {
        let cal = Calendar.current
        let prefix = String(GoalLogic.key(month).prefix(7))
        let entries = logs.filter { $0.goalId == goal.id && $0.date.hasPrefix(prefix) }.flatMap { $0.items }
        let plus = entries.filter { $0.amount > 0 }.reduce(0) { $0 + $1.amount }
        let minus = entries.filter { $0.amount < 0 }.reduce(0) { $0 + $1.amount }
        VStack(alignment: .leading, spacing: 4) {
            Text("\(goalEmoji(goal)) \(goal.title) · \(cal.component(.month, from: month))월")
                .font(.subheadline.weight(.bold)).lineLimit(1)
            KeyValueRow(key: "이번 달 \(GoalLogic.inLabel(goal.unit))", value: GoalLogic.signed(plus, goal.unit), color: ledgerPlus)
            KeyValueRow(key: "이번 달 \(GoalLogic.outLabel(goal.unit))", value: GoalLogic.signed(minus, goal.unit), color: ledgerMinus)
            if let b = GoalLogic.monthBase(goal, month: month) {
                KeyValueRow(key: "이번 달 기준", value: GoalLogic.amount(b, goal.unit))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .contentShape(Rectangle())
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
