import CoreLocation
import Observation

/// 현재 위치를 경로에 맞춰 진행 상황(남은 거리, 다음 안내, 경로 이탈, 도착)을 계산한다.
@Observable
final class NavigationEngine {
    enum Phase: Equatable {
        case loading
        case navigating
        case rerouting
        case arrived
        case failed(String)
    }

    private(set) var phase: Phase = .loading
    private(set) var route: WalkingRoute?
    private(set) var progress: Double = 0           // 출발점부터 지나온 경로 거리
    private(set) var distanceFromRoute: Double = 0
    private(set) var nextStep: RouteStep?
    private(set) var distanceToNextStep: Double = 0
    private(set) var lastLocation: CLLocation?

    let destination: CLLocationCoordinate2D
    let destinationName: String
    var routeSource: RouteSource = .automatic

    /// 이만큼 경로에서 벗어난 상태가 이어지면 경로를 다시 찾는다
    static let offRouteThreshold = 30.0
    static let arrivalRadius = 12.0

    @ObservationIgnored var onAnnounce: ((String) -> Void)?
    @ObservationIgnored private var segment = 0
    @ObservationIgnored private var offRouteCount = 0
    @ObservationIgnored private var announced: Set<String> = []
    @ObservationIgnored private var lastRerouteAt: Date = .distantPast
    @ObservationIgnored private var routingTask: Task<Void, Never>?

    init(destination: CLLocationCoordinate2D, destinationName: String) {
        self.destination = destination
        self.destinationName = destinationName
    }

    var remainingDistance: Double {
        guard let route else { return 0 }
        return max(0, route.totalDistance - progress)
    }

    var remainingTime: TimeInterval {
        guard let route, route.totalDistance > 0 else { return 0 }
        return route.expectedTime * remainingDistance / route.totalDistance
    }

    /// 지금 위치 앞쪽으로 경로를 따라 spacing(m) 간격으로 찍은 점들 (AR 화살표 위치)
    func pathAhead(length: Double = 60, spacing: Double = 3) -> [CLLocationCoordinate2D] {
        guard let route else { return [] }
        var points: [CLLocationCoordinate2D] = []
        var d = progress + spacing
        let end = min(route.totalDistance, progress + length)
        while d <= end {
            if let c = route.coordinate(atDistance: d) { points.append(c) }
            d += spacing
        }
        return points
    }

    /// 화면 화살표가 가리킬 지점: 경로를 따라 20m 앞 (목적지가 더 가까우면 목적지)
    var lookAheadCoordinate: CLLocationCoordinate2D? {
        guard let route else { return nil }
        return route.coordinate(atDistance: min(route.totalDistance, progress + 20))
    }

    // MARK: - 경로 요청

    func requestRoute(from location: CLLocation, isReroute: Bool = false) {
        routingTask?.cancel()
        phase = isReroute ? .rerouting : .loading
        if isReroute { lastRerouteAt = Date() }
        let start = location.coordinate
        let source = routeSource
        routingTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let provider = try RouteService.provider(for: source)
                let newRoute = try await provider.route(from: start, to: self.destination, destinationName: self.destinationName)
                guard !Task.isCancelled else { return }
                self.apply(newRoute, isReroute: isReroute)
                self.update(location: location)
            } catch {
                guard !Task.isCancelled else { return }
                if isReroute, self.route != nil {
                    // 재탐색 실패 시 기존 경로로 계속 안내
                    self.phase = .navigating
                } else {
                    self.phase = .failed(error.localizedDescription)
                }
            }
        }
    }

    private func apply(_ newRoute: WalkingRoute, isReroute: Bool) {
        route = newRoute
        segment = 0
        progress = 0
        offRouteCount = 0
        announced = []
        phase = .navigating
        onAnnounce?(isReroute
                    ? "경로를 다시 찾았어요. 목적지까지 \(Format.distance(newRoute.totalDistance))입니다."
                    : "안내를 시작합니다. 목적지까지 \(Format.distance(newRoute.totalDistance)), 약 \(Format.duration(newRoute.expectedTime)) 걸려요. 주변을 잘 살피며 걸어 주세요.")
    }

    // MARK: - 위치 갱신

    func update(location: CLLocation) {
        lastLocation = location
        guard let route, phase == .navigating || phase == .rerouting else { return }

        // 바로 이전 구간부터 찾아서 경로가 겹치는 곳에서 뒤로 튀지 않게 한다
        let found = route.locate(location.coordinate, searchFrom: max(0, segment - 1))
        segment = found.segment
        distanceFromRoute = found.offRoute
        // GPS가 흔들려도 진행 거리가 크게 뒤로 가지 않게
        progress = max(found.along, progress - 5)

        let toDestination = GeoMath.distance(location.coordinate, route.destination ?? destination)
        if toDestination <= Self.arrivalRadius || route.totalDistance - progress <= 5 {
            phase = .arrived
            nextStep = nil
            onAnnounce?("목적지에 도착했어요. 안내를 종료합니다.")
            return
        }

        nextStep = route.steps.first { $0.distanceAlongRoute > progress + 3 }
        if let nextStep {
            distanceToNextStep = nextStep.distanceAlongRoute - progress
            announceIfNeeded(nextStep, distance: distanceToNextStep)
        } else {
            distanceToNextStep = route.totalDistance - progress
        }

        // 정확도가 나쁜 위치로는 이탈 판정을 하지 않는다
        let reliable = location.horizontalAccuracy > 0 && location.horizontalAccuracy < Self.offRouteThreshold
        if reliable && found.offRoute > Self.offRouteThreshold {
            offRouteCount += 1
        } else {
            offRouteCount = 0
        }
        if offRouteCount >= 3, phase == .navigating, Date().timeIntervalSince(lastRerouteAt) > 15 {
            offRouteCount = 0
            onAnnounce?("경로를 벗어났어요. 다시 찾을게요.")
            requestRoute(from: location, isReroute: true)
        }
    }

    private func announceIfNeeded(_ step: RouteStep, distance: Double) {
        let near = "\(step.id)-near"
        let far = "\(step.id)-far"
        if distance <= 15, !announced.contains(near) {
            announced.insert(near)
            announced.insert(far)
            onAnnounce?(step.instruction)
        } else if distance <= 60, distance > 25, !announced.contains(far) {
            announced.insert(far)
            onAnnounce?("\(Format.distance(distance)) 앞, \(step.instruction)")
        }
    }

    func cancel() {
        routingTask?.cancel()
    }
}
