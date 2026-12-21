import MapKit
import SwiftUI

/// 첫 화면: 지도에서 목적지를 검색하거나 탭해서 고른다.
struct HomeView: View {
    @Environment(LocationService.self) private var location
    @AppStorage(AppSettings.safetyAcceptedKey) private var safetyAccepted = false

    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var selected: Place?
    @State private var searchError: String?
    @State private var showSettings = false
    @State private var showSafety = false
    @State private var navigatingTo: Place?

    var body: some View {
        NavigationStack {
            MapReader { proxy in
                Map(position: $position) {
                    UserAnnotation()
                    ForEach(results) { place in
                        Marker(place.name, coordinate: place.coordinate)
                            .tint(place == selected ? .red : .blue)
                    }
                    if let selected, !results.contains(selected) {
                        Marker(selected.name, coordinate: selected.coordinate).tint(.red)
                    }
                }
                .mapControls {
                    MapUserLocationButton()
                    MapCompass()
                    MapScaleView()
                }
                .onTapGesture { point in
                    if let coordinate = proxy.convert(point, from: .local) {
                        selected = Place(name: "지도에서 고른 위치", coordinate: coordinate)
                    }
                }
            }
            .navigationTitle("AR 길안내")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "목적지 검색 (예: 서울역, 근처 카페)")
            .searchSuggestions {
                ForEach(results) { place in
                    Button {
                        select(place)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(place.name)
                            if let address = place.address {
                                Text(address).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .onSubmit(of: .search) { Task { await search() } }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("설정")
                }
            }
            .safeAreaInset(edge: .bottom) {
                bottomCard
            }
            .overlay(alignment: .top) {
                if location.isDenied {
                    banner("위치 권한이 꺼져 있어요. 설정 앱에서 위치 접근을 허용해 주세요.")
                } else if let searchError {
                    banner(searchError)
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showSafety) {
                SafetyNoticeView {
                    safetyAccepted = true
                    showSafety = false
                    navigatingTo = selected
                }
                .presentationDetents([.medium, .large])
            }
            .fullScreenCover(item: $navigatingTo) { place in
                NavigationScreen(destination: place)
            }
        }
    }

    @ViewBuilder private var bottomCard: some View {
        if let selected {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(selected.name).font(.headline)
                        if let address = selected.address {
                            Text(address).font(.subheadline).foregroundStyle(.secondary)
                        }
                        if let here = location.location {
                            Text("직선 거리 \(Format.distance(GeoMath.distance(here.coordinate, selected.coordinate)))")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button {
                        self.selected = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("선택 취소")
                }
                Button {
                    if safetyAccepted { navigatingTo = selected } else { showSafety = true }
                } label: {
                    Label("AR 길안내 시작", systemImage: "arkit")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .disabled(location.location == nil)
            }
            .padding()
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
    }

    private func banner(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(.yellow.opacity(0.9))
    }

    private func select(_ place: Place) {
        selected = place
        position = .region(MKCoordinateRegion(center: place.coordinate,
                                              latitudinalMeters: 600, longitudinalMeters: 600))
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        searchError = nil

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.resultTypes = [.pointOfInterest, .address]
        if let here = location.location {
            // 도보 앱이므로 현재 위치 주변을 우선 검색
            request.region = MKCoordinateRegion(center: here.coordinate,
                                                latitudinalMeters: 5000, longitudinalMeters: 5000)
        }
        do {
            let response = try await MKLocalSearch(request: request).start()
            results = response.mapItems.prefix(15).map { item in
                Place(name: item.name ?? text,
                      address: item.placemark.title,
                      coordinate: item.placemark.coordinate)
            }
            if let first = results.first { select(first) }
            if results.isEmpty { searchError = "검색 결과가 없어요." }
        } catch {
            results = []
            searchError = "검색 결과가 없어요."
        }
    }
}
