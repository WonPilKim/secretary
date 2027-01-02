import SwiftUI
import AppIntents

/// 건강 앱 기록으로 목표 자동 기록 (iPhone: 단축어 방식)
/// Swift Playgrounds 는 HealthKit 권한을 넣을 수 없어서, 건강 앱은 사용자의 단축어가 읽고
/// 말비서는 단축어 동작 "건강 기록 보내기"로 숫자(하루 합계)만 받는다.
/// 추천 설정: 단축어 자동화 "알람이 멈출 때" → 어제 기록 보내기 + 브리핑 듣기
enum HealthSource: String, CaseIterable, Identifiable {
    case steps, run, workout, weight
    var id: String { rawValue }

    var label: String {
        switch self {
        case .steps: return "👟 걸음 수"
        case .run: return "🏃 달린 거리 (km)"
        case .workout: return "💪 운동 시간 (분)"
        case .weight: return "⚖️ 체중 (kg)"
        }
    }
    /// 동의 화면의 항목 글
    var consentItem: String {
        switch self {
        case .steps: return "하루 걸음 수 (합계)"
        case .run: return "달리기 기록 (날짜·거리)"
        case .workout: return "하루 운동 시간 (합계)"
        case .weight: return "체중"
        }
    }
    func spoken(_ v: Double) -> String {
        switch self {
        case .steps: return "\(GoalLogic.amount(v, "", withUnit: false))걸음"
        case .run: return String(format: "%.1fkm", v)
        case .workout: return "\(Int(v.rounded()))분"
        case .weight: return String(format: "%.1fkg", v)
        }
    }
    /// 매일 체크 목표의 기본 기준
    var defaultThreshold: Double {
        switch self {
        case .steps: return 10000
        case .workout: return 30
        case .run, .weight: return 0
        }
    }
}

enum HealthSync {
    static let consentKey = "malbiseo.health.consent"
    static let linksKey = "malbiseo.health.links"
    static let pendingKey = "malbiseo.health.pending"
    static let lastKey = "malbiseo.health.last"
    static var allKeys: [String] { [consentKey, linksKey, pendingKey, lastKey] }
    /// 자동 기록에 붙이는 표시 (같은 날 다시 보내면 이 줄을 바꾼다)
    static let mark = "⌚ 건강 앱"

    // MARK: 목표 ↔ 건강 기록 연결 (이 기기에만 저장)

    struct Link: Codable, Equatable {
        var source: String
        /// 매일 체크 목표: 이만큼 넘으면 ✓ (걸음 수·운동 분)
        var threshold: Double
        var kind: HealthSource? { HealthSource(rawValue: source) }
    }

    static func links() -> [String: Link] {
        guard let d = UserDefaults.standard.data(forKey: linksKey),
              let m = try? JSONDecoder().decode([String: Link].self, from: d) else { return [:] }
        return m
    }
    static func link(_ goalId: String) -> Link? { links()[goalId] }
    static func setLink(_ goalId: String, _ link: Link?) {
        var m = links()
        m[goalId] = link
        if let d = try? JSONEncoder().encode(m) { UserDefaults.standard.set(d, forKey: linksKey) }
    }

    /// 목표 종류에 맞는 건강 기록
    static func options(for g: Goal) -> [HealthSource] {
        if g.isHabit { return [.steps, .run, .workout] }
        if g.cumulative { return [.run, .steps, .workout] }
        return [.weight]
    }

    // MARK: 단축어가 보낸 값

    struct Payload: Codable {
        var date: String
        var steps: Double?
        var runKm: Double?
        var workoutMin: Double?
        var weight: Double?

        func value(_ s: HealthSource) -> Double? {
            switch s {
            case .steps: return steps
            case .run: return runKm
            case .workout: return workoutMin
            case .weight: return weight
            }
        }
    }

