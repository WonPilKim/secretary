import SwiftUI

// MARK: - 목표 탭 위쪽: 목표 칩 + 목표 달력 + 고른 날의 기록

/// 목표마다 색을 붙인다 (만든 순서대로 8가지를 돌려 쓴다)
enum GoalStyle {
    static let palette: [Color] = [
        Color(red: 0.38, green: 0.65, blue: 0.98),  // 파랑
        Color(red: 0.20, green: 0.83, blue: 0.60),  // 초록
        Color(red: 0.98, green: 0.57, blue: 0.24),  // 주황
        Color(red: 0.96, green: 0.45, blue: 0.71),  // 분홍
        Color(red: 0.65, green: 0.55, blue: 0.98),  // 보라
        Color(red: 0.98, green: 0.80, blue: 0.08),  // 노랑
        Color(red: 0.13, green: 0.83, blue: 0.93),  // 하늘
        Color(red: 0.97, green: 0.44, blue: 0.44),  // 빨강
    ]

    static func color(_ g: Goal, in goals: [Goal]) -> Color {
        let i: Int = goals.firstIndex { $0.id == g.id } ?? 0
        return palette[i % palette.count]
    }
}

/// 위쪽 칩: [전체] + 목표별 (색 점 + 아이콘 + 이름). 범례이자 걸러 보기
struct GoalChips: View {
    let goals: [Goal]
    @Binding var selected: String?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip(title: "전체", color: nil, on: selected == nil) { selected = nil }
                ForEach(goals) { g in
                    let on: Bool = selected == g.id
                    chip(title: goalEmoji(g) + " " + g.title, color: GoalStyle.color(g, in: goals), on: on) {
                        selected = on ? nil : g.id
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func chip(title: String, color: Color?, on: Bool, action: @escaping () -> Void) -> some View {
        let fill: Color = on ? (color ?? Color.brand).opacity(color == nil ? 1 : 0.22) : Color.cardBackground
        let stroke: Color = on ? (color ?? Color.brand) : Color.cardBorder
        return Button(action: action) {
            HStack(spacing: 5) {
                if let color { Circle().fill(color).frame(width: 9, height: 9) }
                Text(title).font(.footnote.weight(.bold)).lineLimit(1)
                    .foregroundColor(on && color == nil ? .white : .primary)
            }
            .padding(.horizontal, 11).padding(.vertical, 7)
            .background(Capsule().fill(fill))
            .overlay(Capsule().stroke(stroke, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// 목표 달력. 전체면 날짜마다 목표 색 점, 목표 하나면 그 목표 기록(+15만 / ✓ / 72kg)
struct GoalMonthCalendar: View {
    let goals: [Goal]
    let logs: [GoalLog]
    /// nil 이면 전체
    let focus: Goal?
    @Binding var day: Date
    @Binding var month: Date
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

    private func cells() -> [Date?] {
        let offset: Int = cal.component(.weekday, from: monthStart) - 1
        let days: Int = cal.range(of: .day, in: .month, for: monthStart)?.count ?? 30
        var out: [Date?] = []
        for i in 0..<42 {
            let d: Int = i - offset
            if d >= 0 && d < days { out.append(cal.date(byAdding: .day, value: d, to: monthStart)) } else { out.append(nil) }
        }
        return out
    }

    /// 날짜 → 그날 기록한 목표 순번들 (전체 보기용)
    private func recorded() -> [String: [Int]] {
        var index: [String: Int] = [:]
        var byId: [String: Goal] = [:]
        for (i, g) in goals.enumerated() { index[g.id] = i; byId[g.id] = g }
        var out: [String: [Int]] = [:]
        for l in logs {
            guard let g = byId[l.goalId], let i = index[l.goalId], GoalLogic.hasRecord(g, l) else { continue }
            out[l.date, default: []].append(i)
        }
        for k in out.keys { out[k]?.sort() }
        return out
    }

    /// 날짜 → 목표 하나의 그날 기록
    private func focusLogs() -> [String: GoalLog] {
        guard let f = focus else { return [:] }
        var out: [String: GoalLog] = [:]
        for l in logs where l.goalId == f.id && GoalLogic.hasRecord(f, l) { out[l.date] = l }
        return out
    }

    var body: some View {
        let all: [Date?] = cells()
        let rows: [[Date?]] = stride(from: 0, to: 42, by: 7).map { Array(all[$0..<($0 + 7)]) }.filter { r in r.contains { $0 != nil } }
        let dots: [String: [Int]] = focus == nil ? recorded() : [:]
        let one: [String: GoalLog] = focusLogs()
        let title: String = String(cal.component(.year, from: monthStart)) + "년 " + String(cal.component(.month, from: monthStart)) + "월"
        VStack(spacing: 6) {
            HStack {
                Button { move(-1) } label: { Image(systemName: "chevron.left").padding(8) }
                    .accessibilityLabel("이전 달")
                Spacer()
                // 제목을 누르면 연·월 고르기 (일정 달력과 같음)
                Button { showYearMonth = true } label: {
                    HStack(spacing: 4) {
                        Text(title).font(.title3.bold()).foregroundColor(.primary)
                        Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundColor(.brand)
                    }
                }
                .accessibilityLabel(title + ", 연·월 고르기")
                Spacer()
                Button { move(1) } label: { Image(systemName: "chevron.right").padding(8) }
                    .accessibilityLabel("다음 달")
            }
            .foregroundColor(.brand)
            .padding(.bottom, 10)

            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(["일", "월", "화", "수", "목", "금", "토"][i]).font(.caption).frame(maxWidth: .infinity)
                        .foregroundColor(i == 0 ? .red : (i == 6 ? .blue : .subText))
                }
            }

            VStack(spacing: 0) {
                ForEach(0..<rows.count, id: \.self) { r in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { c in
                            if let d = rows[r][c] {
                                let k: String = GoalLogic.key(d)
                                cell(d, col: c, dots: dots[k] ?? [], log: one[k])
                            } else {
                                Color.clear.frame(maxWidth: .infinity, minHeight: 54)
                            }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showYearMonth) { YearMonthSheet(month: $month, day: $day) }
        .gesture(DragGesture(minimumDistance: 30).onEnded { v in
            if v.translation.width < -60 { move(1) } else if v.translation.width > 60 { move(-1) }
        })
        .onChange(of: day) { new in
            if !cal.isDate(new, equalTo: month, toGranularity: .month) { month = new }
        }
    }

    private func move(_ delta: Int) {
        withAnimation(.easeInOut(duration: 0.2)) {
            month = cal.date(byAdding: .month, value: delta, to: monthStart) ?? month
        }
    }

    private func numberColor(_ col: Int, holiday: Bool, selected: Bool) -> Color {
        if selected { return .white }
        if col == 0 || holiday { return .red }
        if col == 6 { return .blue }
        return .primary
    }

    @ViewBuilder
    private func mark(dots: [Int], log: GoalLog?) -> some View {
        if let f = focus {
            if let l = log {
                let color: Color = GoalStyle.color(f, in: goals)
                if f.isHabit {
                    Text("✓").font(.system(size: 14, weight: .heavy)).foregroundColor(color)
                } else if GoalLogic.isLedger(f) {
                    let sum: Double = l.items.reduce(0) { $0 + $1.amount }
                    Text(GoalLogic.compact(sum)).font(.system(size: 9, weight: .bold)).lineLimit(1)
                        .minimumScaleFactor(0.7).foregroundColor(ledgerColor(sum))
                } else {
                    Text(GoalLogic.plainAmount(l.value ?? 0) + f.unit).font(.system(size: 9, weight: .bold)).lineLimit(1)
                        .minimumScaleFactor(0.7).foregroundColor(color)
                }
            }
        } else if !dots.isEmpty {
            HStack(spacing: 3) {
                ForEach(Array(dots.prefix(4).enumerated()), id: \.offset) { _, i in
                    Circle().fill(GoalStyle.palette[i % GoalStyle.palette.count]).frame(width: 6, height: 6)
                }
                if dots.count > 4 {
                    Text("+" + String(dots.count - 4)).font(.system(size: 8)).foregroundColor(.subText)
                }
            }
        }
    }

    private func cell(_ d: Date, col: Int, dots: [Int], log: GoalLog?) -> some View {
        let selected: Bool = cal.isDate(d, inSameDayAs: day)
        let today: Bool = cal.isDateInToday(d)
        let holiday: Bool = Holidays.of(d) != nil
        let n: Int = cal.component(.day, from: d)
        return Button { day = d } label: {
            VStack(spacing: 3) {
                Text(String(n))
                    .font(.footnote.weight(selected || today ? .bold : .regular))
                    .foregroundColor(numberColor(col, holiday: holiday, selected: selected))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(selected ? Color.brand : Color.clear))
                    .overlay(Circle().stroke(today && !selected ? Color.brand : Color.clear, lineWidth: 1.5))
                mark(dots: dots, log: log)
                Spacer(minLength: 0)
            }
            .padding(.top, 3)
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .top)
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.brandContainer : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(cal.component(.month, from: d)) + "월 " + String(n) + "일, 목표 기록 "
                            + String(focus == nil ? dots.count : (log == nil ? 0 : 1)) + "개")
    }
}

/// 목표 하나를 골랐을 때 달력 아래 3칸 (이번 달 요약)
struct GoalFocusStats: View {
    let goal: Goal
    let logs: [GoalLog]
    let month: Date
    let color: Color

    var body: some View {
        let prefix: String = String(GoalLogic.key(month).prefix(7))
        let mine: [GoalLog] = logs.filter { $0.goalId == goal.id }
        let inMonth: [GoalLog] = mine.filter { $0.date.hasPrefix(prefix) && GoalLogic.hasRecord(goal, $0) }
        let p: GoalLogic.Progress = GoalLogic.progress(goal, logs)
        let m: String = String(Calendar.current.component(.month, from: month)) + "월"
        HStack(spacing: 8) {
            if goal.isHabit {
                stat(m, String(inMonth.count) + "번", color)
                stat("연속", "🔥 " + String(p.streak) + "일", .primary)
                stat("이번 주", String(weekCount(mine)) + "번", .primary)
            } else if GoalLogic.isLedger(goal) {
                let plus: Double = sum(inMonth, positive: true)
                let minus: Double = sum(inMonth, positive: false)
                stat(m + " " + GoalLogic.inLabel(goal.unit), GoalLogic.compact(plus), ledgerPlus)
                stat(m + " " + GoalLogic.outLabel(goal.unit), GoalLogic.compact(minus), ledgerMinus)
                stat(goal.unit == "원" ? "잔액" : "합계", GoalLogic.plainAmount(p.current), .primary)
            } else {
                stat("최근 값", GoalLogic.amount(p.current, goal.unit), .brand)
                stat(m + " 기록", String(inMonth.count) + "번", .primary)
                stat("목표", GoalLogic.amount(goal.target, goal.unit), .primary)
            }
        }
    }

    private func sum(_ ls: [GoalLog], positive: Bool) -> Double {
        var t: Double = 0
        for l in ls {
            for e in l.items where (positive ? e.amount > 0 : e.amount < 0) { t += e.amount }
        }
        return t
    }

    private func weekCount(_ ls: [GoalLog]) -> Int {
        let cal = Calendar.current
        guard let w = cal.dateInterval(of: .weekOfYear, for: Date()) else { return 0 }
        var n = 0
        for l in ls where l.done {
            if let d = GoalLogic.date(fromKey: l.date), w.contains(d) { n += 1 }
        }
        return n
    }

    private func stat(_ key: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(key).font(.caption2).foregroundColor(.subText).lineLimit(1)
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

/// 달력에서 고른 날로 기록하기 (지난 날도 된다)
struct DayRecordRequest: Identifiable {
    let id = UUID()
    let goal: Goal
    let day: Date
    var outgoing = false
    var edit: EntryRef? = nil
}

/// 고른 날짜의 목표별 기록. 기록이 없으면 그 자리에서 [했어요] / [기록]
struct GoalDayPanel: View {
    @EnvironmentObject var model: AppModel
    let goals: [Goal]
    /// nil 이면 전체
    let focus: Goal?
    let day: Date
    let onOpen: (Goal) -> Void
    let onRecord: (DayRecordRequest) -> Void
    var onEdit: (Goal) -> Void = { _ in }
    var onDelete: (Goal) -> Void = { _ in }

    @State private var showAdd = false
    @State private var cancelHabit: Goal?

    var body: some View {
        let key: String = GoalLogic.key(day)
        let todayKey: String = GoalLogic.todayKey()
        let future: Bool = GoalLogic.epochDay(day) > GoalLogic.epochDay(Date())
        let today: Bool = Calendar.current.isDateInToday(day)
        let recorded: [Goal] = goals.filter { g in log(g, key).map { GoalLogic.hasRecord(g, $0) } ?? false }
        let title: String = (today ? "오늘 · " : "") + Fmt.date.string(from: day) + " 기록"
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if let f = focus {
                    Button("상세 페이지 ›") { onOpen(f) }.font(.caption.weight(.bold))
                } else if !future {
                    Text(String(recorded.count) + "개").font(.caption.weight(.bold)).foregroundColor(.brand)
                }
            }
            if let f = focus {
                // 목표 하나: 그 목표의 그날 기록 (저축이면 내역 + 이 날 입금·출금)
                if GoalLogic.isLedger(f) {
                    if future {
                        Text("앞으로 올 날이라 아직 기록할 수 없어요.").font(.subheadline).foregroundColor(.subText)
                    } else {
                        ledgerDay(f, key)
                    }
                } else {
                    line(f, key, future: future, todayMode: false).listBox()
                }
            } else {
                // 위: 고른 날에 실제로 기록한 것만
                if future {
                    Text("앞으로 올 날이라 아직 기록할 수 없어요.").font(.subheadline).foregroundColor(.subText)
                } else if recorded.isEmpty {
                    Text("이 날은 기록이 없어요.").font(.subheadline).foregroundColor(.subText)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(recorded.enumerated()), id: \.element.id) { i, g in
                            if i > 0 { Divider() }
                            dayRow(g, key)
                        }
                    }
                    .listBox()
                }
                if !future && !today {
                    Button { showAdd = true } label: {
                        Text("+ 이 날 기록 추가").font(.subheadline.weight(.heavy)).foregroundColor(.brand)
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.cardBorder, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                    }
                    .buttonStyle(.plain)
                }

                // 아래: 내 목표 전체 (항상 오늘 기준)
                HStack {
                    Text("내 목표").font(.headline)
                    Spacer()
                    Text(String(goals.count) + "개 · 오늘 기준").font(.caption.weight(.bold)).foregroundColor(.brand)
                }
                .padding(.top, 10)
                VStack(spacing: 0) {
                    ForEach(Array(goals.enumerated()), id: \.element.id) { i, g in
                        if i > 0 { Divider() }
                        line(g, todayKey, future: false, todayMode: true)
                    }
                }
                .listBox()
            }
        }
        .sheet(isPresented: $showAdd) {
            DayAddSheet(goals: goals, day: day, onRecord: onRecord).environmentObject(model)
        }
        .alert("체크 취소", isPresented: Binding(get: { cancelHabit != nil }, set: { if !$0 { cancelHabit = nil } })) {
            Button("취소하기", role: .destructive) {
                if let g = cancelHabit { Task { await model.setHabit(g, done: false, date: GoalLogic.key(day)) } }
                cancelHabit = nil
            }
            Button("그대로 두기", role: .cancel) { cancelHabit = nil }
        } message: {
            Text(Fmt.date.string(from: day) + " \"" + (cancelHabit?.title ?? "") + "\" 체크를 취소할까요?")
        }
    }

    /// 위 칸 한 줄: 그날 기록한 목표 (보기 전용, 누르면 고치기·취소)
    private func dayRow(_ g: Goal, _ key: String) -> some View {
        let l: GoalLog? = log(g, key)
        let c: Color = GoalStyle.color(g, in: goals)
        return Button {
            if g.isHabit { cancelHabit = g }
            else if GoalLogic.isLedger(g) { onOpen(g) }
            else { onRecord(DayRecordRequest(goal: g, day: day)) }
        } label: {
            HStack(spacing: 10) {
                icon(g)
                VStack(alignment: .leading, spacing: 1) {
                    Text(g.title).font(.subheadline.weight(.bold)).lineLimit(1)
                    Text(detail(g, l)).font(.caption).foregroundColor(.subText).lineLimit(1)
                }
                Spacer()
                dayValue(g, l, c)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func dayValue(_ g: Goal, _ l: GoalLog?, _ c: Color) -> some View {
        if g.isHabit {
            Text("✓").font(.headline.weight(.heavy)).foregroundColor(c)
        } else if GoalLogic.isLedger(g) {
            let sum: Double = (l?.items ?? []).reduce(0) { $0 + $1.amount }
            Text(GoalLogic.signed(sum, g.unit)).font(.subheadline.weight(.heavy)).foregroundColor(ledgerColor(sum))
        } else {
            Text(GoalLogic.amount(l?.value ?? 0, g.unit)).font(.subheadline.weight(.heavy)).foregroundColor(.brand)
        }
    }

    private func log(_ g: Goal, _ key: String) -> GoalLog? {
        model.goalLogs.first { $0.goalId == g.id && $0.date == key }
    }

    private func icon(_ g: Goal) -> some View {
        let c: Color = GoalStyle.color(g, in: goals)
        return Text(goalEmoji(g)).font(.system(size: 15))
            .frame(width: 32, height: 32)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(c.opacity(0.22)))
    }

    private func detail(_ g: Goal, _ l: GoalLog?) -> String {
        guard let l, GoalLogic.hasRecord(g, l) else { return "기록 없음" }
        if GoalLogic.isLedger(g) {
            var parts: [String] = []
            for e in l.items.prefix(3) {
                parts.append(e.note.isEmpty ? (e.amount >= 0 ? GoalLogic.inLabel(g.unit) : GoalLogic.outLabel(g.unit)) : e.note)
            }
            if l.items.count > 3 { parts.append("외 " + String(l.items.count - 3) + "건") }
            return parts.joined(separator: " · ")
        }
        if g.isHabit { return l.note.isEmpty ? "했어요" : l.note }
        return l.note.isEmpty ? "기록했어요" : l.note
    }

    /// 진행 막대 옆 한 줄 요약: 🔥 연속 / 잔액 / 지금 값
    private func summary(_ g: Goal, _ p: GoalLogic.Progress) -> String {
        let pct: String = String(Int(p.ratio * 100)) + "%"
        if g.isHabit {
            let s: String = "🔥 " + String(p.streak) + "일 연속 · 총 " + String(Int(p.current)) + "일"
            return g.target > 0 ? pct + " · " + s : s
        }
        if GoalLogic.isLedger(g) {
            return pct + " · " + (g.unit == "원" ? "잔액 " : "합계 ") + GoalLogic.total(p.current, g.unit)
        }
        return pct + " · 지금 " + GoalLogic.amount(p.current, g.unit)
    }

    /// 한 목표 한 줄: 이름 · D-day · ⋯ / 진행 막대 + 요약 / 고른 날의 기록 + 버튼
    private func line(_ g: Goal, _ key: String, future: Bool, todayMode: Bool) -> some View {
        let l: GoalLog? = log(g, key)
        let has: Bool = l.map { GoalLogic.hasRecord(g, $0) } ?? false
        let p: GoalLogic.Progress = GoalLogic.progress(g, model.goalLogs)
        let c: Color = GoalStyle.color(g, in: goals)
        let ratio: Double = max(0.02, min(1, p.ratio))
        let showBar: Bool = !g.isHabit || g.target > 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                icon(g)
                Text(g.title).font(.subheadline.weight(.bold)).lineLimit(1)
                Spacer(minLength: 4)
                if let d = GoalLogic.dDay(g) {
                    Text(d).font(.caption2.weight(.heavy)).foregroundColor(.brand)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.brandContainer))
                }
                Menu {
                    Button { onEdit(g) } label: { Label("수정", systemImage: "pencil") }
                    Button(role: .destructive) { onDelete(g) } label: { Label("삭제", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis").foregroundColor(.subText).padding(.horizontal, 6).padding(.vertical, 8)
                }
                .accessibilityLabel(g.title + " 메뉴")
            }
            HStack(spacing: 8) {
                if showBar {
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.cardBorder)
                        Capsule().fill(c).frame(width: 90 * ratio)
                    }
                    .frame(width: 90, height: 5)
                }
                Text(summary(g, p)).font(.caption).foregroundColor(.subText).lineLimit(1)
            }
            .padding(.leading, 42)
            HStack {
                Text(future ? "앞으로 올 날이에요" : (todayMode ? (has ? "✓ 오늘 기록했어요" : "오늘 아직 안 했어요") : detail(g, l)))
                    .font(.caption).foregroundColor(todayMode && has ? .brand : .subText).lineLimit(1)
                Spacer()
                if !future { trailing(g, l, has: has, todayMode: todayMode) }
            }
            .padding(.leading, 42)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture { onOpen(g) }
    }

    @ViewBuilder
    private func trailing(_ g: Goal, _ l: GoalLog?, has: Bool, todayMode: Bool) -> some View {
        let when: Date = todayMode ? Date() : day
        if todayMode && !g.isHabit {
            // 내 목표: 숫자 목표는 오늘 몇 번이든 더 적을 수 있다
            smallButton("기록", .brand) { onRecord(DayRecordRequest(goal: g, day: when)) }
        } else if g.isHabit {
            let c: Color = GoalStyle.color(g, in: goals)
            if has {
                Button {
                    Task { await model.setHabit(g, done: false, date: GoalLogic.key(when)) }
                } label: {
                    Text("✓ 했어요").font(.caption.weight(.heavy)).foregroundColor(c)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(g.title + " 했어요, 누르면 취소")
            } else {
                smallButton(todayMode ? "오늘 했어요" : "했어요", c) {
                    Task { await model.setHabit(g, done: true, date: GoalLogic.key(when)) }
                }
            }
        } else if GoalLogic.isLedger(g) {
            if has, let l {
                let sum: Double = l.items.reduce(0) { $0 + $1.amount }
                Text(GoalLogic.signed(sum, g.unit)).font(.subheadline.weight(.heavy)).foregroundColor(ledgerColor(sum))
            } else {
                smallButton("기록", .brand) { onRecord(DayRecordRequest(goal: g, day: day)) }
            }
        } else {
            if has, let l {
                Text(GoalLogic.amount(l.value ?? 0, g.unit)).font(.subheadline.weight(.heavy)).foregroundColor(.brand)
            } else {
                smallButton("기록", .brand) { onRecord(DayRecordRequest(goal: g, day: day)) }
            }
        }
    }

    private func smallButton(_ t: String, _ c: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.caption.weight(.heavy)).foregroundColor(.white)
                .padding(.horizontal, 11).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(c))
        }
        .buttonStyle(.plain)
    }

    /// 저축 목표 하나를 골랐을 때: 그날 내역 + [+ 이 날 입금] [− 이 날 출금]
    private func ledgerDay(_ g: Goal, _ key: String) -> some View {
        let l: GoalLog? = log(g, key)
        let items: [GoalEntry] = l?.items ?? []
        return VStack(spacing: 0) {
            if items.isEmpty {
                Text("이 날은 내역이 없어요.").font(.subheadline).foregroundColor(.subText)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
            ForEach(0..<items.count, id: \.self) { i in
                let e: GoalEntry = items[i]
                let kind: String = e.amount >= 0 ? GoalLogic.inLabel(g.unit) : GoalLogic.outLabel(g.unit)
                let name: String = e.note.isEmpty ? kind : kind + " · " + e.note
                Button {
                    if let l { onRecord(DayRecordRequest(goal: g, day: day, outgoing: e.amount < 0, edit: EntryRef(log: l, index: i))) }
                } label: {
                    HStack(spacing: 10) {
                        icon(g)
                        Text(name).font(.subheadline.weight(.bold)).lineLimit(1)
                        Spacer()
                        Text(GoalLogic.signed(e.amount, g.unit)).font(.subheadline.weight(.heavy)).foregroundColor(ledgerColor(e.amount))
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider()
            }
            HStack(spacing: 8) {
                Button { onRecord(DayRecordRequest(goal: g, day: day)) } label: {
                    Text("+ 이 날 " + GoalLogic.inLabel(g.unit)).font(.subheadline.weight(.heavy))
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(ledgerPlus))
                        .foregroundColor(.white)
                }
                Button { onRecord(DayRecordRequest(goal: g, day: day, outgoing: true)) } label: {
                    Text("− 이 날 " + GoalLogic.outLabel(g.unit)).font(.subheadline.weight(.heavy))
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .foregroundColor(ledgerMinus)
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(ledgerMinus, lineWidth: 1.5))
                }
            }
            .buttonStyle(.plain)
            .padding(12)
        }
        .listBox()
    }
}

/// 지난 날 "+ 이 날 기록 추가": 어느 목표에 적을지 고르기
struct DayAddSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let goals: [Goal]
    let day: Date
    let onRecord: (DayRecordRequest) -> Void

    var body: some View {
        let key: String = GoalLogic.key(day)
        NavigationStack {
            List {
                Section {
                    ForEach(goals) { g in
                        let has: Bool = model.goalLogs.first { $0.goalId == g.id && $0.date == key }
                            .map { GoalLogic.hasRecord(g, $0) } ?? false
                        HStack(spacing: 10) {
                            Text(goalEmoji(g)).font(.system(size: 15)).frame(width: 32, height: 32)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(GoalStyle.color(g, in: goals).opacity(0.22)))
                            Text(g.title).font(.subheadline.weight(.bold)).lineLimit(1)
                            Spacer()
                            if g.isHabit {
                                if has {
                                    Text("기록함").font(.caption).foregroundColor(.subText)
                                } else {
                                    Button("했어요") {
                                        Task {
                                            await model.setHabit(g, done: true, date: key)
                                            dismiss()
                                        }
                                    }
                                    .buttonStyle(.borderedProminent).tint(GoalStyle.color(g, in: goals))
                                }
                            } else {
                                Button(has ? "기록함 · 더 적기" : "기록") { open(g) }
                                    .buttonStyle(.bordered).tint(.brand)
                            }
                        }
                    }
                } header: {
                    Text("어느 목표에 적을까요?")
                }
            }
            .navigationTitle(Fmt.date.string(from: day) + "에 기록하기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    /// 숫자 기록은 이 창을 닫고 입력 창을 연다 (창 두 개가 겹치지 않게)
    private func open(_ g: Goal) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            onRecord(DayRecordRequest(goal: g, day: day))
        }
    }
}

private extension View {
    /// 안쪽 여백 없는 카드 (줄 목록용)
    func listBox() -> some View {
        self.frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.cardBorder, lineWidth: 1))
    }
}
