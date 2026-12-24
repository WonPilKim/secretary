import Foundation

/// 공유용 글·파일 만들기 (안드로이드 ScheduleShare.kt 와 같은 형식)
enum ShareText {
    static func schedule(_ s: Schedule) -> String {
        var t = "[일정] \(s.title)\n일시: \(Fmt.date.string(from: s.startAt)) \(Fmt.time.string(from: s.startAt))\n"
        if !s.note.isEmpty { t += "메모: \(s.note)\n" }
        return t + "\n말비서에서 보냄 · malbiseo.kr/app"
    }

    static func day(_ day: Date, _ items: [Schedule]) -> String {
        var t = "[일정] \(Fmt.date.string(from: day))\n"
        for s in items.sorted(by: { $0.startAt < $1.startAt }) {
            t += "• \(Fmt.time.string(from: s.startAt)) \(s.title)" + (s.done ? " (완료)" : "") + "\n"
            if !s.note.isEmpty { t += "   \(s.note.replacingOccurrences(of: "\n", with: " "))\n" }
        }
        return t + "\n말비서에서 보냄 · malbiseo.kr/app"
    }

    static func memo(_ m: Memo) -> String {
        let atts: [MemoAttachment] = m.attachments ?? []
        let photos: Int = atts.filter { $0.type == "photo" }.count
        let audios: Int = atts.count - photos
        var extra = ""
        if photos > 0 { extra += "사진 " + String(photos) + "장 " }
        if audios > 0 { extra += "음성 " + String(audios) + "개 " }
        if !extra.isEmpty { extra = "\n(" + extra + "첨부 · 앱에서 볼 수 있어요)" }
        return m.text + extra + "\n\n말비서에서 보냄 · malbiseo.kr/app"
    }

    static func meeting(_ m: Meeting) -> String {
        var t = "\(m.title)\n\(Fmt.dateTime.string(from: m.createdAt))\n\n"
        if let s = m.summary { t += s + "\n\n" }
        return t + "— 녹취록 —\n" + m.transcript
    }
}

/// 표준 캘린더 파일(.ics). 공유 화면에서 "캘린더"를 고르거나 파일을 열면 iPhone 캘린더로 가져올 수 있다.
enum IcsFile {
    private static let utc: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return f
    }()

    static func url(for items: [Schedule], name: String) -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).ics")
        try? build(items).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func build(_ items: [Schedule], durationMin: Int = 60) -> String {
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Malbiseo//Malbiseo App//KO",
                     "CALSCALE:GREGORIAN", "METHOD:PUBLISH"]
        let stamp = utc.string(from: Date())
        for s in items.sorted(by: { $0.startAt < $1.startAt }) {
            lines += ["BEGIN:VEVENT", "UID:\(s.id)@malbiseo.kr", "DTSTAMP:\(stamp)",
                      "DTSTART:\(utc.string(from: s.startAt))",
                      "DTEND:\(utc.string(from: s.startAt.addingTimeInterval(TimeInterval(durationMin * 60))))",
                      "SUMMARY:\(escape(s.title))"]
            if !s.note.isEmpty { lines.append("DESCRIPTION:\(escape(s.note))") }
            if s.remindBeforeMin >= 0 {
                lines += ["BEGIN:VALARM", "ACTION:DISPLAY", "DESCRIPTION:\(escape(s.title))",
                          "TRIGGER:-PT\(s.remindBeforeMin)M", "END:VALARM"]
            }
            lines.append("END:VEVENT")
        }
        lines.append("END:VCALENDAR")
        return lines.map(fold).joined(separator: "\r\n") + "\r\n"
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    /// 한 줄이 75바이트를 넘으면 접는다 (한글이 쪼개지지 않게)
    private static func fold(_ line: String) -> String {
        var out = ""
        var bytes = 0
        for ch in line {
            let len = String(ch).utf8.count
            if bytes + len > 74 { out += "\r\n "; bytes = 1 }
            out.append(ch)
            bytes += len
        }
        return out
    }
}
