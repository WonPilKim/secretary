import SwiftUI
import UIKit

// 안드로이드 앱(Theme.kt)과 같은 색. 밝은/어두운 모드를 자동으로 따른다.
private func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
    Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    static let brand = dynamic(0x4F46E5, 0xA5B4FC)
    static let brandContainer = dynamic(0xE6E8FF, 0x312E81)
    static let onBrandContainer = dynamic(0x1E1B4B, 0xE0E7FF)
    static let accentAmber = dynamic(0xF59E0B, 0xFBBF24)
    static let amberContainer = dynamic(0xFFF1D6, 0x4A3410)
    static let appBackground = dynamic(0xF6F7FB, 0x0F1117)
    static let cardBackground = dynamic(0xFFFFFF, 0x1A1D27)
    static let cardBorder = dynamic(0xE6E8EF, 0x2A2E3B)
    static let subText = dynamic(0x5B6172, 0xA3A9BA)
}

/// 안드로이드 AppCard 와 같은 둥근 카드
struct CardStyle: ViewModifier {
    var background: Color = .cardBackground
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.cardBorder, lineWidth: 1))
    }
}

extension View {
    func card(_ background: Color = .cardBackground) -> some View { modifier(CardStyle(background: background)) }
}

/// 안드로이드 ScreenHeader 와 같은 머리글: 위에 작은 보라색 부제, 아래에 큰 제목
struct ScreenHeader: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let subtitle {
                Text(subtitle).font(.subheadline.weight(.semibold)).foregroundColor(.brand)
            }
            Text(title).font(.largeTitle.bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }
}

/// 둥근 사각 아이콘 타일
struct IconTile: View {
    let systemName: String
    var tint: Color = .brand
    var background: Color = .brandContainer
    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 18, weight: .semibold))
            .foregroundColor(tint)
            .frame(width: 42, height: 42)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct Pill: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Color.brandContainer)
            .foregroundColor(.brand)
            .clipShape(Capsule())
    }
}

/// 비어 있을 때 안내
struct EmptyStateView: View {
    let systemName: String
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemName).font(.system(size: 40)).foregroundColor(.brand.opacity(0.7))
            Text(title).font(.headline)
            Text(message).font(.footnote).foregroundColor(.subText).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

/// 날짜·시간 표시 (안드로이드 Common.kt 와 같은 형식)
enum Fmt {
    private static func make(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = pattern
        return f
    }
    static let date = make("M월 d일 (E)")
    static let shortDateTime = make("M월 d일 a h:mm")
    static let dateTime = make("yyyy.MM.dd HH:mm")
    static let time = make("a h:mm")
    static let year = make("yyyy년")
    static let clock = make("a h시 m분")
    static let fullDate = make("yyyy년 M월 d일 EEEE")

    static func duration(_ sec: Int) -> String { String(format: "%d:%02d", sec / 60, sec % 60) }

    static func greeting(_ now: Date = Date()) -> String {
        let h = Calendar.current.component(.hour, from: now)
        switch h {
        case 5..<12: return "좋은 아침이에요"
        case 12..<18: return "좋은 오후예요"
        default: return "좋은 저녁이에요"
        }
    }
}