    /// 받은 값을 줄 세워 둔다 (지난 기록은 여러 날이 한꺼번에 온다). 같은 날은 나중 값이 이긴다
    static func enqueue(_ p: Payload) {
        var q = queue().filter { $0.date != p.date }
        q.append(p)
        if let d = try? JSONEncoder().encode(Array(q.suffix(400))) { UserDefaults.standard.set(d, forKey: pendingKey) }
    }
    private static func queue() -> [Payload] {
        guard let d = UserDefaults.standard.data(forKey: pendingKey) else { return [] }
        if let q = try? JSONDecoder().decode([Payload].self, from: d) { return q }
        if let one = try? JSONDecoder().decode(Payload.self, from: d) { return [one] }
        return []
    }
    static var hasPending: Bool { UserDefaults.standard.data(forKey: pendingKey) != nil }

    /// 브리핑용 마지막 요약 (이 기기에만, 날짜와 한 줄)
    struct Last: Codable { var date: String; var speech: String; var lines: [String] }
    static func last() -> Last? {
        guard let d = UserDefaults.standard.data(forKey: lastKey) else { return nil }
        return try? JSONDecoder().decode(Last.self, from: d)
    }

    /// 한 번 적용한 결과: 비서 화면에 보여 줄 줄들
    struct ApplyResult { var lines: [String]; var days: Int }

    @MainActor private static var running: Task<ApplyResult?, Never>?

    /// 받아 둔 값이 있으면 연결한 목표에 기록한다. 여러 곳에서 불러도 한 번만 한다
    @MainActor @discardableResult
    static func applyPending(model: AppModel) async -> ApplyResult? {
        if let t = running { return await t.value }
        let q = queue()
        UserDefaults.standard.removeObject(forKey: pendingKey)
        guard !q.isEmpty else { return nil }
        let t = Task { @MainActor in await apply(q, model: model) }
        running = t
        let r = await t.value
        running = nil
        return r
    }

    /// 목표 하나에 하루치를 넣은 결과
    private struct Done { var goalId: String; var value: Double; var checked: Bool }

