import CoreLocation

/// 경로 위에서 안내 문구를 말해야 하는 지점 (교차로, 횡단보도 등)
struct RouteStep: Identifiable {
    let id = UUID()
    let coordinate: CLLocationCoordinate2D
    let instruction: String
    /// 출발점에서 경로를 따라 이 지점까지 거리(m). WalkingRoute가 계산해 채운다.
    var distanceAlongRoute: Double = 0
}

struct WalkingRoute {
    let coordinates: [CLLocationCoordinate2D]
    private(set) var steps: [RouteStep]
    let expectedTime: TimeInterval
    let providerName: String
    /// cumulative[i] = 출발점에서 coordinates[i]까지 경로 거리
    let cumulative: [Double]

    var totalDistance: Double { cumulative.last ?? 0 }
    var destination: CLLocationCoordinate2D? { coordinates.last }

    init(coordinates: [CLLocationCoordinate2D], steps: [RouteStep], expectedTime: TimeInterval, providerName: String) {
        // 같은 좌표가 연속으로 오면 선분 길이가 0이 되어 계산이 흔들리므로 제거
        var cleaned: [CLLocationCoordinate2D] = []
        for c in coordinates where CLLocationCoordinate2DIsValid(c) {
            if let last = cleaned.last, GeoMath.distance(last, c) < 0.5 { continue }
            cleaned.append(c)
        }
        self.coordinates = cleaned

        var cum: [Double] = []
        var total = 0.0
        for i in cleaned.indices {
            if i > 0 { total += GeoMath.distance(cleaned[i - 1], cleaned[i]) }
            cum.append(total)
        }
        self.cumulative = cum
        self.expectedTime = expectedTime > 0 ? expectedTime : total / 1.2   // 평균 보행 속도 약 1.2m/s
        self.providerName = providerName

        var placed: [RouteStep] = []
        for var step in steps where !step.instruction.trimmingCharacters(in: .whitespaces).isEmpty {
            step.distanceAlongRoute = WalkingRoute.along(step.coordinate, coordinates: cleaned, cumulative: cum)
            placed.append(step)
        }
        self.steps = placed.sorted { $0.distanceAlongRoute < $1.distanceAlongRoute }
    }

    /// 경로를 따라 distance(m) 지점의 좌표
    func coordinate(atDistance distance: Double) -> CLLocationCoordinate2D? {
        guard let first = coordinates.first else { return nil }
        if distance <= 0 { return first }
        guard distance < totalDistance else { return coordinates.last }
        // cumulative는 오름차순이라 이분 탐색
        var lo = 0, hi = cumulative.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if cumulative[mid] <= distance { lo = mid } else { hi = mid }
        }
        let segLen = cumulative[hi] - cumulative[lo]
        let t = segLen > 0 ? (distance - cumulative[lo]) / segLen : 0
        return GeoMath.interpolate(coordinates[lo], coordinates[hi], t: t)
    }

    /// 점 p를 경로에 투영했을 때 출발점부터의 거리와 경로까지의 수직 거리
    /// searchFrom 이전 구간은 건너뛰어, 경로가 겹치는 곳에서 뒤로 튀지 않게 한다.
    func locate(_ p: CLLocationCoordinate2D, searchFrom startSegment: Int = 0) -> (along: Double, offRoute: Double, segment: Int) {
        guard coordinates.count >= 2 else { return (0, coordinates.first.map { GeoMath.distance($0, p) } ?? 0, 0) }
        var best = (along: 0.0, offRoute: Double.greatestFiniteMagnitude, segment: 0)
        let start = min(max(0, startSegment), coordinates.count - 2)
        for i in start..<(coordinates.count - 1) {
            let r = GeoMath.project(p, ontoSegment: coordinates[i], coordinates[i + 1])
            if r.distance < best.offRoute {
                let along = cumulative[i] + (cumulative[i + 1] - cumulative[i]) * r.t
                best = (along, r.distance, i)
            }
        }
        return best
    }

    private static func along(_ p: CLLocationCoordinate2D, coordinates: [CLLocationCoordinate2D], cumulative: [Double]) -> Double {
        guard coordinates.count >= 2 else { return 0 }
        var bestDist = Double.greatestFiniteMagnitude
        var bestAlong = 0.0
        for i in 0..<(coordinates.count - 1) {
            let r = GeoMath.project(p, ontoSegment: coordinates[i], coordinates[i + 1])
            if r.distance < bestDist {
                bestDist = r.distance
                bestAlong = cumulative[i] + (cumulative[i + 1] - cumulative[i]) * r.t
            }
        }
        return bestAlong
    }
}

enum RouteError: LocalizedError {
    case noRoute
    case missingTmapKey
    case server(String)

    var errorDescription: String? {
        switch self {
        case .noRoute: return "도보 경로를 찾지 못했어요."
        case .missingTmapKey: return "설정에서 TMAP 앱 키를 입력해 주세요."
        case .server(let message): return message
        }
    }
}
