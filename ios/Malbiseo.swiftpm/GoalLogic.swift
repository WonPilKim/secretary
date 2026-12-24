import Foundation

/// 목표 진행 상황 계산과 숫자 표시 (안드로이드 GoalLogic 과 같은 규칙)
enum GoalLogic {
    // MARK: 날짜

    private static let keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// 기록 날짜 키 "yyyy-MM-dd" (이 기기 시간대 기준)
    static func key(_ d: Date) -> String { keyFormatter.string(from: d) }
    static func todayKey() -> String { key(Date()) }
    static func date(fromKey k: String) -> Date? { keyFormatter.date(from: k) }

    private static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// 날짜 → 1970-01-01 부터 날 수 (안드로이드 LocalDate.toEpochDay 와 같은 값)
    static func epochDay(_ d: Date) -> Int64 {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        let u = utc.date(from: c) ?? d
        return Int64(floor(u.timeIntervalSince1970 / 86400))
    }

    /// 1970-01-01 부터 날 수 → 이 기기 시간대의 그날 0시
    static func date(fromEpochDay n: Int64) -> Date {
        let u = Date(timeIntervalSince1970: Double(n) * 86400)
        let c = utc.dateComponents([.year, .month, .day], from: u)
        return Calendar.current.date(from: c) ?? u
    }

    // MARK: 진행 상황

    struct Progress {
        /// 0 ~ 1
        var ratio: Double
        /// 숫자 목표: 지금 값 (저축 합계 또는 최근 체중). 매일 체크: 한 날 수
        var current: Double
        /// 매일 체크: 오늘까지 이어서 한 날 수
        var streak: Int
        var loggedToday: Bool
    }

    static func progress(_ g: Goal, _ logs: [GoalLog]) -> Progress {
        let mine = logs.filter { $0.goalId == g.id }
        let today = todayKey()
        if g.isHabit {
            let doneDays = Set(mine.filter { $0.done }.map { $0.date })
            let ratio = g.target > 0 ? Double(doneDays.count) / g.target : 0
            return Progress(ratio: min(max(ratio, 0), 1), current: Double(doneDays.count),
                            streak: streak(doneDays), loggedToday: doneDays.contains(today))
        }
        let withValue = mine.filter { $0.value != nil }
        let loggedToday = withValue.contains { $0.date == today }
        if g.cumulative {
            let total = withValue.reduce(0) { $0 + ($1.value ?? 0) }
            let ratio = g.target > 0 ? total / g.target : 0
            return Progress(ratio: min(max(ratio, 0), 1), current: total, streak: 0, loggedToday: loggedToday)
        }
        let latest = withValue.max { $0.date < $1.date }?.value ?? g.startValue
        let span = g.target - g.startValue
        let ratio = span == 0 ? (latest == g.target ? 1 : 0) : (latest - g.startValue) / span
        return Progress(ratio: min(max(ratio, 0), 1), current: latest, streak: 0, loggedToday: loggedToday)
    }

    /// 오늘(오늘 안 했으면 어제)부터 거꾸로 이어서 한 날 수
    static func streak(_ doneDays: Set<String>) -> Int {
        let cal = Calendar.current
        var d = Date()
        if !doneDays.contains(key(d)) { d = cal.date(byAdding: .day, value: -1, to: d) ?? d }
        var n = 0
        while doneDays.contains(key(d)) {
            n += 1
            d = cal.date(byAdding: .day, value: -1, to: d) ?? d
        }
        return n
    }

    /// "D-123", "오늘 마감", "기한 지남", 기한 없으면 nil
    static func dDay(_ g: Goal) -> String? {
        guard g.endEpochDay >= 0 else { return nil }
        let left = g.endEpochDay - epochDay(Date())
        if left > 0 { return "D-\(left)" }
        return left == 0 ? "오늘 마감" : "기한 지남"
    }

    /// 한 줄 요약: "3,200만 / 1억 원 · 32%", "72.5kg (목표 65kg) · 40%", "🔥 3일 연속 · 총 12일"
    static func summary(_ g: Goal, _ p: Progress) -> String {
        let pct = Int(p.ratio * 100)
        if g.isHabit {
            let total = g.target > 0 ? "총 \(Int(p.current)) / \(Int(g.target))일 · \(pct)%" : "총 \(Int(p.current))일"
            return p.streak > 0 ? "🔥 \(p.streak)일 연속 · \(total)" : total
        }
        if g.cumulative {
            return "\(amount(p.current, g.unit, withUnit: false)) / \(amount(g.target, g.unit)) · \(pct)%"
        }
        return "\(amount(p.current, g.unit)) (목표 \(amount(g.target, g.unit))) · \(pct)%"
    }

