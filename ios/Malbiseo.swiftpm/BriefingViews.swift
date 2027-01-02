import SwiftUI
import AppIntents

/// 아침 브리핑 화면: 열면 바로 소리로 읽고, 읽는 내용을 카드로도 보여 준다
struct BriefingView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var content: Briefing.Content?
    @State private var speaking = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    hero
                    if let c = content {
                        weatherCard(c)
                        marketCard(c)
                        todayCard(c)
                        Text("증시: 한국은행 경제통계시스템 (지난 거래일 종가) · 날씨: 기상청 · 투자 조언이 아니에요")
                            .font(.caption2).foregroundColor(.subText).padding(.horizontal, 4)
                    } else {
                        HStack { Spacer(); ProgressView("브리핑을 준비하는 중…"); Spacer() }.padding(.top, 40)
                    }
                }
                .padding(16)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .background(Color.appBackground.ignoresSafeArea())
            .navigationTitle("아침 브리핑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { Speaker.shared.stop(); dismiss() }
                }
            }
        }
        .task {
            // 단축어가 건강 기록을 같이 보냈으면 목표에 먼저 넣고 브리핑에 담는다
            await HealthSync.applyPending(model: model)
            let c = await Briefing.build(model: model)
            content = c
            play(c)
        }
        .onDisappear { Speaker.shared.stop() }
    }

    private func play(_ c: Briefing.Content) {
        speaking = true
        Speaker.shared.speak(c.speech) { speaking = false }
    }

    private var hero: some View {
        let wd = DateFormatter()
        wd.locale = Locale(identifier: "ko_KR")
        wd.dateFormat = "M월 d일 (E)"
        return VStack(alignment: .leading, spacing: 4) {
            Text(wd.string(from: Date())).font(.subheadline).opacity(0.9)
            Text("좋은 아침이에요 ☀️").font(.title2.weight(.heavy))
            HStack(spacing: 10) {
                Button {
                    if speaking { Speaker.shared.stop(); speaking = false } else if let c = content { play(c) }
                } label: {
                    Image(systemName: speaking ? "pause.fill" : "play.fill")
                        .font(.headline).foregroundColor(.brand)
                        .frame(width: 38, height: 38).background(Color.white).clipShape(Circle())
                }
                .disabled(content == nil)
                Text(speaking ? "읽는 중이에요" : content == nil ? "준비 중" : "다시 듣기")
                    .font(.subheadline.weight(.semibold))
                Spacer()
            }
            .padding(10)
            .background(Color.white.opacity(0.18))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .padding(.top, 8)
        }
        .foregroundColor(.white)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [Color(red: 0.31, green: 0.27, blue: 0.9), Color(red: 0.49, green: 0.42, blue: 0.94)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder
    private func weatherCard(_ c: Briefing.Content) -> some View {
        if let w = c.weather {
            VStack(alignment: .leading, spacing: 6) {
                Text("날씨 · \(w.region)").font(.caption.weight(.heavy)).foregroundColor(.subText)
                HStack(spacing: 12) {
                    Text(w.rainHour != nil ? (w.rainKind == "눈" ? "🌨️" : "🌧️") : w.sky == "맑음" ? "☀️" : w.sky == "흐림" ? "☁️" : "⛅️")
                        .font(.system(size: 36))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(w.min.map { "\(Int($0.rounded()))°" } ?? "-") / \(w.max.map { "\(Int($0.rounded()))°" } ?? "-")")
                            .font(.title2.weight(.heavy))
                        Text("\(w.sky) · 강수 확률 \(w.pop)%" + (w.rainHour.map { " · \($0)시쯤 \(w.rainKind)" } ?? ""))
                            .font(.footnote).foregroundColor(.subText)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        } else if let note = c.weatherNote {
            noteCard("날씨", note)
        }
    }

    @ViewBuilder
    private func marketCard(_ c: Briefing.Content) -> some View {
        if let first = c.indices.first {
            VStack(alignment: .leading, spacing: 8) {
                Text("증시 · \(Fmt.date.string(from: first.date)) 종가").font(.caption.weight(.heavy)).foregroundColor(.subText)
                HStack(spacing: 8) {
                    ForEach(c.indices, id: \.name) { i in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(i.name).font(.caption.weight(.bold)).foregroundColor(.subText)
                            Text(Briefing.number(i.close)).font(.title3.weight(.heavy))
                            Text("\(i.change >= 0 ? "▲" : "▼") \(Briefing.number(abs(i.change))) (\(i.change >= 0 ? "+" : "-")\(String(format: "%.1f", abs(i.rate)))%)")
                                .font(.caption.weight(.bold))
                                .foregroundColor(i.change >= 0 ? Color(red: 0.88, green: 0.19, blue: 0.23) : Color(red: 0.11, green: 0.39, blue: 0.85))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color.appBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .card()
        } else if let note = c.marketNote {
            noteCard("증시", note)
        }
    }

    private func todayCard(_ c: Briefing.Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("오늘").font(.caption.weight(.heavy)).foregroundColor(.subText)
            if c.lines.isEmpty {
                Text("오늘은 일정이 없어요.").font(.subheadline)
            } else {
                ForEach(Array(c.lines.enumerated()), id: \.offset) { _, line in
                    Text(line).font(.subheadline)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func noteCard(_ title: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.heavy)).foregroundColor(.subText)
            Text(note).font(.footnote).foregroundColor(.subText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// 설정 탭의 "아침 브리핑" 카드
struct BriefingSettingsCard: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(Briefing.enabledKey) private var on = false
    @AppStorage(Briefing.minuteKey) private var minute = 7 * 60
    @AppStorage(Briefing.regionKey) private var region = "서울"
    @AppStorage(Briefing.weatherKey) private var weather = true
    @AppStorage(Briefing.marketKey) private var market = true
    @AppStorage(Briefing.clipKey) private var clip = false
    @State private var showGuide = false

    private var time: Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date() },
            set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                minute = (c.hour ?? 7) * 60 + (c.minute ?? 0)
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("아침 브리핑").font(.headline)
            Toggle(isOn: $on) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("매일 아침 브리핑")
                    Text("정한 시간에 알림이 오고, 누르면 날씨·증시·오늘 일정을 소리로 읽어 드려요.")
                        .font(.caption).foregroundColor(.subText)
                }
            }
            .tint(.brand)
            if on {
                DatePicker("시간", selection: time, displayedComponents: .hourAndMinute)
                    .environment(\.locale, Locale(identifier: "ko_KR"))
                Picker("날씨 지역", selection: $region) {
                    ForEach(Briefing.regions, id: \.name) { Text($0.name).tag($0.name) }
                }
                Toggle("날씨", isOn: $weather).tint(.brand)
                Toggle("증시 (코스피·코스닥)", isOn: $market).tint(.brand)
                VStack(alignment: .leading, spacing: 4) {
                    Text("⏰ 알람 끄면 바로 브리핑").font(.subheadline.weight(.bold))
                    Toggle("알람 단축어 쓰기", isOn: $clip).tint(.brand).font(.subheadline)
                    Text("단축어 앱에서 새 단축어: \"텍스트\" 말비서 브리핑 → \"클립보드에 복사\" → \"앱 열기\" Malbiseo (앱 목록에는 영문 이름). 그다음 자동화 → \"알람\" → \"알람이 멈출 때\" → 이 단축어 → 즉시 실행. 알람을 끄면 말비서가 열리면서 바로 읽어 드려요. 걸음·러닝 목표가 있으면 목표 화면의 ⌚ 건강 앱 자동 기록 안내대로 만들면 어제 기록도 같이 넣어요.")
                        .font(.caption).foregroundColor(.subText)
                    Text("붙여넣기를 매번 묻지 않게: 설정 앱 → 말비서 → 다른 앱에서 붙여넣기 → 허용")
                        .font(.caption2).foregroundColor(.subText)
                }
                .padding(10)
                .background(Color.orange.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            Button { showGuide = true } label: {
                Label("지금 들어 보기", systemImage: "speaker.wave.2.fill").font(.subheadline.weight(.semibold))
            }
        }
        .onChange(of: on) { _ in Task { await Briefing.schedule() } }
        .onChange(of: minute) { _ in Task { await Briefing.schedule() } }
        .sheet(isPresented: $showGuide) { BriefingView().environmentObject(model) }
    }
}

/// 단축어·Siri 용 "브리핑 듣기" (앱을 열고 브리핑을 읽는다)
@available(iOS 16.0, *)
struct ListenBriefingIntent: AppIntent {
    static var title: LocalizedStringResource = "브리핑 듣기"
    static var description = IntentDescription("말비서가 오늘 날씨·증시·일정을 읽어 줘요.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        NotificationRouter.shared.openBriefing = true
        return .result()
    }
}

@available(iOS 16.0, *)
struct MalbiseoShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ListenBriefingIntent(), phrases: ["\(.applicationName) 브리핑 듣기", "\(.applicationName) 브리핑"])
    }
}
