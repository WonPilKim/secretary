import CoreLocation
import SwiftUI

@main
struct ARWalkNavApp: App {
    @State private var location = LocationService()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(location)
                .onAppear { location.start() }
        }
    }
}

/// 목적지 후보 (검색 결과 또는 지도에서 고른 지점)
struct Place: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let address: String?
    let latitude: Double
    let longitude: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    init(name: String, address: String? = nil, coordinate: CLLocationCoordinate2D) {
        self.name = name
        self.address = address
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
    }
}

enum AppSettings {
    static let routeSourceKey = "routeSource"
    static let voiceEnabledKey = "voiceEnabled"
    static let safetyAcceptedKey = "safetyAccepted"
}
