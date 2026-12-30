import Foundation

/// 말로 메모 알림: "내일 아침 7시에 우산 챙기라고 알려줘", "30분 뒤에 빨래 꺼내라고 알려줘".
/// 안드로이드 MemoRemindParser.kt 와 같은 규칙. 내용은 "우산 챙기기"처럼 바꿔 메모로 저장한다.
enum MemoRemindParser {
    struct Result {
        let content: String
        let at: Date?
        let timeGuessed: Bool
    }

    private static let verb = "(알려\\s*(?:줘|주세요|줄래|줘요|달라|주라)|알림\\s*(?:줘|해\\s*줘|설정\\s*해?\\s*줘|맞춰\\s*줘)|리마인드\\s*해?\\s*줘)"
    private static let quote = "(라고|라구)(?=\\s|$)"
    private static let rel = "(\\d{1,3}|한|두|세|네|다섯|여섯|일곱|여덟|아홉|열|십|이십|삼십|사십|오십)\\s*(분|시간)\\s*(반)?\\s*(?:뒤|후|있다가)(?:에)?"
    private static let other = "(일정|스케줄|목표|회의|약속|미팅)"
    private static let list = "(뭐|무슨|목록|있어|있나|남은|남았|보여|몇\\s*개|확인)"
    private static let koNum: [String: Int] = [
        "한": 1, "두": 2, "세": 3, "네": 4, "다섯": 5, "여섯": 6, "일곱": 7, "여덟": 8, "아홉": 9,
        "열": 10, "십": 10, "이십": 20, "삼십": 30, "사십": 40, "오십": 50,
    ]
    private static let noise: Set<String> = ["꼭", "좀", "나한테", "저한테", "나에게", "저에게", "말비서", "말비서야", "잊지", "말고", "않게", "까먹지", "알림", "메모"]

    private static func has(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    /// "알림 뭐 있어?", "남은 알림 보여줘"
    static func isListQuery(_ cmd: String) -> Bool {
        cmd.contains("알림") && has(cmd, list) && !has(cmd, quote) && !has(cmd, other) && !has(cmd, rel)
    }

    /// 메모 알림 요청이면 결과, 아니면 nil
    static func parse(_ cmd: String, now: Date = Date()) -> Result? {
        guard let v = cmd.range(of: verb, options: .regularExpression) else { return nil }
        var head = String(cmd[..<v.lowerBound])
        let quoted = has(head, quote)

        var relMin: Int?
        if let re = try? NSRegularExpression(pattern: rel),
           let m = re.firstMatch(in: head, range: NSRange(head.startIndex..., in: head)),
           let all = Range(m.range, in: head), let nr = Range(m.range(at: 1), in: head), let ur = Range(m.range(at: 2), in: head) {
            let w = String(head[nr])
            let n = Int(w) ?? koNum[w] ?? 0
            let half = Range(m.range(at: 3), in: head) != nil
            relMin = head[ur] == "시간" ? n * 60 + (half ? 30 : 0) : n
            head.replaceSubrange(all, with: " ")
        }

        let p = ScheduleParser.parse(head, now: now)
        if !quoted && relMin == nil {
            // "오늘 일정 알려줘", "메모 내용 알려줘" 같은 묻기는 빼고, 시간을 말한 경우만
            if has(cmd, other) || cmd.contains("메모") || p.hour == nil { return nil }
        }
        let cleaned = clean(p.title ?? "")
        let content = cleaned.isEmpty ? "알림" : cleaned

        let cal = Calendar.current
        var guessed = false
        var at: Date?
        if let relMin {
            let d = now.addingTimeInterval(TimeInterval(relMin * 60))
            var c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: d)
            c.second = 0
            at = cal.date(from: c)
        } else if let h = p.hour {
            let day = p.day ?? cal.startOfDay(for: now)
            var t = cal.date(bySettingHour: h, minute: p.minute ?? 0, second: 0, of: day)
            if p.day == nil, let x = t, x <= now { t = cal.date(byAdding: .day, value: 1, to: x) }
            at = t
        } else if let day = p.day {
            guessed = true
            at = cal.date(bySettingHour: 9, minute: 0, second: 0, of: day)
        }
        return Result(content: content, at: at, timeGuessed: guessed)
    }

    /// "우산 챙기라고" → "우산 챙기기", "약 먹으라고" → "약 먹기"
    static func clean(_ raw: String) -> String {
        let flat = raw.replacingOccurrences(of: "[.!?~,]+", with: " ", options: .regularExpression)
        var words = flat.split(separator: " ").map(String.init).filter { !$0.isEmpty && !noise.contains($0) && $0 != "라고" }
        if var w = words.last {
            if w.hasSuffix("으라고") && w.count > 3 { w = String(w.dropLast(3)) + "기" }
            else if (w.hasSuffix("라고") || w.hasSuffix("라구")) && w.count > 2 { w = String(w.dropLast(2)) + "기" }
            else if (w.hasSuffix("자고") || w.hasSuffix("다고")) && w.count > 2 { w = String(w.dropLast(1)) }
            words[words.count - 1] = w
        }
        return words.joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }
}