    @MainActor private static func apply(_ queue: [Payload], model: AppModel) async -> ApplyResult? {
        // 동의하지 않았으면 받은 값은 쓰지 않고 버린다
        guard UserDefaults.standard.bool(forKey: consentKey) else { return nil }
        let today = GoalLogic.todayKey()
        let yesterday = GoalLogic.key(Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date())
        let oldest = GoalLogic.key(Calendar.current.date(byAdding: .day, value: -400, to: Date()) ?? Date())
        // 미래 날짜·너무 오래된 날짜는 빼고, 날짜 순서대로
        let days = queue.filter { $0.date <= today && $0.date >= oldest }.sorted { $0.date < $1.date }
        var done: [Done] = []
        var skipped: [String] = []
        for p in days {
            for (goalId, l) in links() {
                guard let g = model.goals.first(where: { $0.id == goalId }), let s = l.kind,
                      let v = p.value(s), v > 0 else { continue }
                if g.isHabit {
                    let need = l.threshold > 0 ? l.threshold : s.defaultThreshold
                    guard s == .run ? v > 0 : v >= need else {
                        if days.count == 1 { skipped.append("🎯 \(g.title): \(s.spoken(v)) (기준 \(s.spoken(need))에 못 미쳐 체크하지 않았어요)") }
                        continue
                    }
                    if await model.setHabit(g, done: true, note: "\(mark) · \(s.spoken(v))", date: p.date) {
                        done.append(Done(goalId: g.id, value: v, checked: true))
                    }
                } else if g.cumulative {
                    // 같은 날 건강 앱 기록이 이미 있으면 지우고 새 값으로 (두 번 더해지지 않게)
                    await removeMarked(goalId: g.id, date: p.date, model: model)
                    if await model.addEntry(g, date: p.date, amount: v, note: mark) != nil {
                        done.append(Done(goalId: g.id, value: v, checked: false))
                    }
                } else if await model.recordNumber(g, input: v, note: mark, date: p.date) != nil {
                    done.append(Done(goalId: g.id, value: v, checked: false))
                }
            }
        }

        // 비서 화면에 보여 줄 줄: 하루치면 자세히, 여러 날이면 목표마다 합쳐서
        var lines: [String] = []
        let single = days.count == 1
        let dayText = single ? (days[0].date == today ? "오늘" : days[0].date == yesterday ? "어제" : (Stamp.parseDay(days[0].date).map(Stamp.dayLabel) ?? days[0].date)) : ""
        for g in model.goals {
            let mine = done.filter { $0.goalId == g.id }
            guard !mine.isEmpty else { continue }
            let prog = GoalLogic.progress(g, model.goalLogs)
            if g.isHabit {
                lines.append(single ? "✅ \(g.title) \(dayText) 완료" : "✅ \(g.title): \(mine.count)일 체크")
            } else if g.cumulative {
                let sum = mine.reduce(0) { $0 + $1.value }
                lines.append((single ? "🏃 \(g.title) +" : "🏃 \(g.title): \(mine.count)일치 +") + "\(GoalLogic.amount(sum, g.unit)) · 지금까지 \(GoalLogic.summary(g, prog))")
            } else if let v = mine.last?.value {
                lines.append(single ? "⚖️ \(g.title) \(GoalLogic.amount(v, g.unit))" : "⚖️ \(g.title): \(mine.count)일치 (마지막 \(GoalLogic.amount(v, g.unit)))")
            }
        }
        lines += skipped

        // 브리핑에서 읽을 한마디 (어제·오늘 기록이 있을 때): "어제 8,200걸음 걸었고, 5.2km 달렸어요."
        if let p = days.last(where: { $0.date == yesterday || $0.date == today }) {
            let word = p.date == today ? "오늘" : "어제"
            var parts: [String] = []
            if let v = p.steps, v > 0 { parts.append("\(HealthSource.steps.spoken(v)) 걸었고") }
            if let v = p.runKm, v > 0 { parts.append("\(HealthSource.run.spoken(v)) 달렸고") }
            if let v = p.workoutMin, v > 0 { parts.append("\(HealthSource.workout.spoken(v)) 운동했고") }
            var speech = ""
            if !parts.isEmpty {
                let t = "\(word) " + parts.joined(separator: ", ")
                speech = String(t.dropLast(1)) + "어요."
            }
            let last = Last(date: p.date, speech: speech, lines: single ? lines : [])
            if let d = try? JSONEncoder().encode(last) { UserDefaults.standard.set(d, forKey: lastKey) }
        }
        return ApplyResult(lines: lines, days: days.count)
    }

    /// 그날 건강 앱으로 넣은 가계부 줄 지우기
    @MainActor private static func removeMarked(goalId: String, date: String, model: AppModel) async {
        for _ in 0..<5 {
            guard let log = model.goalLogs.first(where: { $0.goalId == goalId && $0.date == date }),
                  let i = log.items.lastIndex(where: { $0.note == mark }) else { return }
            await model.removeEntry(log, at: i)
        }
    }

    /// 자동 기록을 끌 때: 건강 앱으로 넣은 기록 모두 지우기
    @MainActor static func removeAll(goal g: Goal, model: AppModel) async {
        let logs = model.goalLogs.filter { $0.goalId == g.id }
        for log in logs {
            if GoalLogic.isLedger(g) {
                await removeMarked(goalId: g.id, date: log.date, model: model)
            } else if log.note.hasPrefix(mark) {
                await model.deleteGoalLog(log)
            }
        }
    }
}

// MARK: 단축어 동작

@available(iOS 16.0, *)
enum HealthDay: String, AppEnum {
    case yesterday, today
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "날짜"
    static var caseDisplayRepresentations: [HealthDay: DisplayRepresentation] = [
        .yesterday: "어제",
        .today: "오늘"
    ]
}

