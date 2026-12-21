import MapKit
import SwiftUI

/// 길안내 화면: AR 카메라 + 다음 안내 + 방향 화살표 + 미니맵
struct NavigationScreen: View {
    let destination: Place

    @Environment(LocationService.self) private var location
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppSettings.routeSourceKey) private var routeSourceRaw = RouteSource.automatic.rawValue
    @AppStorage(AppSettings.voiceEnabledKey) private var voiceEnabled = true

    @State private var engine: NavigationEngine
    @State private var speech = SpeechGuide()
    @State private var routeRequested = false
    @State private var resetToken = 0
    @State private var mapExpanded = false

    init(destination: Place) {
        self.destination = destination
        _engine = State(initialValue: NavigationEngine(destination: destination.coordinate,
                                                       destinationName: destination.name))
    }

    var body: some View {
        ZStack {
            if ARNavigationView.isSupported {
                ARNavigationView(userLocation: location.location,
                                 pathAhead: engine.phase == .arrived ? [] : engine.pathAhead(),
                                 destination: destination.coordinate,
                                 resetToken: resetToken)
                    .ignoresSafeArea()
            } else {
                // 시뮬레이터나 AR 미지원 기기: 지도로 대신 안내
                routeMap(interactive: true).ignoresSafeArea()
            }

            VStack(spacing: 12) {
                topCard
                warnings
                Spacer()
                if engine.phase == .navigating || engine.phase == .rerouting {
                    directionArrow
                }
                bottomBar
            }
            .padding()

            phaseOverlay
        }
        .statusBarHidden()
        .onAppear(perform: start)
        .onDisappear(perform: stop)
        .onChange(of: location.location) { _, newLocation in
            guard let newLocation else { return }
            if !routeRequested {
                routeRequested = true
                engine.requestRoute(from: newLocation)
            } else {
                engine.update(location: newLocation)
            }
        }
    }

    // MARK: - 화면 조각

    private var topCard: some View {
        HStack(spacing: 14) {
            Image(systemName: turnSymbol(for: engine.nextStep?.instruction))
                .font(.system(size: 34, weight: .bold))
                .frame(width: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(engine.nextStep.map { _ in Format.distance(engine.distanceToNextStep) } ?? Format.distance(engine.remainingDistance))
                    .font(.title2.bold())
                Text(engine.nextStep?.instruction ?? "\(destination.name) 방향으로 이동")
                    .font(.subheadline)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding()
        .background(Color(red: 0.05, green: 0.35, blue: 0.45).opacity(0.92), in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder private var warnings: some View {
        if let speed = location.location?.speed, speed > 4 {
            pill("이동 속도가 빨라요. 차량에서는 사용하지 마세요.", color: .red)
        } else if engine.phase == .rerouting {
            pill("경로를 다시 찾는 중…", color: .orange)
        } else if location.headingAccuracy > 25 {
            pill("방향이 부정확해요. 휴대폰을 8자로 흔들어 보정해 주세요.", color: .orange)
        } else if let acc = location.location?.horizontalAccuracy, acc > 30 {
            pill("GPS 신호가 약해요 (오차 약 \(Int(acc))m). 화살표가 어긋날 수 있어요.", color: .orange)
        }
    }

    /// 2D 화살표: AR 화면이 어긋나도 방향은 나침반 기준으로 알려준다
    @ViewBuilder private var directionArrow: some View {
        if let here = location.location?.coordinate,
           let target = engine.lookAheadCoordinate,
           let heading = location.heading {
            let angle = GeoMath.signedAngle(from: heading, to: GeoMath.bearing(from: here, to: target))
            Image(systemName: "location.north.fill")
                .font(.system(size: 54))
                .foregroundStyle(.white, .teal)
                .shadow(radius: 4)
                .rotationEffect(.degrees(angle))
                .animation(.easeOut(duration: 0.25), value: angle)
                .accessibilityLabel(directionDescription(angle))
        }
    }

    private var bottomBar: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(destination.name).font(.headline).lineLimit(1)
                Text("\(Format.distance(engine.remainingDistance)) · \(Format.duration(engine.remainingTime))")
                    .font(.subheadline)
                if let route = engine.route {
                    Text("경로: \(route.providerName)").font(.caption).foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    Button(role: .destructive) { dismiss() } label: {
                        Label("종료", systemImage: "xmark")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)

                    if ARNavigationView.isSupported {
                        Button { resetToken += 1 } label: {
                            Label("재보정", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
            if ARNavigationView.isSupported {
                routeMap(interactive: false)
                    .frame(width: mapExpanded ? 220 : 120, height: mapExpanded ? 260 : 120)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .onTapGesture { withAnimation { mapExpanded.toggle() } }
                    .accessibilityLabel("미니맵, 탭하면 크게 보기")
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    private func routeMap(interactive: Bool) -> some View {
        Map(initialPosition: .userLocation(followsHeading: true, fallback: .automatic),
            interactionModes: interactive ? .all : []) {
            UserAnnotation()
            if let route = engine.route {
                MapPolyline(coordinates: route.coordinates)
                    .stroke(.teal, lineWidth: 6)
            }
            Marker(destination.name, coordinate: destination.coordinate).tint(.red)
        }
        .mapControls {
            if interactive { MapUserLocationButton() }
        }
    }

    @ViewBuilder private var phaseOverlay: some View {
        switch engine.phase {
        case .loading:
            overlayCard {
                ProgressView()
                Text(location.location == nil ? "현재 위치를 찾는 중…" : "도보 경로를 찾는 중…")
            }
        case .failed(let message):
            overlayCard {
                Image(systemName: "exclamationmark.triangle.fill").font(.largeTitle).foregroundStyle(.orange)
                Text(message).multilineTextAlignment(.center)
                HStack {
                    Button("닫기") { dismiss() }.buttonStyle(.bordered)
                    Button("다시 시도") {
                        if let loc = location.location { engine.requestRoute(from: loc) }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        case .arrived:
            overlayCard {
                Image(systemName: "flag.checkered").font(.system(size: 48))
                Text("도착했어요!").font(.title2.bold())
                Text(destination.name).foregroundStyle(.secondary)
                Button("안내 종료") { dismiss() }.buttonStyle(.borderedProminent)
            }
        case .navigating, .rerouting:
            EmptyView()
        }
    }

    private func overlayCard<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 14, content: content)
            .padding(24)
            .frame(maxWidth: 320)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
    }

    private func pill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(color.opacity(0.85), in: Capsule())
    }

    // MARK: - 동작

    private func start() {
        UIApplication.shared.isIdleTimerDisabled = true
        engine.routeSource = RouteSource(rawValue: routeSourceRaw) ?? .automatic
        speech.isEnabled = voiceEnabled
        let speech = self.speech
        engine.onAnnounce = { text in speech.say(text) }
        location.start()
        if let loc = location.location {
            routeRequested = true
            engine.requestRoute(from: loc)
        }
    }

    private func stop() {
        UIApplication.shared.isIdleTimerDisabled = false
        engine.cancel()
        speech.stop()
    }

    private func turnSymbol(for instruction: String?) -> String {
        guard let text = instruction else { return "arrow.up" }
        if text.contains("유턴") { return "arrow.uturn.down" }
        if text.contains("횡단보도") { return "figure.walk" }
        if text.contains("왼쪽") || text.contains("좌회전") || text.localizedCaseInsensitiveContains("left") {
            return text.contains("8시") || text.contains("7시") ? "arrow.down.left" : "arrow.turn.up.left"
        }
        if text.contains("오른쪽") || text.contains("우회전") || text.localizedCaseInsensitiveContains("right") {
            return text.contains("4시") || text.contains("5시") ? "arrow.down.right" : "arrow.turn.up.right"
        }
        if text.contains("도착") || text.localizedCaseInsensitiveContains("arrive") { return "flag.checkered" }
        return "arrow.up"
    }

    private func directionDescription(_ angle: Double) -> String {
        switch angle {
        case -20...20: return "앞쪽으로 가세요"
        case 20...150: return "오른쪽으로 도세요"
        case -150 ... -20: return "왼쪽으로 도세요"
        default: return "뒤로 도세요"
        }
    }
}
