import Foundation

/// "내일 오후 3시 치과 일정 추가" 같은 한국어 문장에서 날짜·시간·제목을 뽑는다.
/// 안드로이드 ScheduleParser.kt 와 같은 규칙. 외부 서비스 없이 기기 안에서 처리한다.
enum ScheduleParser {

    struct Result {
        let title: String?
        /// 날짜 (그날 0시)
        let day: Date?
        /// 시각 (시, 분)
        let hour: Int?
        let minute: Int?
        var hasWhen: Bool { day != nil || hour != nil }
    }

    // ───── 일정 추가 요청인지 ─────
    private static let addWords = "추가|등록|잡아|넣어|만들어|저장해|예약해|기록해"
    private static let scheduleWords = "일정|스케줄|약속|미팅|회의|모임|예약"
    private static let questionWords = "뭐|무슨|언제|있어|있나|알려|보여|확인|몇\\s*개"

    /// 일정 추가 요청이면 분석 결과, 아니면 nil
    static func parseAddRequest(_ text: String, now: Date = Date()) -> Result? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let r = parse(t, now: now)
        let explicitAdd = has(t, addWords) && (has(t, scheduleWords) || r.hasWhen)
        // "내일 오후 3시 치과"처럼 동사 없이 날짜+시간+내용만 말해도 일정으로 본다 (확인 질문으로 한 번 더 묻는다)
        let implicitAdd = r.day != nil && r.hour != nil && r.title != nil && !has(t, questionWords)
        return (explicitAdd || implicitAdd) ? r : nil
    }

    // ───── 패턴 ─────
    private static let NUM = "(\\d{1,2}|한|두|세|네|다섯|여섯|일곱|여덟|아홉|열한|열두|열)"
    private static let koNum: [String: Int] = [
        "한": 1, "두": 2, "세": 3, "네": 4, "다섯": 5, "여섯": 6, "일곱": 7,
        "여덟": 8, "아홉": 9, "열": 10, "열한": 11, "열두": 12,
    ]
    private static let TAIL = "(?:\\s*(?:에|에는|부터|까지|쯤|경))?"
    private static let PERIOD = "(오전|오후|아침|점심|낮|저녁|밤|새벽)?"

    private static var reMonthDay: String { "(\\d{1,2})\\s*월\\s*(\\d{1,2})\\s*일\(TAIL)" }
    private static var reSlash: String { "(?<![\\d:])(\\d{1,2})\\s*/\\s*(\\d{1,2})(?![\\d:])\(TAIL)" }
    private static var reRelDay: String { "(내일\\s*모레|모레|글피|내일|오늘|금일)\(TAIL)" }
    private static var reAfter: String { "(\\d{1,2})\\s*일\\s*(?:후|뒤)\(TAIL)" }
    private static var reWeekday: String { "(다음\\s*주|담주|이번\\s*주|금주)?\\s*([월화수목금토일])요일\(TAIL)" }
    private static var reDayOnly: String { "(?<![\\d월])(\\d{1,2})\\s*일(?!\\s*(?:후|뒤|정|간))\(TAIL)" }
    private static var reNextWeek: String { "(다음\\s*주|담주)\(TAIL)" }
    private static var reClock: String { "\(PERIOD)\\s*(\\d{1,2}):(\\d{2})\(TAIL)" }
    private static var reHour: String { "\(PERIOD)\\s*\(NUM)\\s*시(?!간)\\s*(?:(반)|(\\d{1,2})\\s*분)?\(TAIL)" }
    private static var reNoon: String { "(정오|점심\\s*때)\(TAIL)" }
    // 시각 없이 "저녁에", "아침쯤"처럼 때만 말한 경우 (뒤에 에/쯤/때가 붙을 때만)
    private static let reVague = "(아침|오전|점심|오후|저녁|밤|새벽)\\s*(?:에|쯤|때|경)(?=\\s)"
    private static let vagueTimes: [String: (Int, Int)] = [
        "새벽": (6, 0), "아침": (8, 0), "오전": (10, 0), "점심": (12, 0), "오후": (15, 0), "저녁": (19, 0), "밤": (21, 0),
    ]
    /// 요일 → Calendar weekday (일=1, 월=2, … 토=7)
    private static let weekdays: [String: Int] = ["일": 1, "월": 2, "화": 3, "수": 4, "목": 5, "금": 6, "토": 7]

    /// 문장에서 패턴을 하나씩 떼어내며 분석하는 도우미
    private final class Cursor {
        var rest: String
        init(_ text: String) {
            rest = " " + text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ") + " "
        }
        /// 패턴과 맞는 첫 부분을 떼어내고 그룹 값을 돌려준다 (없는 그룹은 "")
        func take(_ pattern: String) -> [String]? {
            guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
            let ns = rest as NSString
            guard let m = re.firstMatch(in: rest, range: NSRange(location: 0, length: ns.length)) else { return nil }
            var groups: [String] = []
            for i in 0..<m.numberOfRanges {
                let r = m.range(at: i)
                groups.append(r.location == NSNotFound ? "" : ns.substring(with: r))
            }
            rest = ns.replacingCharacters(in: m.range, with: " ")
            return groups
        }
    }

    static func parse(_ text: String, now: Date = Date()) -> Result {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let c = Cursor(text)

        // ── 시간 (날짜보다 먼저: "3시"의 숫자를 날짜로 오인하지 않게) ──
        var time: (Int, Int)? = nil
        if let g = c.take(reClock) {
            time = toTime(g[1], Int(g[2]) ?? 0, Int(g[3]) ?? 0)
        } else if let g = c.take(reHour) {
            let h = Int(g[2]) ?? koNum[g[2]] ?? 0
            let m = !g[3].isEmpty ? 30 : (Int(g[4]) ?? 0)
            time = toTime(g[1], h, m)
        } else if c.take(reNoon) != nil {
            time = (12, 0)
        } else if let g = c.take(reVague) {
            time = vagueTimes[g[1]]
        }

        // ── 날짜 ──
        var day: Date? = nil
        var weekdayLoose = false
        let year = cal.component(.year, from: today)
        let month = cal.component(.month, from: today)

        if let g = c.take(reMonthDay) {
            day = safeDate(year, Int(g[1]) ?? 0, Int(g[2]) ?? 0).map { $0 < today ? cal.date(byAdding: .year, value: 1, to: $0)! : $0 }
        }
        if day == nil, let g = c.take(reSlash) {
            day = safeDate(year, Int(g[1]) ?? 0, Int(g[2]) ?? 0).map { $0 < today ? cal.date(byAdding: .year, value: 1, to: $0)! : $0 }
        }
        if day == nil, let g = c.take(reAfter) {
            day = cal.date(byAdding: .day, value: Int(g[1]) ?? 0, to: today)
        }
        if day == nil, let g = c.take(reRelDay) {
            switch g[1].replacingOccurrences(of: " ", with: "") {
            case "오늘", "금일": day = today
            case "내일": day = cal.date(byAdding: .day, value: 1, to: today)
            case "모레", "내일모레": day = cal.date(byAdding: .day, value: 2, to: today)
            case "글피": day = cal.date(byAdding: .day, value: 3, to: today)
            default: break
            }
        }
        if day == nil, let g = c.take(reWeekday), let target = weekdays[g[2]] {
            let w = cal.component(.weekday, from: today)
            let monday = cal.date(byAdding: .day, value: -((w + 5) % 7), to: today)!
            let fromMonday = (target - 2 + 7) % 7
            switch g[1].replacingOccurrences(of: " ", with: "") {
            case "다음주", "담주": day = cal.date(byAdding: .day, value: 7 + fromMonday, to: monday)
            case "이번주", "금주": day = cal.date(byAdding: .day, value: fromMonday, to: monday)
            default:
                weekdayLoose = true
                day = cal.date(byAdding: .day, value: (target - w + 7) % 7, to: today)
            }
        }
        if day == nil, let g = c.take(reDayOnly) {
            let d = Int(g[1]) ?? 0
            if let thisMonth = safeDate(year, month, d), thisMonth >= today {
                day = thisMonth
            } else if let next = cal.date(byAdding: .month, value: 1, to: today) {
                day = safeDate(cal.component(.year, from: next), cal.component(.month, from: next), d)
            }
        }
        if day == nil, c.take(reNextWeek) != nil {
            day = cal.date(byAdding: .day, value: 7, to: today)
        }

        // 요일만 말했는데 오늘 그 시간이 이미 지났으면 다음 주로
        if weekdayLoose, let d = day, d == today, let t = time {
            let nowH = cal.component(.hour, from: now), nowM = cal.component(.minute, from: now)
            if t.0 * 60 + t.1 <= nowH * 60 + nowM { day = cal.date(byAdding: .day, value: 7, to: d) }
        }

        return Result(title: cleanTitle(c.rest), day: day, hour: time?.0, minute: time?.1)
    }

    private static func toTime(_ period: String, _ hour: Int, _ minute: Int) -> (Int, Int)? {
        guard (0...24).contains(hour), (0...59).contains(minute) else { return nil }
        var h = hour % 24
        switch period {
        case "오후", "저녁", "밤":
            if (1...11).contains(h) { h += 12 } else if h == 12 && period == "밤" { h = 0 }
        case "점심", "낮":
            if (1...5).contains(h) { h += 12 }
        case "오전", "아침", "새벽":
            if h == 12 { h = 0 }
        default:
            if (1...6).contains(h) { h += 12 } // "3시"는 보통 오후 3시
        }
        return (h, minute)
    }

    private static func safeDate(_ y: Int, _ m: Int, _ d: Int) -> Date? {
        let cal = Calendar.current
        guard let date = cal.date(from: DateComponents(year: y, month: m, day: d)) else { return nil }
        // 2월 30일처럼 없는 날짜는 다음 달로 넘어가므로 다시 확인
        guard cal.component(.month, from: date) == m, cal.component(.day, from: date) == d else { return nil }
        return date
    }

    // ───── 제목 정리 ─────
    private static let removeWords = [
        "(?:일정|스케줄)\\s*(?:을|를|으로|로|에|은|는)?",
        "(?:추가|등록|저장|기록)\\s*(?:해\\s*줘|해\\s*주세요|해\\s*줄래|해\\s*요|해|하기|할래|하자|좀)?",
        "(?:잡아|넣어|만들어|예약해)\\s*(?:줘|주세요|줄래|요)?",
        "부탁해(?:요)?", "부탁드려요", "말비서야?", "좀", "해\\s*줘",
    ].map { "(?<=^|\\s)\($0)(?=\\s|$|[.!?~])" }

    private static func cleanTitle(_ raw: String) -> String? {
        var s = raw
        for p in removeWords {
            s = s.replacingOccurrences(of: p, with: " ", options: .regularExpression)
        }
        s = s.replacingOccurrences(of: "[.!?~,]+", with: " ", options: .regularExpression)
        var words = s.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        // 앞뒤에 남은 조사 정리 ("에 치과" → "치과")
        let particles: Set<String> = ["에", "에는", "은", "는", "을", "를", "로", "으로", "부터", "까지", "쯤", "경", "때"]
        while let f = words.first, particles.contains(f) { words.removeFirst() }
        while let l = words.last, particles.contains(l) { words.removeLast() }
        let t = words.joined(separator: " ")
        return t.isEmpty ? nil : t
    }

    private static func has(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }
}
