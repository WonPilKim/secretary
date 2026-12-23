import Foundation

/// 앱 안 별점 요청 조건 (App Store 리뷰 팝업).
///
/// 메모·회의록·일정을 저장할 때마다 `recordSuccess()` 로 횟수를 센다.
/// 처음 쓴 지 3일이 지났고 저장을 5번 이상 했으면 요청한다.
/// 요청한 뒤에는 120일을 기다리고, 모두 합쳐 3번까지만 요청한다.
/// 실제로 창을 띄울지는 iOS 가 정한다 (1년에 최대 3번).
enum ReviewPrompt {
    private static let d = UserDefaults.standard
    private static let minSuccess = 5
    private static let minDaysSinceFirst: Double = 3
    private static let daysBetweenAsks: Double = 120
    private static let maxAsks = 3
    private static let day: Double = 24 * 60 * 60

    /// 저장 성공을 기록하고, 지금 별점을 요청해도 되면 true
    static func recordSuccess() -> Bool {
        let now = Date().timeIntervalSince1970
        if d.object(forKey: "review.firstUse") == nil { d.set(now, forKey: "review.firstUse") }
        let count = d.integer(forKey: "review.success") + 1
        d.set(count, forKey: "review.success")

        let first = d.double(forKey: "review.firstUse")
        let lastAsk = d.double(forKey: "review.lastAsk")
        return count >= minSuccess
            && now - first >= minDaysSinceFirst * day
            && d.integer(forKey: "review.asks") < maxAsks
            && (lastAsk == 0 || now - lastAsk >= daysBetweenAsks * day)
    }

    static func markAsked() {
        d.set(d.integer(forKey: "review.asks") + 1, forKey: "review.asks")
        d.set(Date().timeIntervalSince1970, forKey: "review.lastAsk")
    }

    /// 설정의 "말비서 평가하기" 버튼: App Store 리뷰 쓰기 화면
    static let writeReviewURL = URL(string: "https://apps.apple.com/app/id6848354981?action=write-review")!
}