/// 단축어 "건강 기록 보내기": 건강 앱에서 찾은 하루 합계를 받아 연결한 목표에 기록하고, 브리핑을 연다
@available(iOS 16.0, *)
struct SendHealthIntent: AppIntent {
    static var title: LocalizedStringResource = "건강 기록 보내기"
    static var description = IntentDescription("건강 앱에서 찾은 걸음 수·달린 거리·운동 시간·체중을 말비서 목표에 기록해요. 알람이 멈출 때 실행하면 어제 기록을 넣고 브리핑을 읽어 줘요.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "날짜", default: .yesterday)
    var day: HealthDay
    @Parameter(title: "걸음 수")
    var steps: Double?
    @Parameter(title: "달린 거리 (km)")
    var runKm: Double?
    @Parameter(title: "운동 시간 (분)")
    var workoutMin: Double?
    @Parameter(title: "체중 (kg)")
    var weight: Double?
    @Parameter(title: "브리핑 듣기", default: true)
    var briefing: Bool

    @MainActor
    func perform() async throws -> some IntentResult {
        let date = day == .today ? Date() : (Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date())
        HealthSync.enqueue(HealthSync.Payload(date: GoalLogic.key(date), steps: steps, runKm: runKm,
                                              workoutMin: workoutMin, weight: weight))
        NotificationRouter.shared.healthPending = true
        if briefing { NotificationRouter.shared.openBriefing = true }
        return .result()
    }
}

/// 단축어 "지난 건강 기록 보내기": 정한 날의 기록을 줄 세워 둔다 (앱을 열지 않는다).
/// 반복 동작과 함께 쓰면 지난 30일 기록을 한 번에 보내고, 말비서를 열면 목표에 들어간다
@available(iOS 16.0, *)
struct SendPastHealthIntent: AppIntent {
    static var title: LocalizedStringResource = "지난 건강 기록 보내기"
    static var description = IntentDescription("정한 날의 걸음 수·달린 거리·운동 시간·체중을 보내요. 반복과 함께 쓰면 지난 기록을 한 번에 채울 수 있어요. 말비서를 열면 목표에 들어가요.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "날짜")
    var date: Date
    @Parameter(title: "걸음 수")
    var steps: Double?
    @Parameter(title: "달린 거리 (km)")
    var runKm: Double?
    @Parameter(title: "운동 시간 (분)")
    var workoutMin: Double?
    @Parameter(title: "체중 (kg)")
    var weight: Double?

    @MainActor
    func perform() async throws -> some IntentResult {
        HealthSync.enqueue(HealthSync.Payload(date: GoalLogic.key(date), steps: steps, runKm: runKm,
                                              workoutMin: workoutMin, weight: weight))
        NotificationRouter.shared.healthPending = true
        return .result()
    }
}

// MARK: 목표 상세 화면 카드

struct GoalHealthCard: View {
    let goal: Goal
    @EnvironmentObject var model: AppModel
    @AppStorage(HealthSync.consentKey) private var consent = false
    @State private var link: HealthSync.Link?
    @State private var consentFor: HealthSource?
    @State private var askRemove = false
    @State private var showGuide = false
    @State private var guideTab = 0