    /// "목표까지 6,800만 원 남았어요" / "목표 달성! 🎉"
    static func remaining(_ g: Goal, _ p: Progress) -> String? {
        if p.ratio >= 1 && (!g.isHabit || g.target > 0) { return "목표 달성! 🎉" }
        if g.isHabit { return nil }
        let left = g.cumulative ? g.target - p.current : abs(g.target - p.current)
        return "목표까지 \(amount(left, g.unit)) 남았어요"
    }

    // MARK: 숫자

    private static let grouping: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 1
        f.locale = Locale(identifier: "ko_KR")
        return f
    }()

    private static func group(_ v: Double) -> String { grouping.string(from: NSNumber(value: v)) ?? "\(v)" }

    /// 숫자 표시. 원은 "1억 2,500만 원"처럼, 나머지는 소수점 한 자리까지
    static func amount(_ v: Double, _ unit: String, withUnit: Bool = true) -> String {
        let u = withUnit ? unit : ""
        if unit == "원" {
            let n = Int64(v.rounded())
            let a = abs(n)
            let eok = a / 100_000_000
            let man = (a % 100_000_000) / 10_000
            let rest = a % 10_000
            var parts: [String] = []
            if eok > 0 { parts.append("\(group(Double(eok)))억") }
            if man > 0 { parts.append("\(group(Double(man)))만") }
            if rest > 0 || parts.isEmpty { parts.append(group(Double(rest))) }
            let text = (n < 0 ? "-" : "") + parts.joined(separator: " ")
            return u.isEmpty ? text : "\(text) 원"
        }
        return group(v) + u
    }

    /// 금액을 한글 단위로: 32,500,000 → "3천2백5십만 원", 100,000,000 → "1억 원"
    static func koreanMoney(_ v: Double) -> String {
        let n = abs(Int64(v.rounded()))
        let eok = n / 100_000_000
        let man = (n % 100_000_000) / 10_000
        let rest = n % 10_000
        var parts: [String] = []
        if eok > 0 { parts.append((eok < 10_000 ? group4(eok) : group(Double(eok))) + "억") }
        if man > 0 { parts.append(group4(man) + "만") }
        if rest > 0 { parts.append(group4(rest)) }
        if parts.isEmpty { parts.append("0") }
        return (v < 0 ? "-" : "") + parts.joined(separator: " ") + " 원"
    }

    /// 0~9999 → "3천2백5십", "5백", "1천"
    private static func group4(_ x: Int64) -> String {
        var t = ""
        if x / 1000 > 0 { t += "\(x / 1000)천" }
        if (x / 100) % 10 > 0 { t += "\((x / 100) % 10)백" }
        if (x / 10) % 10 > 0 { t += "\((x / 10) % 10)십" }
        if x % 10 > 0 { t += "\(x % 10)" }
        return t
    }

    // ── 가계부 (쌓아가기 목표) ──

    /// 입금·출금으로 적는 목표인지
    static func isLedger(_ g: Goal) -> Bool { !g.isHabit && g.cumulative }

    /// 목표를 만든 날 (epochDay)
    static func startDay(_ g: Goal) -> Int64 { epochDay(g.createdAt) }

    private static func totalDays(_ g: Goal) -> Int64 { max(1, g.endEpochDay - startDay(g) + 1) }

    /// 하루 기준 = 목표 ÷ 기간 (원은 100원 단위로 올림). 기한이 없으면 nil
    static func dailyBase(_ g: Goal) -> Double? {
        guard isLedger(g), g.endEpochDay >= 0, g.target > 0 else { return nil }
        let raw = g.target / Double(totalDays(g))
        return g.unit == "원" ? (raw / 100).rounded(.up) * 100 : (raw * 10).rounded(.up) / 10
    }

    /// 오늘이 목표 며칠째인지 (1부터)
    static func dayNumber(_ g: Goal) -> Int64 {
        min(max(1, epochDay(Date()) - startDay(g) + 1), totalDays(g))
    }

    /// 오늘까지 계획한 누적 값
    static func planned(_ g: Goal) -> Double? {
        dailyBase(g).map { min(g.target, $0 * Double(dayNumber(g))) }
    }

    private static func verb(_ g: Goal) -> String { g.unit == "원" ? "모았어요" : "했어요" }

    /// "👍 계획보다 41만 6,000원 앞서 있어요"
    static func planText(_ g: Goal, _ p: Progress) -> String? {
        guard let plan = planned(g) else { return nil }
        let diff = p.current - plan
        if diff > 0 { return "👍 계획보다 \(amount(diff, g.unit)) 앞서 있어요" }
        if diff < 0 { return "계획보다 \(amount(-diff, g.unit)) 뒤처져 있어요" }
        return "계획대로 가고 있어요 👍"
    }

    /// 그날 합계를 기준과 비교: "기준보다 1만 3,200원 더 모았어요 🎉"
    static func dayCompare(_ g: Goal, _ sum: Double) -> String? {
        guard let base = dailyBase(g) else { return nil }
        let diff = sum - base
        if diff > 0 { return "기준보다 \(amount(diff, g.unit)) 더 \(verb(g)) 🎉" }
        if diff == 0 { return "기준만큼 \(verb(g)) 👍" }
        if sum > 0 { return "기준까지 \(amount(-diff, g.unit)) 남았어요" }
        return "기준보다 \(amount(-diff, g.unit)) 부족해요"
    }

    /// 가계부 숫자: +150,000원 / −50,000원 / +3.5km
    static func signed(_ v: Double, _ unit: String) -> String {
        let sign = v > 0 ? "+" : (v < 0 ? "−" : "±")
        let body = unit == "원" ? formatInput(String(Int64(abs(v).rounded()))) + "원" : amount(abs(v), unit)
        return sign + body
    }

    /// 상세 페이지 칸용 숫자 (단위 없이): 136,700 / 3.5
    static func plainAmount(_ v: Double) -> String {
        let a = abs(v)
        let body = a == a.rounded() ? formatInput(String(Int64(a))) : String(format: "%.1f", a)
        return (v < 0 ? "−" : "") + body
    }

    /// 단위 없이 부호 붙인 숫자: +150,000 / −42,000
    static func signedPlain(_ v: Double) -> String {
        (v > 0 ? "+" : (v < 0 ? "−" : "±")) + plainAmount(abs(v))
    }

    /// 큰 숫자 표시: 원이면 −149,510원, 나머지는 amount 그대로
    static func total(_ v: Double, _ unit: String) -> String {
        unit == "원" ? plainAmount(v) + "원" : amount(v, unit)
    }

    /// 달력 칸용 짧은 숫자: +15만, −2만, +1.2억, +3,000
    static func compact(_ v: Double) -> String {
        let sign = v < 0 ? "−" : "+"
        let a = abs(v)
        func trim(_ x: Double) -> String {
            x == x.rounded() ? String(Int64(x)) : String(format: "%.1f", x)
        }
        if a >= 100_000_000 { return sign + trim((a / 10_000_000).rounded() / 10) + "억" }
        if a >= 10_000 { return sign + trim((a / 1_000).rounded() / 10) + "만" }
        return sign + formatInput(String(Int64(a.rounded())))
    }

    /// 이 달(그 달 안의 아무 날) 기준 합계 = 하루 기준 × 이 달 중 목표 기간에 든 날 수
    static func monthBase(_ g: Goal, month: Date) -> Double? {
        guard let base = dailyBase(g) else { return nil }
        let cal = Calendar.current
        guard let interval = cal.dateInterval(of: .month, for: month),
              let last = cal.date(byAdding: .day, value: -1, to: interval.end) else { return nil }
        let from = max(epochDay(interval.start), startDay(g))
        let to = min(epochDay(last), g.endEpochDay)
        return to < from ? 0 : base * Double(to - from + 1)
    }

    /// 이 날 기록이 의미가 있는지 (빈 기록 제외)
    static func hasRecord(_ g: Goal, _ log: GoalLog) -> Bool { g.isHabit ? log.done : log.value != nil }

    static func inLabel(_ unit: String) -> String { unit == "원" ? "입금" : "더하기" }
    static func outLabel(_ unit: String) -> String { unit == "원" ? "출금" : "빼기" }

    // ── 단위별 입력 문구 ──

    /// 목표 칸 제목: 원이면 "얼마를 모으시겠어요?", kg면 "목표 체중을 입력하세요"
    static func targetLabel(_ unit: String, cumulative: Bool) -> String {
        if !cumulative { return currentTarget(unit) }
        switch unit {
        case "원": return "얼마를 모으시겠어요?"
        case "km": return "모두 몇 km를 달리시겠어요?"
        case "쪽": return "모두 몇 쪽을 읽으시겠어요?"
        case "회": return "모두 몇 번 하시겠어요?"
        default: return "목표를 숫자로 입력하세요"
        }
    }

    /// 현재 값 방식: 쌓아가기처럼 단위마다 묻는 말을 다르게 (원은 쓰지 않는다)
    static let cumulativeUnits = ["원", "km", "쪽", "회"]
    static let currentUnits = ["kg", "%", "cm", "점"]

    static func startLabel(_ unit: String) -> String {
        switch unit {
        case "kg": return "지금 체중은 몇 kg인가요?"
        case "%": return "지금 몇 %인가요? (예: 체지방률)"
        case "cm": return "지금 몇 cm인가요? (예: 허리둘레)"
        case "점": return "지금 몇 점인가요?"
        case "": return "지금은 얼마인가요?"
        default: return "지금 몇 \(unit)인가요?"
        }
    }

    static func currentTarget(_ unit: String) -> String {
        switch unit {
        case "kg": return "목표 체중은 몇 kg인가요?"
        case "": return "목표는 얼마인가요?"
        default: return "목표는 몇 \(unit)인가요?"
        }
    }

    static func startPlaceholder(_ unit: String) -> String {
        switch unit {
        case "kg": return "예: 75"
        case "%": return "예: 28"
        case "cm": return "예: 85"
        case "점": return "예: 70"
        default: return "예: 10"
        }
    }

    static func targetPlaceholder(_ unit: String, cumulative: Bool) -> String {
        if !cumulative {
            switch unit {
            case "kg": return "예: 65"
            case "%": return "예: 20"
            case "cm": return "예: 78"
            case "점": return "예: 90"
            default: return "예: 20"
            }
        }
        switch unit {
        case "원": return "예: 100,000,000"
        case "쪽": return "예: 3,000"
        default: return "예: 100"
        }
    }

    /// 현재 값 방식에서 시작→목표 차이: "10kg 감량 목표예요"
    static func changeHint(start: Double?, target: Double?, unit: String) -> String? {
        guard let start, let target, start != target else { return nil }
        let diff = amount(abs(target - start), unit)
        if unit == "kg" { return target < start ? "\(diff) 감량 목표예요" : "\(diff) 증량 목표예요" }
        return target < start ? "\(diff) 줄이는 목표예요" : "\(diff) 늘리는 목표예요"
    }

    /// 오늘 기록 칸 제목
    static func todayLabel(_ g: Goal) -> String {
        if !g.cumulative {
            if g.unit == "kg" { return "오늘 체중은 얼마예요?" }
            return g.unit.isEmpty ? "오늘은 얼마인가요?" : "오늘은 몇 \(g.unit)인가요?"
        }
        switch g.unit {
        case "원": return "오늘 얼마를 모으셨어요?"
        case "km": return "오늘 몇 km 달리셨어요?"
        case "쪽": return "오늘 몇 쪽 읽으셨어요?"
        case "회": return "오늘 몇 번 하셨어요?"
        default: return "오늘 기록을 입력하세요"
        }
    }

    /// 숫자 목표인데 기한이 없어서 하루 목표액을 못 보여 줄 때
    static func needsDeadline(_ g: Goal) -> Bool { !g.isHabit && g.cumulative && g.endEpochDay < 0 && g.target > 0 }

    /// 입력칸 숫자에 천 단위 쉼표 ("32500000" → "32,500,000"). 숫자만 있을 때만 바꾼다
    // MARK: 은행 내역식 가계부

    /// 새 내역 시각: 오늘이면 지금, 지난 날짜면 그날 지금 시각 (날짜별 정렬이 맞도록)
    static func entryTime(_ dateKey: String) -> Date {
        dateKey == todayKey() ? Date() : moveTime(Date(), to: dateKey)
    }

    /// 시각(시:분:초)은 그대로 두고 날짜만 바꾼다
    static func moveTime(_ t: Date, to dateKey: String) -> Date {
        guard let day = date(fromKey: dateKey) else { return t }
        let cal = Calendar.current
        let c = cal.dateComponents([.hour, .minute, .second], from: t)
        return cal.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: c.second ?? 0, of: day) ?? day
    }

    struct LedgerRow: Identifiable {
        let log: GoalLog
        let index: Int
        let entry: GoalEntry
        /// 이 내역까지 반영한 잔액 (지금까지 모은 돈)
        let balance: Double
        var id: String { "\(log.id)#\(index)" }
        /// 그날 적은 내역이면 시각을 보여 준다 (지난 날짜를 나중에 적었으면 숨김)
        var timeText: String? {
            key(entry.at) == log.date ? Self.time.string(from: entry.at) : nil
        }
        private static let time: DateFormatter = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "ko_KR")
            f.dateFormat = "HH:mm"
            return f
        }()
    }

    /// 은행 입출금 내역처럼: 오래된 것부터 잔액을 쌓고, 최신이 위로 오게 돌려준다
    static func statement(_ g: Goal, _ logs: [GoalLog]) -> [LedgerRow] {
        // 타입 추론이 오래 걸리지 않게 단계별로 나눠 계산한다
        var flat: [LedgerRow] = []
        for log in logs where log.goalId == g.id {
            let items: [GoalEntry] = log.items
            for i in 0..<items.count {
                flat.append(LedgerRow(log: log, index: i, entry: items[i], balance: 0))
            }
        }
        flat.sort { (a: LedgerRow, b: LedgerRow) -> Bool in
            if a.log.date != b.log.date { return a.log.date < b.log.date }
            return a.entry.at < b.entry.at
        }
        var bal: Double = 0
        var out: [LedgerRow] = []
        out.reserveCapacity(flat.count)
        for r in flat {
            bal += r.entry.amount
            out.append(LedgerRow(log: r.log, index: r.index, entry: r.entry, balance: bal))
        }
        return out.reversed()
    }

    static func formatInput(_ raw: String) -> String {
        let digits = raw.replacingOccurrences(of: ",", with: "")
        guard !digits.isEmpty, digits.count <= 15, digits.allSatisfy({ $0.isASCII && $0.isNumber }),
              let n = Int64(digits) else { return raw }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: n)) ?? raw
    }

    /// 입력값 미리보기: 원이면 한글 금액, 아니면 단위 붙인 숫자
    static func preview(_ v: Double, _ unit: String) -> String { unit == "원" ? koreanMoney(v) : amount(v, unit) }

    /// 기한까지 얼마씩 해야 하는지.
    /// 쌓아가기: "남은 731일 동안 하루 13만 6,800 원씩 모으면 돼요 (한 달 약 411만 원)"
    /// 현재 값(체중): "남은 180일 동안 일주일에 0.3kg씩 줄이면 돼요"
    static func pace(_ g: Goal, _ p: Progress) -> String? {
        guard !g.isHabit, g.endEpochDay >= 0, p.ratio < 1 else { return nil }
        let days = g.endEpochDay - epochDay(Date())
        guard days > 0 else { return nil }
        let d = Double(days)
        if g.cumulative {
            let left = g.target - p.current
            guard left > 0 else { return nil }
            let perDay = g.unit == "원" ? (left / d / 100).rounded(.up) * 100 : (left / d * 10).rounded(.up) / 10
            let verb = g.unit == "원" ? "모으면" : "채우면"
            var month = ""
            if g.unit == "원" && days >= 60 {
                month = " (한 달 약 \(amount((perDay * 30 / 10_000).rounded() * 10_000, "원")))"
            }
            return "남은 \(days)일 동안 하루 \(amount(perDay, g.unit))씩 \(verb) 돼요\(month)"
        }
        let left = g.target - p.current
        guard left != 0 else { return nil }
        let verb = left < 0 ? "줄이면" : "늘리면"
        if days >= 14 {
            let perWeek = (abs(left) / (d / 7) * 10).rounded(.up) / 10
            return "남은 \(days)일 동안 일주일에 \(amount(perWeek, g.unit))씩 \(verb) 돼요"
        }
        return "남은 \(days)일 동안 \(amount(abs(left), g.unit)) \(verb) 돼요"
    }

    private static let numberRun = try! NSRegularExpression(pattern: "(?:\\d[\\d,]*(?:\\.\\d+)?\\s*(?:천만|백만|십만|억|만|천|백)?\\s*)+")
    private static let token = try! NSRegularExpression(pattern: "(\\d[\\d,]*(?:\\.\\d+)?)\\s*(천만|백만|십만|억|만|천|백)?")

    /// 말이나 글에서 숫자 하나를 읽는다: "5만원" → 50000, "1억 2천만" → 120000000, "72.5kg" → 72.5
    static func parseNumber(_ text: String) -> Double? {
        let ns = text as NSString
        guard let m = numberRun.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
            // 숫자 없이 "만 원", "천 원"이라고 말한 경우
            if text.range(of: "(^|\\s)만\\s*원", options: .regularExpression) != nil { return 10_000 }
            if text.range(of: "(^|\\s)천\\s*원", options: .regularExpression) != nil { return 1_000 }
            return nil
        }
        let run = ns.substring(with: m.range)
        let rs = run as NSString
        var total = 0.0
        var small = 0.0
        for t in token.matches(in: run, range: NSRange(location: 0, length: rs.length)) {
            guard let num = Double(rs.substring(with: t.range(at: 1)).replacingOccurrences(of: ",", with: "")) else { continue }
            let unit = t.range(at: 2).location == NSNotFound ? "" : rs.substring(with: t.range(at: 2))
            switch unit {
            case "억": total += (small + num) * 1e8; small = 0
            case "만": total += (small + num) * 1e4; small = 0
            case "천만": total += (small + num * 1000) * 1e4; small = 0
            case "백만": total += (small + num * 100) * 1e4; small = 0
            case "십만": total += (small + num * 10) * 1e4; small = 0
            case "천": small += num * 1000
            case "백": small += num * 100
            default: small += num
            }
        }
        return total + small
    }

    /// 입력칸에 보여줄 숫자 (1.0E8 대신 100000000)
    static func plain(_ v: Double) -> String {
        v == v.rounded() ? String(Int64(v)) : String(v)
    }
}

