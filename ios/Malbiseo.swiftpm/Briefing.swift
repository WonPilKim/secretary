import Foundation
import UserNotifications

/// 아침 브리핑: 날씨(기상청) · 증시(한국은행, 지난 거래일 종가) · 오늘 일정 · 메모 알림 · 회의 할 일 · 목표
/// 안드로이드 briefing/Briefing.kt 와 같은 내용. 일정·메모 등은 기기 안의 기록으로 만들고,
/// 날씨·증시만 공공 API 에서 가져온다 (API 키는 Firebase 콘솔의 config/briefing 문서).
enum Briefing {

    // MARK: 설정 (이 기기에만 저장)

    static let enabledKey = "malbiseo.briefing.on"
    static let minuteKey = "malbiseo.briefing.minute"       // 하루 중 분 (기본 7:00 = 420)
    static let regionKey = "malbiseo.briefing.region"
    static let weatherKey = "malbiseo.briefing.weather"
    static let marketKey = "malbiseo.briefing.market"
    /// 알람 단축어(클립보드 "말비서 브리핑" + 앱 열기)로 브리핑을 여는지
    static let clipKey = "malbiseo.briefing.clip"
    static let allKeys = [enabledKey, minuteKey, regionKey, weatherKey, marketKey, clipKey]

    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
    static var minute: Int { UserDefaults.standard.object(forKey: minuteKey) as? Int ?? 7 * 60 }
    static var regionName: String { UserDefaults.standard.string(forKey: regionKey) ?? "서울" }
    static var weatherOn: Bool { UserDefaults.standard.object(forKey: weatherKey) as? Bool ?? true }
    static var marketOn: Bool { UserDefaults.standard.object(forKey: marketKey) as? Bool ?? true }

    /// 기상청 격자 좌표 (nx, ny)
    struct Region: Hashable { let name: String; let nx: Int; let ny: Int }
    static let regions: [Region] = [
        Region(name: "서울", nx: 60, ny: 127), Region(name: "인천", nx: 55, ny: 124), Region(name: "수원", nx: 60, ny: 121),
        Region(name: "성남", nx: 63, ny: 124), Region(name: "고양", nx: 57, ny: 128), Region(name: "용인", nx: 64, ny: 119),
        Region(name: "춘천", nx: 73, ny: 134), Region(name: "원주", nx: 76, ny: 122), Region(name: "강릉", nx: 92, ny: 131),
        Region(name: "청주", nx: 69, ny: 106), Region(name: "천안", nx: 63, ny: 110), Region(name: "대전", nx: 67, ny: 100),
        Region(name: "세종", nx: 66, ny: 103), Region(name: "전주", nx: 63, ny: 89), Region(name: "광주", nx: 58, ny: 74),
        Region(name: "대구", nx: 89, ny: 90), Region(name: "포항", nx: 102, ny: 94), Region(name: "울산", nx: 102, ny: 84),
        Region(name: "부산", nx: 98, ny: 76), Region(name: "창원", nx: 90, ny: 77), Region(name: "제주", nx: 52, ny: 38),
    ]
    static var region: Region { regions.first { $0.name == regionName } ?? regions[0] }

    // MARK: 매일 알림

    static let notificationId = "briefing.daily"

