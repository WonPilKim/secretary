import SwiftUI

/// 메모 알림 (안드로이드 MemoRemind.kt 와 같은 화면)

/// 빠른 시간 버튼: 30분 뒤 · 오늘 저녁 8시(지나면 빠짐) · 내일 아침 7시
enum MemoQuickTimes {
    static func list(now: Date = Date()) -> [(String, Date)] {
        let cal = Calendar.current
        var t = cal.dateComponents([.year, .month, .day, .hour, .minute], from: now.addingTimeInterval(30 * 60))
        t.second = 0
        var out: [(String, Date)] = [("30분 뒤", cal.date(from: t) ?? now.addingTimeInterval(30 * 60))]
        if let eve = cal.date(bySettingHour: 20, minute: 0, second: 0, of: now), eve > now.addingTimeInterval(30 * 60) {
            out.append(("오늘 저녁 8시", eve))
        }
        if let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)),
           let morning = cal.date(bySettingHour: 7, minute: 0, second: 0, of: tomorrow) {
            out.append(("내일 아침 7시", morning))
        }
        return out
    }
}

/// 메모 쓰기 화면의 🔔 알림 칸: 켜고 끄기, 빠른 버튼, 날짜·시간 직접 고르기
struct MemoRemindEditor: View {
    @Binding var remindAt: Date?
    @State private var showPicker = false

    var body: some View {
        let quick = MemoQuickTimes.list()
        VStack(alignment: .leading, spacing: 6) {
            Text("알림").font(.subheadline.weight(.semibold)).foregroundColor(.subText)
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: Binding(get: { remindAt != nil },
                                     set: { remindAt = $0 ? quick.last?.1 : nil; if !$0 { showPicker = false } })) {
                    Text("🔔 알림 받기").font(.headline)
                }
                .tint(.brand)
                if let at = remindAt {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(quick, id: \.0) { q in
                                chip(q.0, selected: abs(at.timeIntervalSince(q.1)) < 60) { remindAt = q.1; showPicker = false }
                            }
                            chip("직접 선택", selected: showPicker) { showPicker.toggle() }
                        }
                    }
                    Button { showPicker.toggle() } label: {
                        HStack {
                            Text(Reminders.memoLabel(at) + (at <= Date() ? " (지난 시간)" : ""))
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(at <= Date() ? .red : .onBrandContainer)
                            Spacer()
                            Text("변경 ›").font(.subheadline.weight(.bold)).foregroundColor(.brand)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .background(Color.brandContainer)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    if showPicker {
                        DatePicker("알림 시간", selection: Binding(get: { at }, set: { remindAt = $0 }),
                                   in: Date()..., displayedComponents: [.date, .hourAndMinute])
                            .datePickerStyle(.graphical)
                            .environment(\.locale, Locale(identifier: "ko_KR"))
                            .tint(.brand)
                    }
                }
            }
            .padding(14)
            .background(Color.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(remindAt != nil ? Color.brand : Color.cardBorder, lineWidth: remindAt != nil ? 2 : 1))
        }
    }

    private func chip(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(selected ? Color.brand : Color.appBackground)
                .foregroundColor(selected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// 메모 카드의 🔔 시간 표시 (지난 알림은 흐리게 "알림 완료")
struct MemoBell: View {
    let at: Date

    var body: some View {
        let done = at <= Date()
        Text(done ? "✓ 알림 완료 · \(Reminders.memoLabel(at))" : "🔔 \(Reminders.memoLabel(at))")
            .font(.caption.weight(.bold))
            .foregroundColor(done ? .subText : .brand)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(done ? Color.appBackground : Color.brandContainer)
            .clipShape(Capsule())
    }
}

/// 메모 목록 맨 위: 다가오는 알림 묶음
struct UpcomingMemoReminders: View {
    let memos: [Memo]
    let onOpen: (Memo) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("🔔 다가오는 알림 \(memos.count)개").font(.subheadline.weight(.heavy)).foregroundColor(.onBrandContainer)
            ForEach(memos.prefix(5)) { m in
                Button { onOpen(m) } label: {
                    HStack {
                        Text(Reminders.memoTexts(m.text).0).font(.subheadline.weight(.bold)).lineLimit(1)
                        Spacer()
                        Text(Reminders.memoLabel(m.remindAt ?? Date())).font(.caption.weight(.bold)).foregroundColor(.brand)
                    }
                    .padding(.horizontal, 11).padding(.vertical, 9)
                    .background(Color.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.brandContainer)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// 메모 보기 + 알림 설정 (메뉴 "알림 설정", 다가오는 알림, 알림을 눌러 열었을 때)
struct MemoRemindSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let memo: Memo
    @State private var remindAt: Date?
    @State private var saving = false
    @State private var error: String?

    init(memo: Memo) {
        self.memo = memo
        _remindAt = State(initialValue: memo.remindAt)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        if !memo.text.isEmpty {
                            Text(memo.text).font(.body).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                        }
                        if let atts = memo.attachments, !atts.isEmpty { MemoAttachRow(attachments: atts) }
                        Text(Fmt.shortDateTime.string(from: memo.createdAt)).font(.caption).foregroundColor(.subText)
                    }
                    .card()
                    MemoRemindEditor(remindAt: $remindAt)
                    if let error { Text(error).font(.footnote).foregroundColor(.red) }
                }
                .padding(16)
            }
            .background(Color.appBackground.ignoresSafeArea())
            .navigationTitle("메모")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "저장 중…" : "저장") {
                        if let at = remindAt, at <= Date(), at != memo.remindAt {
                            error = "알림 시간이 이미 지났어요. 시간을 다시 골라 주세요."
                            return
                        }
                        saving = true
                        Task {
                            let ok = await model.setMemoRemind(memo, at: remindAt)
                            saving = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(saving || remindAt == memo.remindAt)
                }
            }
        }
    }
}
