import SwiftUI
import UserNotifications

@main
struct MalbiseoApp: App {
    @StateObject private var model = AppModel()

    init() {
        // 메모 알림을 누르면 메모 탭으로, 앱을 보고 있을 때도 알림 배너가 뜨게
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if model.session == nil {
                    LoginView()
                } else {
                    MainTabView()
                }
            }
            .environmentObject(model)
            .tint(Color(red: 0.31, green: 0.27, blue: 0.90)) // 말비서 보라색 #4F46E5
        }
    }
}
