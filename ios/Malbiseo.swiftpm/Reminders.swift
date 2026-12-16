import Foundation
import UserNotifications

/// 일정 알림 (안드로이드 ReminderScheduler 와 같은 역할). 이 기기에서만 울린다.
enum Reminders {
    static let options: [(Int, String)] = [
        (-1, "알림 없음"), (0, "정각"), (5, "5분 전"), (10, "10분 전"), (30, "30분 전"), (60, "1시간 전"), (1440, "하루 전"),
    ]

    static func label(_ min: Int) -> String {
        options.first { $0.0 == min }?.1 ?? "\(min)분 전"
    }

    static func schedule(_ s: Schedule) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [s.id])
        guard !s.done, s.remindBeforeMin >= 0 else { return }
        let fire = s.startAt.addingTimeInterval(TimeInterval(-s.remindBeforeMin * 60))
        guard fire > Date() else { return }
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return }

        let content = UNMutableNotificationContent()
        content.title = s.title
        content.body = s.remindBeforeMin == 0 ? "지금 시작해요" : "\(label(s.remindBeforeMin)) · \(Fmt.time.string(from: s.startAt)) 시작"
        content.sound = .default
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        let request = UNNotificationRequest(identifier: s.id, content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
        try? await center.add(request)
    }

    static func cancel(_ id: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }
}
