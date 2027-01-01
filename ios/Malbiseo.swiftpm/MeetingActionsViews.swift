import SwiftUI

/// 회의록 상세의 "✨ 회의에서 찾은 할 일" 카드
/// 항목마다 [일정에 추가] / [메모 알림 걸기] / [메모로 저장] · [빼기]
struct MeetingActionsCard: View {
    @EnvironmentObject var model: AppModel
    let meeting: Meeting
    @Binding var finding: Bool
    @State private var confirm: MeetingAction?

    private var list: [MeetingAction] { meeting.actions ?? [] }
    private var shown: [MeetingAction] { list.filter { $0.status != "removed" } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("✨ 회의에서 찾은 할 일" + (shown.isEmpty ? "" : " \(shown.count)개"))
                    .font(.headline).foregroundColor(.brand)
                Spacer()
                if finding {
                    ProgressView()
                } else {
                    Button("다시 찾기") { refind() }.font(.subheadline.weight(.semibold))
                }
            }
            Text(finding ? (AISummary.isAvailable ? "Apple Intelligence 가 이 기기 안에서 찾는 중이에요…" : "회의 내용에서 찾는 중이에요…")
                 : shown.isEmpty ? "회의 내용에서 할 일이나 다음 일정을 찾지 못했어요. 녹취록에 \"금요일까지\", \"다음 주 화요일 2시\" 같은 말이 있으면 찾아 드려요."
                 : "회의 내용에서 찾았어요. 맞는 것만 추가하세요.")
                .font(.footnote).foregroundColor(.subText)

            ForEach(shown) { a in row(a) }
        }
        .padding(14)
        .background(
            LinearGradient(colors: [Color.brand.opacity(0.09), Color.purple.opacity(0.07)], startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.brand.opacity(0.3), lineWidth: 1.5))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .sheet(item: $confirm) { a in
            MeetingActionSheet(action: a, meetingTitle: meeting.title) { updated in
                save(updated)
            }
            .environmentObject(model)
        }
    }

    private func refind() {
        finding = true
        Task {
            await model.findMeetingActions(meeting)
            finding = false
        }
    }

    private func save(_ a: MeetingAction) {
        let next = list.map { $0.id == a.id ? a : $0 }
        Task { await model.setMeetingActions(meeting.id, next) }
    }

    private static func icon(_ kind: String) -> String { kind == "schedule" ? "📅" : kind == "remind" ? "🔔" : "📝" }

    private func whenText(_ a: MeetingAction) -> String {
        guard let at = a.at else { return "" }
        if a.kind == "remind" { return "\(Fmt.date.string(from: at))까지 · 그날 \(Fmt.time.string(from: at)) 알림" }
        return Reminders.memoLabel(at)
    }

    private func doneText(_ a: MeetingAction) -> String {
        switch a.kind {
        case "schedule": return "✓ 일정에 추가됨 · " + (a.at.map { Reminders.memoLabel($0) } ?? "")
        case "remind": return "✓ 알림 · " + (a.at.map { Reminders.memoLabel($0) } ?? "")
        default: return "✓ 메모에 저장됨"
        }
    }

    private func buttonText(_ kind: String) -> String {
        kind == "schedule" ? "일정에 추가" : kind == "remind" ? "메모 알림 걸기" : "메모로 저장"
    }

    @ViewBuilder
    private func row(_ a: MeetingAction) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(Self.icon(a.kind)) \(a.title)").font(.subheadline.weight(.bold))
            if a.status == "added" {
                Text(doneText(a)).font(.caption.weight(.bold)).foregroundColor(.brand).padding(.top, 2)
            } else {
                let w = whenText(a)
                if !w.isEmpty { Text(w).font(.caption).foregroundColor(.subText) }
                if !a.quote.isEmpty {
                    Text("\"\(a.quote)\"").font(.caption).italic().foregroundColor(.subText.opacity(0.8)).lineLimit(2)
                }
                HStack(spacing: 6) {
                    Button { confirm = a } label: {
                        Text(buttonText(a.kind)).font(.caption.weight(.bold))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(a.kind == "schedule" ? Color.brand : Color.brand.opacity(0.12))
                            .foregroundColor(a.kind == "schedule" ? .white : .brand)
                            .clipShape(Capsule())
                    }
                    Button {
                        var b = a
                        b.status = "removed"
                        save(b)
                    } label: {
                        Text("빼기").font(.caption.weight(.bold))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(Color.gray.opacity(0.12)).foregroundColor(.subText)
                            .clipShape(Capsule())
                    }
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(Color.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

/// 추가 전 확인: 제목·날짜·시간을 고칠 수 있다. 저장은 사용자가 직접.
struct MeetingActionSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let action: MeetingAction
    let meetingTitle: String
    let onDone: (MeetingAction) -> Void

    @State private var title = ""
    @State private var at = Date()
    @State private var saving = false
    @State private var error: String?

    private var needsTime: Bool { action.kind != "memo" }
    private var heading: String {
        action.kind == "schedule" ? "일정에 추가할까요?" : action.kind == "remind" ? "메모 알림을 걸까요?" : "메모로 저장할까요?"
    }
    private var confirmText: String {
        action.kind == "schedule" ? "일정에 추가" : action.kind == "remind" ? "알림 걸기" : "저장"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("제목", text: $title)
                } header: {
                    Text("회의에서 찾은 내용이에요. 틀린 곳은 고쳐 주세요.")
                }
                if needsTime {
                    Section(action.kind == "schedule" ? "날짜 · 시간" : "알림") {
                        DatePicker(action.kind == "schedule" ? "시작" : "알림 시각", selection: $at, in: Date()...)
                            .environment(\.locale, Locale(identifier: "ko_KR"))
                        if action.kind == "schedule" {
                            Text("10분 전에 알려 드려요.").font(.footnote).foregroundColor(.subText)
                        }
                    }
                }
                Section("메모") {
                    Text(noteText).font(.footnote).foregroundColor(.subText)
                }
                if let error { Text(error).foregroundColor(.red).font(.footnote) }
            }
            .navigationTitle(heading)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else { Button(confirmText) { Task { await save() } }.bold() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            title = action.title
            at = action.at ?? Calendar.current.date(bySettingHour: 9, minute: 0, second: 0,
                                                    of: Date().addingTimeInterval(86_400)) ?? Date()
        }
    }

    private var noteText: String {
        let name = meetingTitle.isEmpty ? "회의" : meetingTitle
        return "\(name)에서" + (action.quote.isEmpty ? "" : " · \"\(action.quote)\"")
    }

    private func save() async {
        let t = title.trimmingCharacters(in: .whitespaces).isEmpty ? action.title : title.trimmingCharacters(in: .whitespaces)
        if needsTime && at <= Date() {
            error = "이미 지난 시간이에요. 시간을 다시 골라 주세요."
            return
        }
        saving = true
        defer { saving = false }
        let ok: Bool
        switch action.kind {
        case "schedule":
            ok = await model.saveSchedule(Schedule(id: FirebaseREST.newId(), title: t, note: String(noteText.prefix(200)),
                                                   startAt: at, remindBeforeMin: 10, done: false))
        case "remind":
            ok = await model.addMemo("\(t)\n(\(noteText))", remindAt: at)
        default:
            ok = await model.addMemo("\(t)\n(\(noteText))")
        }
        guard ok else {
            error = "저장하지 못했어요. 잠시 후 다시 시도해 주세요."
            return
        }
        var done = action
        done.title = t
        done.at = needsTime ? at : nil
        done.status = "added"
        onDone(done)
        dismiss()
    }
}
