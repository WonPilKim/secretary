import CoreLocation
import MapKit

protocol RouteProvider {
    func route(from start: CLLocationCoordinate2D,
               to end: CLLocationCoordinate2D,
               destinationName: String) async throws -> WalkingRoute
}

enum RouteSource: String, CaseIterable, Identifiable {
    case automatic, appleMaps, tmap
    var id: String { rawValue }
    var label: String {
        switch self {
        case .automatic: return "자동 (TMAP 키가 있으면 TMAP)"
        case .appleMaps: return "Apple 지도"
        case .tmap: return "TMAP"
        }
    }
}

enum RouteService {
    static func provider(for source: RouteSource) throws -> RouteProvider {
        let key = KeychainStore.tmapAppKey
        switch source {
        case .appleMaps:
            return MapKitRouteProvider()
        case .tmap:
            guard let key, !key.isEmpty else { throw RouteError.missingTmapKey }
            return TmapRouteProvider(appKey: key)
        case .automatic:
            if let key, !key.isEmpty { return TmapRouteProvider(appKey: key) }
            return MapKitRouteProvider()
        }
    }
}

// MARK: - Apple 지도

struct MapKitRouteProvider: RouteProvider {
    func route(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D, destinationName: String) async throws -> WalkingRoute {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: start))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: end))
        request.transportType = .walking

        let response = try await MKDirections(request: request).calculate()
        guard let route = response.routes.first else { throw RouteError.noRoute }

        let coords = route.polyline.coordinateArray
        let steps = route.steps.compactMap { step -> RouteStep? in
            guard let first = step.polyline.coordinateArray.first else { return nil }
            return RouteStep(coordinate: first, instruction: step.instructions)
        }
        return WalkingRoute(coordinates: coords, steps: steps, expectedTime: route.expectedTravelTime, providerName: "Apple 지도")
    }
}

extension MKPolyline {
    var coordinateArray: [CLLocationCoordinate2D] {
        var coords = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: pointCount)
        getCoordinates(&coords, range: NSRange(location: 0, length: pointCount))
        return coords
    }
}

// MARK: - TMAP 보행자 경로 (SK open API)
// 문서: https://skopenapi.readme.io/reference/보행자-경로안내

struct TmapRouteProvider: RouteProvider {
    let appKey: String

    func route(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D, destinationName: String) async throws -> WalkingRoute {
        var request = URLRequest(url: URL(string: "https://apis.openapi.sk.com/tmap/routes/pedestrian?version=1")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(appKey, forHTTPHeaderField: "appKey")

        func encoded(_ s: String) -> String {
            s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s
        }
        let body: [String: Any] = [
            "startX": start.longitude, "startY": start.latitude,
            "endX": end.longitude, "endY": end.latitude,
            "startName": encoded("현재 위치"),
            "endName": encoded(destinationName.isEmpty ? "목적지" : destinationName),
            "reqCoordType": "WGS84GEO",
            "resCoordType": "WGS84GEO",
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw RouteError.server(TmapRouteProvider.errorMessage(from: data, status: http.statusCode))
        }
        return try TmapRouteProvider.parse(data)
    }

    /// 응답은 GeoJSON FeatureCollection. Point = 안내 지점, LineString = 경로선
    static func parse(_ data: Data) throws -> WalkingRoute {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let features = root["features"] as? [[String: Any]] else {
            throw RouteError.noRoute
        }

        var coords: [CLLocationCoordinate2D] = []
        var steps: [RouteStep] = []
        var totalTime: TimeInterval = 0

        for feature in features {
            guard let geometry = feature["geometry"] as? [String: Any],
                  let type = geometry["type"] as? String else { continue }
            let props = feature["properties"] as? [String: Any] ?? [:]

            if let t = props["totalTime"] as? Double { totalTime = t }
            else if let t = props["totalTime"] as? Int { totalTime = TimeInterval(t) }

            switch type {
            case "Point":
                guard let p = geometry["coordinates"] as? [Double], p.count >= 2 else { continue }
                let c = CLLocationCoordinate2D(latitude: p[1], longitude: p[0])
                let text = (props["description"] as? String) ?? ""
                // 출발지(SP)는 안내할 필요가 없다
                if (props["pointType"] as? String) != "SP" {
                    steps.append(RouteStep(coordinate: c, instruction: text))
                }
                if coords.isEmpty { coords.append(c) }
            case "LineString":
                guard let line = geometry["coordinates"] as? [[Double]] else { continue }
                for p in line where p.count >= 2 {
                    coords.append(CLLocationCoordinate2D(latitude: p[1], longitude: p[0]))
                }
            default:
                continue
            }
        }

        guard coords.count >= 2 else { throw RouteError.noRoute }
        return WalkingRoute(coordinates: coords, steps: steps, expectedTime: totalTime, providerName: "TMAP")
    }

    static func errorMessage(from data: Data, status: Int) -> String {
        if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let error = root["error"] as? [String: Any],
           let message = error["message"] as? String {
            return "TMAP 오류: \(message)"
        }
        switch status {
        case 401, 403: return "TMAP 앱 키가 올바르지 않거나 보행자 경로 API 사용 신청이 안 되어 있어요."
        case 429: return "TMAP 하루 호출 한도를 넘었어요."
        default: return "TMAP 서버 오류 (\(status))"
        }
    }
}