/// 목표 제목에서 읽어 낸 값: "2년 안에 1억 모으기" → 숫자 목표 · 1억 원 · 2년
struct GoalGuess {
    var habit = false
    var unit: String?
    var target: Double?
    var cumulative = true
    var endDate: Date?

    var useful: Bool { unit != nil || target != nil || endDate != nil || habit }

    var label: String {
        var parts: [String] = []
        if habit { parts.append("매일 체크") }
        if let target { parts.append("목표 \(GoalLogic.amount(target, unit ?? ""))") }
        if !habit && target == nil, let unit { parts.append("단위 \(unit)") }
        if !habit && !cumulative { parts.append("줄이기·늘리기") }
        if let endDate { parts.append("\(Fmt.year.string(from: endDate)) \(Fmt.date.string(from: endDate))까지") }
        return parts.joined(separator: " · ")
    }

    private static let duration = "(\\d+)\\s*(년|개월|달|주|일)\\s*(?:안에|동안|내에|만에|이내|까지)?"

    static func from(_ title: String) -> GoalGuess {
        var end: Date?
        var rest = title
        if let re = try? NSRegularExpression(pattern: duration),
           let m = re.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
           let nr = Range(m.range(at: 1), in: title), let ur = Range(m.range(at: 2), in: title),
           let n = Int(title[nr]) {
            let cal = Calendar.current
            switch String(title[ur]) {
            case "년": end = cal.date(byAdding: .year, value: n, to: Date())
            case "개월", "달": end = cal.date(byAdding: .month, value: n, to: Date())
            case "주": end = cal.date(byAdding: .day, value: n * 7, to: Date())
            default: end = cal.date(byAdding: .day, value: n, to: Date())
            }
            rest = re.stringByReplacingMatches(in: title, range: NSRange(title.startIndex..., in: title), withTemplate: " ")
        }
        func has(_ p: String) -> Bool { rest.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
        let num = GoalLogic.parseNumber(rest)
        if has("(kg|킬로|키로|체중|몸무게|다이어트|감량)") {
            // "5kg 빼기"는 목표 체중이 아니라서 비워 둔다
            let lose = has("(빼|감량|줄)")
            return GoalGuess(unit: "kg", target: lose ? nil : num, cumulative: false, endDate: end)
        }
        if has("(\\d\\s*(억|만|천)|원|저축|저금|모으|모을|모아|적금)") {
            return GoalGuess(unit: "원", target: num, cumulative: true, endDate: end)
        }
        if has("(매일|하루\\s*\\d|꾸준히|습관|금연|금주|일찍|운동하기|챙기기)") && num == nil {
            return GoalGuess(habit: true, endDate: end)
        }
        return GoalGuess(target: num, endDate: end)
    }
}
