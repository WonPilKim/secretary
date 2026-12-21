import CoreLocation

/// 도보 내비게이션에 필요한 좌표 계산 모음.
/// 수백 m 범위에서는 지구를 평면으로 근사해도 오차가 수 cm 수준이라 충분히 정확하다.
enum GeoMath {
    static let earthRadius = 6_371_000.0

    static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    /// a에서 b를 바라보는 방위각. 진북 0°, 시계 방향, 0..<360
    static func bearing(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude.radians
        let lat2 = b.latitude.radians
        let dLon = (b.longitude - a.longitude).radians
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return normalizeDegrees(atan2(y, x).degrees)
    }

    /// a를 원점으로 할 때 b의 동쪽·북쪽 거리(m)
    static func enuOffset(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> (east: Double, north: Double) {
        let north = (b.latitude - a.latitude).radians * earthRadius
        let east = (b.longitude - a.longitude).radians * earthRadius * cos(a.latitude.radians)
        return (east, north)
    }

    /// 점 p를 선분 ab 위에 수직으로 내린 결과. t는 a(0)~b(1) 사이 위치, distance는 p와 선분 사이 거리(m)
    static func project(_ p: CLLocationCoordinate2D,
                        ontoSegment a: CLLocationCoordinate2D,
                        _ b: CLLocationCoordinate2D) -> (t: Double, distance: Double) {
        let ab = enuOffset(from: a, to: b)
        let ap = enuOffset(from: a, to: p)
        let len2 = ab.east * ab.east + ab.north * ab.north
        var t = 0.0
        if len2 > 0 {
            t = (ap.east * ab.east + ap.north * ab.north) / len2
            t = min(max(t, 0), 1)
        }
        let dx = ap.east - t * ab.east
        let dy = ap.north - t * ab.north
        return (t, (dx * dx + dy * dy).squareRoot())
    }

    static func interpolate(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D, t: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: a.latitude + (b.latitude - a.latitude) * t,
                               longitude: a.longitude + (b.longitude - a.longitude) * t)
    }

    static func normalizeDegrees(_ d: Double) -> Double {
        let r = d.truncatingRemainder(dividingBy: 360)
        return r < 0 ? r + 360 : r
    }

    /// -180..<180 범위로 맞춘 각도 차이 (목표 - 현재)
    static func signedAngle(from current: Double, to target: Double) -> Double {
        var d = normalizeDegrees(target - current)
        if d >= 180 { d -= 360 }
        return d
    }
}

extension Double {
    var radians: Double { self * .pi / 180 }
    var degrees: Double { self * 180 / .pi }
}

enum Format {
    static func distance(_ meters: Double) -> String {
        if meters >= 1000 {
            return String(format: "%.1fkm", meters / 1000)
        }
        if meters >= 100 {
            return "\(Int((meters / 10).rounded()) * 10)m"
        }
        return "\(max(0, Int(meters.rounded())))m"
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        if minutes >= 60 {
            return "\(minutes / 60)시간 \(minutes % 60)분"
        }
        return "\(minutes)분"
    }
}
