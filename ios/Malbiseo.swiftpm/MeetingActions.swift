import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// 회의에서 찾은 할 일 하나 (안드로이드 MeetingAction 과 같은 필드).
/// kind: "schedule"(일정) · "remind"(메모 알림) · "memo"(메모)
/// status: "new" · "added"(추가함) · "removed"(뺌)
struct MeetingAction: Identifiable, Codable, Equatable {
    var id: String
    var kind: String
    var title: String
    var at: Date?
    var quote: String
    var status: String = "new"
}

/// 회의 녹취록에서 할 일·다음 일정 찾기. 기기 안에서만 처리한다.
/// - Apple Intelligence 가 되면 AI 가 찾고, 안 되거나 실패하면 규칙으로 찾는다 (안드로이드 MeetingActions.kt 와 같은 규칙)
enum MeetingActions {

    static func find(title: String, transcript: String, meetingAt: Date) async -> [MeetingAction] {
        let t = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return [] }
        if AISummary.isAvailable, let ai = try? await findWithAI(title: title, transcript: t, meetingAt: meetingAt), !ai.isEmpty {
            return numbered(ai)
        }
        return extract(t, meetingAt: meetingAt)
    }

    private static func numbered(_ list: [MeetingAction]) -> [MeetingAction] {
        var out: [MeetingAction] = []
        for a in list where !out.contains(where: { $0.kind == a.kind && $0.title == a.title }) { out.append(a) }
        return Array(out.prefix(8)).enumerated().map { i, a in
            var b = a
            b.id = "a\(i + 1)"
            return b
        }
    }

    // MARK: Apple Intelligence

    private static let lineStamp = try! NSRegularExpression(pattern: "^\\s*\\[[^\\]]*\\]\\s*")

    private static func findWithAI(title: String, transcript: String, meetingAt: Date) async throws -> [MeetingAction] {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            // 기기 AI 는 입력 길이 제한이 있어, 길면 할 일이 있을 법한 줄만 추린다
            var source = transcript
            if source.count > 2500 {
                let lines = transcript.components(separatedBy: "\n").filter { line in
                    matches(action, line) || matches(meet, line) || matches(deadline, line)
                        || ScheduleParser.parse(line, now: meetingAt).hasWhen
                }
                source = String(lines.joined(separator: "\n").prefix(2500))
            }
            let df = DateFormatter()
            df.locale = Locale(identifier: "ko_KR")
            df.dateFormat = "yyyy-MM-dd (E) HH:mm"
            let session = LanguageModelSession(instructions: """
                당신은 한국어 회의록에서 할 일과 다음 일정을 찾는 비서입니다. 음성 인식 녹취록이라 오타가 있을 수 있습니다.
                회의에서 실제로 약속하거나 정한 것만 찾으세요. 지어내지 마세요. 최대 6개.
                한 줄에 하나씩, 정확히 이 형식으로만 쓰세요. 다른 말은 쓰지 마세요.
                종류 | 제목 | 날짜시간 | 근거
                - 종류: 일정(날짜·시각이 정해진 만남·회의·통화), 마감(기한이 있는 할 일), 할일(기한 없는 할 일)
                - 제목: "견적서 보내기", "거래처 재미팅"처럼 짧게 (20자 이내)
                - 날짜시간: yyyy-MM-dd HH:mm 형식. 시각이 없으면 yyyy-MM-dd, 날짜가 없으면 없음
                - 근거: 녹취록에 나온 말 그대로 (30자 이내)
                찾은 것이 없으면 "없음" 한 단어만 쓰세요.
                """)
            let prompt = "회의 제목: \(title)\n회의 시각: \(df.string(from: meetingAt)) — \"다음 주 화요일\", \"금요일까지\" 같은 말은 이 날짜를 기준으로 계산하세요.\n\n<녹취록>\n\(source)\n</녹취록>"
            let response = try await session.respond(to: prompt)
            return parseAI(response.content, transcript: transcript)
        }
        #endif
        return []
    }

    /// "일정 | 거래처 재미팅 | 2027-01-05 14:00 | 다음 주 화요일 2시에 다시 보시죠" 줄들을 읽는다
    static func parseAI(_ text: String, transcript: String) -> [MeetingAction] {
        let full = DateFormatter()
        full.locale = Locale(identifier: "en_US_POSIX")
        full.dateFormat = "yyyy-MM-dd HH:mm"
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        return text.components(separatedBy: "\n").compactMap { raw -> MeetingAction? in
            let parts = raw.trimmingCharacters(in: CharacterSet(charactersIn: " -•*")).components(separatedBy: "|")
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count >= 3 else { return nil }
            let kindWord = parts[0], title = String(parts[1].prefix(30)), when = parts[2]
            guard !title.isEmpty, title != "없음" else { return nil }
            var at: Date? = full.date(from: when)
            var timeGiven = at != nil
            if at == nil, let d = day.date(from: String(when.prefix(10))) {
                at = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: d)
                timeGiven = false
            }
            var quote = parts.count >= 4 ? parts[3].trimmingCharacters(in: CharacterSet(charactersIn: "\"“”'")) : ""
            // 녹취록에 없는 근거는 보여 주지 않는다 (AI 가 지어낸 말 방지)
            if !quote.isEmpty && !transcript.replacingOccurrences(of: " ", with: "").contains(quote.replacingOccurrences(of: " ", with: "")) {
                quote = ""
            }
            let kind: String
            if kindWord.contains("일정") && at != nil && timeGiven {
                kind = "schedule"
            } else if at != nil {
                kind = kindWord.contains("일정") ? "schedule" : "remind"
            } else {
                kind = "memo"
            }
            return MeetingAction(id: "", kind: kind, title: title, at: at, quote: quote)
        }
    }

    // MARK: 규칙 (모든 기기)

    private static let action = "(보내|드릴게|드릴께|드리겠|준비|확인|정리|연락|전화|발주|제출|작성|검토|공유|예약|해야|하기로|할게요|할께요|하겠습니다|챙기|처리|전달|올릴게|올리겠)"
    private static let meet = "(회의|미팅|만나|뵙|뵐|봬|보시죠|보죠|모임|방문|약속|통화)"
    private static let deadline = "까지"
    private static let endPattern = "\\s*(드릴게요|드릴께요|드리겠습니다|드릴게|할게요|할께요|하겠습니다|하겠어요|해야\\s*(?:해요|돼요|합니다|됩니다|겠어요)|"
        + "하기로\\s*(?:했어요|했습니다|해요|하죠)|합시다|하시죠|하죠|해요|해\\s*주세요|주세요|보시죠|보죠|봬요|뵙죠|뵐게요|거예요|겁니다|"
        + "입니다|이에요|예요|할\\s*예정입니다|할\\s*예정이에요|예정입니다|예정이에요|하면\\s*돼요|하면\\s*됩니다)[.!?~\\s]*$"
    private static let fillers: Set<String> = ["그럼", "그러면", "네", "음", "어", "아", "저희가", "제가", "저희", "우리가", "우리", "일단",
                                               "그리고", "그래서", "혹시", "다시", "좀", "꼭", "그", "이제", "자", "까지", "에", "에는", "쯤", "부터", "경"]

    private static func matches(_ pattern: String, _ s: String) -> Bool {
        s.range(of: pattern, options: .regularExpression) != nil
    }

    private static func at(day: Date?, hour: Int, minute: Int, base: Date) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day ?? base) ?? base
    }

    static func extract(_ transcript: String, meetingAt base: Date) -> [MeetingAction] {
        var out: [MeetingAction] = []
        let sentences = transcript.components(separatedBy: "\n").flatMap { raw -> [String] in
            let ns = raw as NSString
            let line = lineStamp.stringByReplacingMatches(in: raw, range: NSRange(location: 0, length: ns.length), withTemplate: "")
            return line.replacingOccurrences(of: "([.?!])\\s+", with: "$1\n", options: .regularExpression)
                .components(separatedBy: "\n")
        }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { (4...120).contains($0.count) }

        for line in sentences {
            let p = ScheduleParser.parse(line, now: base)
            let isDeadline = matches(deadline, line)
            let isAction = matches(action, line)
            let isMeet = matches(meet, line)
            let t = title(p.title ?? "")
            var item: MeetingAction?
            if let h = p.hour, (p.day != nil || isMeet), !isDeadline {
                var when = at(day: p.day, hour: h, minute: p.minute ?? 0, base: base)
                if p.day == nil && when <= base { when = Calendar.current.date(byAdding: .day, value: 1, to: when) ?? when }
                item = MeetingAction(id: "", kind: "schedule", title: meetTitle(t), at: when, quote: line)
            } else if let d = p.day, isDeadline || isAction {
                item = MeetingAction(id: "", kind: "remind", title: t.isEmpty ? "할 일" : t, at: at(day: d, hour: 9, minute: 0, base: base), quote: line)
            } else if let d = p.day, isMeet {
                item = MeetingAction(id: "", kind: "schedule", title: meetTitle(t), at: at(day: d, hour: 9, minute: 0, base: base), quote: line)
            } else if isAction && t.count >= 2 && line.count <= 80 {
                item = MeetingAction(id: "", kind: "memo", title: t, at: nil, quote: line)
            }
            if let item, !out.contains(where: { $0.kind == item.kind && $0.title == item.title }) { out.append(item) }
        }
        return numbered(out)
    }

    /// "거래처랑" → "거래처랑 미팅", 빈 제목 → "후속 미팅"
    private static func meetTitle(_ t: String) -> String {
        if t.isEmpty { return "후속 미팅" }
        if matches("(랑|와|과|하고)$", t) { return t + " 미팅" }
        return t
    }

    /// "견적서는 보내 드릴게요" → "견적서 보내기", "재고는 발주해야 돼요" → "재고 발주하기"
    static func title(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: "[.!?~,]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        var suffix = ""
        if let r = s.range(of: endPattern, options: .regularExpression) {
            let e = s[r].trimmingCharacters(in: .whitespaces)
            s = String(s[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
            if e.hasPrefix("하") || e.hasPrefix("할") || e.hasPrefix("해") { suffix = "하기" } else if e.hasPrefix("드") { suffix = "기" }
        }
        var words = s.split(separator: " ").map(String.init).filter { !fillers.contains($0) }
            .map { w -> String in (w.count >= 3 && (w.hasSuffix("은") || w.hasSuffix("는"))) ? String(w.dropLast()) : w }
        if let last = words.last, !suffix.isEmpty {
            words[words.count - 1] = suffix == "기" || last.hasSuffix("하") ? last + "기" : last + "하기"
        }
        return String(words.joined(separator: " ").prefix(30)).trimmingCharacters(in: .whitespaces)
    }
}