    /// 매일 정한 시각에 "브리핑 들어 보세요" 알림 (누르면 앱이 열리며 읽어 준다)
    static func schedule() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [notificationId])
        guard enabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "☀️ 좋은 아침이에요, 브리핑 들어 보세요"
        content.body = "날씨·증시·오늘 일정을 읽어 드릴게요. 누르면 바로 들려 드려요."
        content.sound = .default
        var comps = DateComponents()
        comps.hour = minute / 60
        comps.minute = minute % 60
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        try? await center.add(UNNotificationRequest(identifier: notificationId, content: content, trigger: trigger))
    }

    // MARK: 날씨

    struct Weather {
        let region: String
        let min: Double?
        let max: Double?
        let sky: String          // 맑음 · 구름 많음 · 흐림
        let rainHour: Int?       // 비·눈이 처음 오는 시각
        let rainKind: String     // 비 · 비나 눈 · 눈 · 소나기
        let pop: Int             // 낮 동안 가장 높은 강수 확률
    }

    static func fetchWeather(key: String, region r: Region, now: Date = Date()) async throws -> Weather {
        let cal = Calendar.current
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyyMMdd"
        // 오늘 02시 발표분(02:10 이후 제공)에 오늘 최저·최고가 모두 들어 있다. 그 전이면 어제 23시 발표분.
        let early = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now) < 2 * 60 + 15
        let baseDay = early ? cal.date(byAdding: .day, value: -1, to: now)! : now
        let baseTime = early ? "2300" : "0200"
        let today = df.string(from: now)
        let k = key.contains("%") ? key : (key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key)
        let url = URL(string: "https://apis.data.go.kr/1360000/VilageFcstInfoService_2.0/getVilageFcst?serviceKey=\(k)"
                      + "&pageNo=1&numOfRows=1000&dataType=JSON&base_date=\(df.string(from: baseDay))&base_time=\(baseTime)&nx=\(r.nx)&ny=\(r.ny)")!
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = (json["response"] as? [String: Any])?["body"] as? [String: Any],
              let items = (body["items"] as? [String: Any])?["item"] as? [[String: Any]] else {
            throw AppError(message: "날씨를 받아 오지 못했어요.")
        }
        var tmin: Double?, tmax: Double?, skyNoon: Int?, pop = 0, rainHour: Int?, rainCode = 0
        for it in items where (it["fcstDate"] as? String) == today {
            let cat = it["category"] as? String ?? ""
            let hour = Int((it["fcstTime"] as? String ?? "0000").prefix(2)) ?? 0
            let raw = "\(it["fcstValue"] ?? "")"
            let v = Double(raw)
            switch cat {
            case "TMN": tmin = v
            case "TMX": tmax = v
            case "SKY": if hour == 12 || skyNoon == nil { skyNoon = Int(raw) }
            case "POP": if (6...21).contains(hour) { pop = Swift.max(pop, Int(raw) ?? 0) }
            case "PTY":
                let c = Int(raw) ?? 0
                if c > 0 && (6...21).contains(hour) && rainHour == nil { rainHour = hour; rainCode = c }
            default: break
            }
        }
        let sky = skyNoon == 4 ? "흐림" : skyNoon == 3 ? "구름 많음" : "맑음"
        let kind = [1: "비", 2: "비나 눈", 3: "눈", 4: "소나기"][rainCode] ?? "비"
        return Weather(region: r.name, min: tmin, max: tmax, sky: sky, rainHour: rainHour, rainKind: kind, pop: pop)
    }

    // MARK: 증시 (한국은행 경제통계시스템, 주식시장(일) 802Y001 · 코스피 0001000 · 코스닥 0089000)

    struct Index {
        let name: String
        let date: Date
        let close: Double
        let change: Double
        var rate: Double { close - change != 0 ? change / (close - change) * 100 : 0 }
    }

    static func fetchIndex(key: String, code: String, name: String, now: Date = Date()) async throws -> Index {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyyMMdd"
        let start = df.string(from: Calendar.current.date(byAdding: .day, value: -20, to: now)!)
        let url = URL(string: "https://ecos.bok.or.kr/api/StatisticSearch/\(key)/json/kr/1/40/802Y001/D/\(start)/\(df.string(from: now))/\(code)")!
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = (json["StatisticSearch"] as? [String: Any])?["row"] as? [[String: Any]] else {
            throw AppError(message: "증시를 받아 오지 못했어요.")
        }
        let points = rows.compactMap { r -> (String, Double)? in
            guard let t = r["TIME"] as? String, let v = Double("\(r["DATA_VALUE"] ?? "")".replacingOccurrences(of: ",", with: "")) else { return nil }
            return (t, v)
        }.sorted { $0.0 < $1.0 }
        guard points.count >= 2, let day = df.date(from: points[points.count - 1].0) else {
            throw AppError(message: "증시 자료가 아직 없어요.")
        }
        let last = points[points.count - 1].1, prev = points[points.count - 2].1
        return Index(name: name, date: day, close: last, change: last - prev)
    }

    private static func weatherOrNil(_ key: String, region: Region, now: Date) async -> Weather? {
        guard !key.isEmpty else { return nil }
        return try? await fetchWeather(key: key, region: region, now: now)
    }

    private static func indexOrNil(_ key: String, code: String, name: String, now: Date) async -> Index? {
        guard !key.isEmpty else { return nil }
        return try? await fetchIndex(key: key, code: code, name: name, now: now)
    }

    /// 받침이 있으면 a, 없으면 b ("서울은" / "제주는")
    static func josa(_ word: String, _ a: String, _ b: String) -> String {
        guard let u = word.unicodeScalars.last?.value, (0xAC00...0xD7A3).contains(u) else { return word + b }
        return word + ((u - 0xAC00) % 28 == 0 ? b : a)
    }

    // MARK: 브리핑 만들기

    struct Content {
        var date = Date()
        var weather: Weather?
        var weatherNote: String?
        var indices: [Index] = []
        var marketNote: String?
        /// 화면용 "오늘" 줄 (이모지 포함)
        var lines: [String] = []
        /// 소리로 읽을 전체 문장
        var speech = ""
        /// 비서 말풍선용 짧은 요약이 아닌 전체 글
        var text: String { speech }
    }

    static func number(_ v: Double, digits: Int = 2) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = digits
        f.maximumFractionDigits = digits
        return f.string(from: NSNumber(value: v)) ?? String(format: "%.\(digits)f", v)
    }

    static func temp(_ v: Double) -> String {
        let n = Int(v.rounded())
        return n < 0 ? "영하 \(-n)도" : "\(n)도"
    }

    static func dayWord(_ d: Date, now: Date = Date()) -> String {
        let cal = Calendar.current
        if cal.isDateInYesterday(d) { return "어제" }
        if cal.isDateInToday(d) { return "오늘" }
        return Fmt.date.string(from: d).components(separatedBy: " (").first ?? Fmt.date.string(from: d)
    }

    @MainActor
    static func build(model: AppModel, now: Date = Date()) async -> Content {
        var c = Content(date: now)
        let keys = await model.briefingKeys()
        let wantWeather = weatherOn, wantMarket = marketOn

        // 날씨·증시는 동시에 받아 온다
        let r = region
        async let w = weatherOrNil(wantWeather ? keys.kma : "", region: r, now: now)
        async let kospi = indexOrNil(wantMarket ? keys.ecos : "", code: "0001000", name: "코스피", now: now)
        async let kosdaq = indexOrNil(wantMarket ? keys.ecos : "", code: "0089000", name: "코스닥", now: now)
        c.weather = await w
        c.indices = [await kospi, await kosdaq].compactMap { $0 }
        if wantWeather && c.weather == nil {
            c.weatherNote = keys.kma.isEmpty ? "날씨 키가 아직 설정되지 않았어요." : "날씨를 받아 오지 못했어요."
        }
        if wantMarket && c.indices.isEmpty {
            c.marketNote = keys.ecos.isEmpty ? "증시 키가 아직 설정되지 않았어요." : "증시를 받아 오지 못했어요."
        }

        var say: [String] = []
        let wd = DateFormatter()
        wd.locale = Locale(identifier: "ko_KR")
        wd.dateFormat = "M월 d일 EEEE"
        say.append("좋은 아침이에요. \(wd.string(from: now))이에요.")

        // 건강 앱 기록 (단축어로 받은 어제 기록): "어제 8,200걸음 걸었고, 5.2km 달렸어요."
        let yesterday = GoalLogic.key(Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now)
        if let h = HealthSync.last(), h.date == yesterday || h.date == GoalLogic.key(now) {
            if !h.speech.isEmpty { say.append(h.speech) }
            c.lines += h.lines
        }

        if let w = c.weather {
            var s = "\(josa(w.region, "은", "는")) \(w.sky == "맑음" ? "맑고" : w.sky == "흐림" ? "흐리고" : "구름이 많고")"
            if let lo = w.min, let hi = w.max { s += ", 최저 \(temp(lo)), 최고 \(temp(hi))예요." } else { s += "요." }
            say.append(s)
            if let h = w.rainHour {
                say.append("\(h < 12 ? "오전" : "오후") \(h > 12 ? h - 12 : h)시쯤 \(w.rainKind) 소식이 있어요. 우산 챙기세요.")
            } else if w.pop >= 40 {
                say.append("비 올 확률이 \(w.pop)%예요.")
            }
        }

        if let a = c.indices.first {
            var s = "\(dayWord(a.date, now: now)) \(josa(a.name, "은", "는")) \(number(a.close))로 마감했어요. " + changeWords(a, first: true)
            if c.indices.count > 1 {
                let b = c.indices[1]
                s += " \(josa(b.name, "은", "는")) \(number(b.close))로, " + changeWords(b, first: false)
            }
            say.append(s)
        }

        // 오늘 일정
        let cal = Calendar.current
        let todays = model.schedules.filter { !$0.done && cal.isDate($0.startAt, inSameDayAs: now) }.sorted { $0.startAt < $1.startAt }
        if todays.isEmpty {
            say.append("오늘은 일정이 없어요.")
        } else {
            say.append("오늘 일정은 \(todays.count)개예요. " + todays.prefix(4).map { "\(Fmt.time.string(from: $0.startAt)) \($0.title)" }.joined(separator: ", ") + ".")
            c.lines += todays.map { "📅 \(Fmt.time.string(from: $0.startAt)) \($0.title)" }
        }
        // 오늘 메모 알림
        let memoToday = model.memos.filter { m in m.remindAt.map { cal.isDate($0, inSameDayAs: now) && $0 >= now } ?? false }
            .sorted { ($0.remindAt ?? now) < ($1.remindAt ?? now) }
        if !memoToday.isEmpty {
            say.append("메모 알림이 \(memoToday.count)개 있어요. " + memoToday.prefix(3).map { "\(Fmt.time.string(from: $0.remindAt ?? now)) \(Reminders.memoTexts($0.text).0)" }.joined(separator: ", ") + ".")
            c.lines += memoToday.map { "🔔 \(Fmt.time.string(from: $0.remindAt ?? now)) \(Reminders.memoTexts($0.text).0)" }
        }
        // 회의에서 찾았지만 아직 추가하지 않은 할 일 중 오늘까지 (또는 지난 것)
        let endOfToday = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now
        let due = model.meetings.flatMap { m in
            (m.actions ?? []).filter { $0.status == "new" && $0.kind == "remind" && ($0.at ?? .distantFuture) < endOfToday }
                .map { ($0, m.title) }
        }
        if !due.isEmpty {
            say.append("오늘까지 할 일이 있어요. " + due.prefix(3).map { $0.0.title }.joined(separator: ", ") + ".")
            c.lines += due.map { "✨ \($0.0.title) 오늘까지 (\($0.1.isEmpty ? "회의" : $0.1))" }
        }
        // 목표 한마디
        let habits = model.goals.filter { $0.isHabit }
            .map { ($0, GoalLogic.progress($0, model.goalLogs)) }
            .sorted { $0.1.streak > $1.1.streak }
        if let best = habits.first, best.1.streak >= 2 {
            let s = "\(best.0.title) \(best.1.streak)일 연속이에요. 오늘도 해 볼까요?"
            say.append(s)
            c.lines.append("🎯 " + s)
        } else if !model.goals.isEmpty {
            let s = "목표 \(model.goals.count)개, 오늘도 기록해 보세요."
            say.append(s)
            c.lines.append("🎯 " + s)
        }
        say.append("오늘도 좋은 하루 보내세요.")
        c.speech = say.joined(separator: " ")
        return c
    }

    private static func changeWords(_ a: Index, first: Bool) -> String {
        let pt = number(abs(a.change)), pc = String(format: "%.1f", abs(a.rate))
        if abs(a.rate) < 0.05 { return first ? "전날과 거의 같아요." : "거의 그대로예요." }
        let dir = a.change > 0 ? "올랐어요." : "내렸어요."
        return first ? "전날보다 \(pt)포인트, \(pc)% \(dir)" : "\(pt)포인트, \(pc)% \(dir)"
    }
}