    private var selection: Binding<String> {
        Binding(
            get: { link?.source ?? "" },
            set: { v in
                guard let s = HealthSource(rawValue: v) else {
                    if link != nil { askRemove = true }
                    return
                }
                if consent { save(s) } else { consentFor = s }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("⌚ 건강 앱에서 자동 기록").font(.headline)
            Text("단축어가 건강 앱 기록을 이 목표에 보내 줘요. 알람을 끌 때 어제 기록을 넣고 브리핑을 읽어 주도록 한 번만 설정하면 돼요.")
                .font(.caption).foregroundColor(.subText)
            Picker("가져올 기록", selection: selection) {
                Text("끄기").tag("")
                ForEach(HealthSync.options(for: goal)) { s in Text(s.label).tag(s.rawValue) }
            }
            if let l = link, let s = l.kind {
                if goal.isHabit && (s == .steps || s == .workout) {
                    Stepper(value: Binding(get: { l.threshold > 0 ? l.threshold : s.defaultThreshold },
                                           set: { v in save(s, threshold: v) }),
                            in: s == .steps ? 1000...50000 : 5...300, step: s == .steps ? 1000 : 5) {
                        Text("\(s.spoken(l.threshold > 0 ? l.threshold : s.defaultThreshold)) 넘으면 ✓").font(.subheadline)
                    }
                } else if goal.isHabit && s == .run {
                    Text("달리기 기록이 있는 날 ✓").font(.subheadline)
                }
                Button { guideTab = 0; showGuide = true } label: {
                    Label("단축어 설정 방법", systemImage: "list.number").font(.subheadline.weight(.semibold))
                }
                Button { guideTab = 1; showGuide = true } label: {
                    Label("지난 기록 가져오기", systemImage: "clock.arrow.circlepath").font(.subheadline.weight(.semibold))
                }
                Text("같은 날 다시 보내면 그날 값으로 바뀌어요 (두 번 더해지지 않아요). 자동 기록에는 ⌚ 건강 앱 표시가 붙어요.")
                    .font(.caption2).foregroundColor(.subText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).card()
        .onAppear { link = HealthSync.link(goal.id) }
        .sheet(item: $consentFor) { s in
            HealthConsentSheet(goal: goal, source: s) {
                consent = true
                save(s)
                consentFor = nil
                guideTab = 0
                showGuide = true
            } onCancel: { consentFor = nil }
        }
        .sheet(isPresented: $showGuide) { HealthGuideSheet(tab: guideTab) }
        .confirmationDialog("자동 기록을 끌까요?", isPresented: $askRemove, titleVisibility: .visible) {
            Button("끄고 가져온 기록도 지우기", role: .destructive) {
                HealthSync.setLink(goal.id, nil)
                link = nil
                Task { await HealthSync.removeAll(goal: goal, model: model) }
            }
            Button("끄기만 하기") {
                HealthSync.setLink(goal.id, nil)
                link = nil
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("끄면 더 이상 가져오지 않아요.")
        }
    }

    private func save(_ s: HealthSource, threshold: Double? = nil) {
        let l = HealthSync.Link(source: s.rawValue, threshold: threshold ?? (link?.source == s.rawValue ? link?.threshold ?? 0 : 0))
        HealthSync.setLink(goal.id, l)
        link = l
    }
}

/// 따로 받는 동의 (선택)
struct HealthConsentSheet: View {
    let goal: Goal
    let source: HealthSource
    let onAgree: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("건강 정보 이용 동의 (선택)").font(.title3.weight(.heavy))
                    Text("목표를 자동으로 기록하려면 건강 정보 이용에 동의가 필요해요.")
                        .font(.subheadline).foregroundColor(.subText)
                    VStack(spacing: 0) {
                        KeyValueRow(key: "항목", value: source.consentItem)
                        Divider()
                        KeyValueRow(key: "목적", value: "\"\(goal.title)\" 목표 자동 기록")
                        Divider()
                        KeyValueRow(key: "보관", value: "목표 기록으로 보관, 끄면서 지우거나 탈퇴하면 삭제")
                        Divider()
                        KeyValueRow(key: "가져오는 곳", value: "iPhone 건강 앱 (단축어가 보낸 하루 합계만)")
                    }
                    .padding(12).card()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("• 동의하지 않아도 말비서를 그대로 쓸 수 있어요. 말로 기록하면 돼요.")
                        Text("• 달린 경로(위치)·심박수·수면은 받지 않아요.")
                        Text("• 광고나 다른 목적에는 쓰지 않아요.")
                        Text("• 건강 앱을 읽을지는 단축어 앱에서 한 번 더 물어봐요.")
                    }
                    .font(.footnote).foregroundColor(.subText)
                    Button(action: onAgree) {
                        Text("동의하고 켜기").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(Color.brand).foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    Button(action: onCancel) {
                        Text("동의하지 않음").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(Color.cardBorder.opacity(0.6)).foregroundColor(.primary)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(20)
            }
            .background(Color.appBackground.ignoresSafeArea())
        }
        .interactiveDismissDisabled()
    }
}

/// 단축어 설정 방법: 매일 자동(알람) / 지난 기록 가져오기(한 번만)
struct HealthGuideSheet: View {
    @State var tab: Int
    @Environment(\.dismiss) private var dismiss

    private let daily = [
        "단축어 앱 → 오른쪽 위 + → 새 단축어 이름 \"말비서 아침\"",
        "동작 추가 → \"건강 샘플 찾기\" → 종류 \"걸음\", 날짜를 어제로 (걸음 수를 쓸 때)",
        "동작 추가 → \"통계 계산\" → \"합계\" (위에서 찾은 걸음)",
        "달린 거리도 쓰면: \"건강 샘플 찾기\" → 종류 \"운동\", 운동 종류 \"달리기\", 날짜 어제 → 거리 \"합계\"",
        "동작 추가 → \"말비서\" → \"건강 기록 보내기\" → 걸음 수·달린 거리에 위 합계를 넣고, 날짜 \"어제\", 브리핑 듣기 켬",
        "단축어 앱 → 자동화 → + → \"알람\" → \"알람이 멈출 때\" → \"말비서 아침\" 고르고 \"즉시 실행\""
    ]
    private let past = [
        "단축어 앱 → + → 새 단축어 이름 \"말비서 지난 기록\"",
        "동작 추가 → \"반복\" → 30회 (가져올 날 수)",
        "반복 안에 → \"날짜 조정\" → 현재 날짜에서 \"반복 색인\"만큼 일(day) 빼기",
        "반복 안에 → \"건강 샘플 찾기\" → 종류 \"걸음\", 날짜가 위에서 조정한 날짜인 것 → \"통계 계산\" \"합계\"",
        "달린 거리도 쓰면: 같은 방법으로 종류 \"운동\", 운동 종류 \"달리기\" → 거리 \"합계\"",
        "반복 안에 → \"말비서\" → \"지난 건강 기록 보내기\" → 날짜는 조정한 날짜, 걸음 수·달린 거리에 합계",
        "단축어를 한 번 실행하고 (몇 분 걸릴 수 있어요) 말비서를 열면 목표에 들어가요"
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("", selection: $tab) {
                        Text("매일 자동 (알람)").tag(0)
                        Text("지난 기록 가져오기").tag(1)
                    }
                    .pickerStyle(.segmented)
                    Text(tab == 0
                         ? "알람을 끄면 어제 기록을 목표에 넣고, 바로 아침 브리핑을 읽어 줘요. 한 번만 설정하면 매일 자동이에요."
                         : "목표를 만들기 전의 기록도 채울 수 있어요. 한 번만 실행하면 돼요. 같은 날을 다시 보내도 그날 값으로 바뀌어 두 번 더해지지 않아요.")
                        .font(.subheadline)
                    ForEach(Array((tab == 0 ? daily : past).enumerated()), id: \.offset) { i, t in
                        HStack(alignment: .top, spacing: 10) {
                            Text("\(i + 1)").font(.caption.bold()).foregroundColor(.white)
                                .frame(width: 22, height: 22).background(Color.brand).clipShape(Circle())
                            Text(t).font(.subheadline)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("💡 알아 두세요").font(.subheadline.weight(.bold))
                        if tab == 0 {
                            Text("• 폰이 잠겨 있으면 건강 기록을 읽지 못해요. 그래서 알람을 끌 때(폰을 쓰는 순간) 어제 기록을 보내는 걸 추천해요.")
                            Text("• 건강 앱이 허용을 물으면 필요한 항목(걸음·운동)만 허용해 주세요.")
                            Text("• 예전에 만든 \"알람 → 브리핑 듣기\" 자동화가 있으면 이걸로 바꾸면 돼요.")
                        } else {
                            Text("• 이미 말로 적은 기록은 그대로 둬요. 같은 러닝을 말로도 적었다면 거리가 두 번 들어갈 수 있으니, 그날 말로 적은 기록을 지워 주세요.")
                            Text("• 한 번에 30일 정도를 추천해요. 너무 많으면 단축어가 느려질 수 있어요.")
                            Text("• 실행하는 동안 폰을 잠그지 마세요. 잠기면 건강 기록을 읽지 못해요.")
                        }
                    }
                    .font(.footnote).foregroundColor(.subText)
                    .padding(12)
                    .background(Color.orange.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(20)
            }
            .background(Color.appBackground.ignoresSafeArea())
            .navigationTitle("단축어 설정 방법")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } } }
        }
    }
}
