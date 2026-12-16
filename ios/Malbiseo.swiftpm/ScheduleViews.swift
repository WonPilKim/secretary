import SwiftUI

/// 일정 탭: 달력에서 날짜 선택 → 그날 일정 목록, 완료 체크
struct ScheduleTabView: View {
    @EnvironmentObject var model: AppModel
    @State private var day = Date()

    private var items: [Schedule] { model.items(on: day) }

    var body: some View {
        TabScreen {
            ScreenHeader(title: "일정", subtitle: Fmt.year.string(from: day))

            DatePicker("날짜", selection: $day, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .environment(\.locale, Locale(identifier: "ko_KR"))
                .card()
                .padding(.horizontal, 16)

            HStack {
                Text(Calendar.current.isDateInToday(day) ? "오늘 · \(Fmt.date.string(from: day))" : Fmt.date.string(from: day))
                    .font(.headline)
                Spacer()
                if !items.isEmpty {
                    Text("\(items.filter { $0.done }.count)/\(items.count) 완료").font(.caption).foregroundColor(.subText)
                }
                if !Calendar.current.isDateInToday(day) {
                    Button("오늘") { day = Date() }.font(.subheadline)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)

            if items.isEmpty {
                EmptyStateView(systemName: "calendar.badge.checkmark", title: "일정이 없어요",
                               message: "안드로이드 앱이나 비서에게 말해서 일정을 추가할 수 있어요")
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(items) { s in ScheduleRow(item: s) }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

struct ScheduleRow: View {
    @EnvironmentObject var model: AppModel
    let item: Schedule

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Fmt.time.string(from: item.startAt).components(separatedBy: " ").first ?? "")
                    .font(.caption2).foregroundColor(.subText)
                Text(Fmt.time.string(from: item.startAt).components(separatedBy: " ").last ?? "")
                    .font(.headline).foregroundColor(item.done ? .subText : .primary)
            }
            .frame(width: 58, alignment: .leading)

            RoundedRectangle(cornerRadius: 2)
                .fill(item.done ? Color.cardBorder : Color.brand)
                .frame(width: 4, height: 40)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.headline)
                    .strikethrough(item.done)
                    .foregroundColor(item.done ? .subText : .primary)
                    .lineLimit(1)
                let meta = ([item.remindBeforeMin >= 0 ? "🔔 \(item.remindBeforeMin)분 전" : nil,
                             item.note.isEmpty ? nil : item.note] as [String?]).compactMap { $0 }.joined(separator: " · ")
                if !meta.isEmpty {
                    Text(meta).font(.caption).foregroundColor(.subText).lineLimit(1)
                }
            }
            Spacer()
            Button {
                Task { await model.toggleDone(item) }
            } label: {
                Image(systemName: item.done ? "checkmark.square.fill" : "square")
                    .font(.title2)
                    .foregroundColor(item.done ? .brand : .subText)
            }
            .buttonStyle(.plain)
        }
        .card()
    }
}
