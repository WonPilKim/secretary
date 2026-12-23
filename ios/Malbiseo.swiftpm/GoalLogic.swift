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
        if !habit && !cumulative { parts.append("현재 값 방식") }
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
