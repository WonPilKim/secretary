import Foundation
import UserNotifications

/// 일정 알림 (안드로이드 ReminderScheduler 와 같은 역할). 이 기기에서 울린다.
/// 1) 일정마다 고른 알림 (정각 ~ 하루 전)
/// 2) 전날 알림: 다음 날 일정이 있으면 전날 아침 8시에 미리 알려준다 (설정에서 켜고 끔)
enum Reminders {
    static let options: [(Int, String)] = [
        (-1, "알림 없음"), (0, "정각"), (5, "5분 전"), (10, "10분 전"), (30, "30분 전"), (60, "1시간 전"), (1440, "하루 전"),
    ]

    static func label(_ min: Int) -> String {
        options.first { $0.0 == min }?.1 ?? "\(min)분 전"
    }

    // MARK: 전날 알림 설정

    static let dayBeforeKey = "malbiseo.dayBeforeAlert"
    static let dayBeforeHour = 8

    /// 전날 알림 켜짐 여부 (기본: 켬)
    static var dayBeforeEnabled: Bool {
        UserDefaults.standard.object(forKey: dayBeforeKey) as? Bool ?? true
    }

    // MARK: 예약

    private static func ids(_ id: String) -> [String] { [id, id + ".eve"] }

    /// 일정 하나의 알림을 (다시) 예약한다
    static func schedule(_ s: Schedule) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids(s.id))
        guard !s.done, s.startAt > Date() else { return }
        guard await authorized() else { return }

        // 1) 일정별 알림
        if s.remindBeforeMin >= 0 {
            let fire = s.startAt.addingTimeInterval(TimeInterval(-s.remindBeforeMin * 60))
            if fire > Date() {
                let body = s.remindBeforeMin == 0
                    ? "지금 시작해요"
                    : "\(label(s.remindBeforeMin)) · \(Fmt.time.string(from: s.startAt)) 시작"
                await add(id: s.id, title: s.title, body: body, at: fire)
            }
        }

        // 2) 전날 아침 8시 알림 (이미 '하루 전' 알림을 고른 일정은 겹치지 않게 뺀다)
        if dayBeforeEnabled && s.remindBeforeMin != 1440 {
            let cal = Calendar.current
            if let prevDay = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: s.startAt)),
               let eve = cal.date(bySettingHour: dayBeforeHour, minute: 0, second: 0, of: prevDay),
               eve > Date() {
                await add(id: s.id + ".eve", title: "내일 일정 · \(s.title)",
                          body: "\(Fmt.date.string(from: s.startAt)) \(Fmt.time.string(from: s.startAt)) 시작", at: eve)
            }
        }
    }

    /// 앱을 열거나 새로고침할 때: 안드로이드에서 만든 일정까지 포함해 다가오는 일정 알림을 모두 다시 예약
    /// (iOS 는 앱당 예약 알림이 64개까지라 가까운 일정 20개만 — 나머지는 목표 알림 몫)
    static func rescheduleAll(_ items: [Schedule]) async {
        let upcoming = items.filter { !$0.done && $0.startAt > Date() }
            .sorted { $0.startAt < $1.startAt }
            .prefix(20)
        let center = UNUserNotificationCenter.current()
        // 목표 알림은 남겨 두고 일정 알림만 지운다
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { !$0.hasPrefix(goalPrefix) })
        guard !upcoming.isEmpty else { return }
        for s in upcoming { await schedule(s) }
    }

    // MARK: 목표 매일 알림

    private static let goalPrefix = "goal."
    /// 목표 알림에 쓸 수 있는 예약 개수 (일정 20개 × 2 를 빼고 남는 몫)
    private static let goalBudget = 24

    /// 목표마다 정한 시각에 "오늘 기록했나요?"를 며칠 치 미리 예약한다.
    /// 오늘 이미 기록했으면 오늘 것은 빼고, 앱을 열거나 기록할 때마다 새로 맞춘다.
    static func scheduleGoals(_ goals: [Goal], logs: [GoalLog]) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(goalPrefix) })
        let active = goals.filter { $0.remindOn }
        guard !active.isEmpty, await authorized() else { return }
        let days = max(2, min(7, goalBudget / active.count))
        let cal = Calendar.current
        let now = Date()
        for g in active {
            let logged = GoalLogic.progress(g, logs).loggedToday
            for i in 0..<days {
                if i == 0 && logged { continue }
                guard let day = cal.date(byAdding: .day, value: i, to: cal.startOfDay(for: now)),
                      let fire = cal.date(bySettingHour: g.remindMinute / 60, minute: g.remindMinute % 60, second: 0, of: day)
                else { continue }
                if g.endEpochDay >= 0 && GoalLogic.epochDay(day) > g.endEpochDay { break }   // 마감일이 지나면 더 알리지 않음
                if fire <= now { continue }
                let body = g.isHabit ? "오늘 했나요? 눌러서 체크해 주세요." : "오늘 기록을 남겨 주세요. 비서에게 말로 알려 줘도 돼요."
                await add(id: "\(goalPrefix)\(g.id).\(GoalLogic.key(day))", title: "목표 · \(g.title)", body: body, at: fire)
            }
        }
    }

    static func cancel(_ id: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids(id))
    }

    static func cancelAll() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }

    // MARK: 내부

    private static func authorized() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        default:
            return false
        }
    }

    private static func add(id: String, title: String, body: String, at date: Date) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let request = UNNotificationRequest(identifier: id, content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
        try? await UNUserNotificationCenter.current().add(request)
    }
}
