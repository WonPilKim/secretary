import SwiftUI

@main
struct MalbiseoApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            Group {
                if model.session == nil {
                    LoginView()
                } else {
                    MemoListView()
                }
            }
            .environmentObject(model)
            .tint(Color(red: 0.31, green: 0.27, blue: 0.90)) // 말비서 보라색 #4F46E5
        }
    }
}
