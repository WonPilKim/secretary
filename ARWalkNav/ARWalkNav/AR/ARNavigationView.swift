import ARKit
import CoreLocation
import RealityKit
import SwiftUI

/// 카메라 화면 위에 경로 화살표와 목적지 표시를 띄운다.
///
/// 원리: ARKit을 `.gravityAndHeading`으로 돌리면 AR 좌표계의 -Z가 진북, +X가 동쪽이 된다.
/// 그러면 GPS 좌표 차이(동·북 m)를 그대로 AR 좌표로 옮길 수 있다.
/// GPS는 수 m씩 흔들리므로 "AR 원점이 지도상 어디인가"를 저역 필터로 천천히 맞춘다.
struct ARNavigationView: UIViewRepresentable {
    var userLocation: CLLocation?
    var pathAhead: [CLLocationCoordinate2D]
    var destination: CLLocationCoordinate2D?
    /// 값이 바뀌면 AR 세션을 다시 시작한다 (방향 재보정)
    var resetToken: Int

    static var isSupported: Bool { ARWorldTrackingConfiguration.isSupported }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ARView {
        let arView = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
        arView.renderOptions.insert(.disableMotionBlur)
        arView.environment.sceneUnderstanding.options = []
        context.coordinator.attach(to: arView)

        let coaching = ARCoachingOverlayView()
        coaching.session = arView.session
        coaching.goal = .tracking
        coaching.activatesAutomatically = true
        coaching.translatesAutoresizingMaskIntoConstraints = false
        arView.addSubview(coaching)
        NSLayoutConstraint.activate([
            coaching.topAnchor.constraint(equalTo: arView.topAnchor),
            coaching.bottomAnchor.constraint(equalTo: arView.bottomAnchor),
            coaching.leadingAnchor.constraint(equalTo: arView.leadingAnchor),
            coaching.trailingAnchor.constraint(equalTo: arView.trailingAnchor),
        ])
        context.coordinator.startSession()
        return arView
    }

    func updateUIView(_ uiView: ARView, context: Context) {
        let coordinator = context.coordinator
        if coordinator.resetToken != resetToken {
            coordinator.resetToken = resetToken
            coordinator.startSession(reset: true)
        }
        coordinator.update(userLocation: userLocation, pathAhead: pathAhead, destination: destination)
    }

    static func dismantleUIView(_ uiView: ARView, coordinator: Coordinator) {
        uiView.session.pause()
    }

    // MARK: - Coordinator

    final class Coordinator {
        var resetToken = 0

        private weak var arView: ARView?
        private let root = AnchorEntity(world: .zero)
        private var chevrons: [Entity] = []
        private let destinationMarker = ARMarkers.destinationPin()

        /// 기준 GPS 좌표. 모든 지점을 이 좌표 기준 동·북 거리로 바꾼다.
        private var referenceCoordinate: CLLocationCoordinate2D?
        /// 기준 GPS 좌표가 AR 좌표계에서 놓이는 위치 (x, z)와 바닥 높이
        private var worldOrigin: SIMD2<Float>?
        private var floorY: Float?
        private var lastLocationTimestamp: Date?

        static let maxChevrons = 20

        func attach(to arView: ARView) {
            self.arView = arView
            for _ in 0..<Self.maxChevrons {
                let c = ARMarkers.chevron()
                c.isEnabled = false
                chevrons.append(c)
                root.addChild(c)
            }
            destinationMarker.isEnabled = false
            root.addChild(destinationMarker)
            arView.scene.addAnchor(root)
        }

        func startSession(reset: Bool = false) {
            guard let arView, ARWorldTrackingConfiguration.isSupported else { return }
            let config = ARWorldTrackingConfiguration()
            config.worldAlignment = .gravityAndHeading
            config.planeDetection = [.horizontal]
            var options: ARSession.RunOptions = []
            if reset {
                options = [.resetTracking, .removeExistingAnchors]
                referenceCoordinate = nil
                worldOrigin = nil
                floorY = nil
                lastLocationTimestamp = nil
            }
            arView.session.run(config, options: options)
        }

        func update(userLocation: CLLocation?, pathAhead: [CLLocationCoordinate2D], destination: CLLocationCoordinate2D?) {
            guard let arView, let userLocation,
                  let frame = arView.session.currentFrame,
                  case .normal = frame.camera.trackingState else { return }
            // 같은 GPS 값으로 여러 번 다시 계산하지 않는다 (나침반 갱신 때마다 불린다)
            guard userLocation.timestamp != lastLocationTimestamp else { return }
            lastLocationTimestamp = userLocation.timestamp

            let cam = frame.camera.transform.columns.3
            calibrate(user: userLocation, cameraXZ: SIMD2(cam.x, cam.z), cameraY: cam.y)
            guard let ref = referenceCoordinate, let origin = worldOrigin, let floor = floorY else { return }

            func worldPosition(_ c: CLLocationCoordinate2D) -> SIMD3<Float> {
                let o = GeoMath.enuOffset(from: ref, to: c)
                return SIMD3(origin.x + Float(o.east), floor, origin.y - Float(o.north))
            }

            // 경로 화살표: 바닥에 3m 간격, 다음 점을 향하도록 회전
            let positions = pathAhead.prefix(Self.maxChevrons + 1).map(worldPosition)
            for (i, chevron) in chevrons.enumerated() {
                guard i + 1 < positions.count else {
                    chevron.isEnabled = false
                    continue
                }
                let here = positions[i]
                let next = positions[i + 1]
                let dx = next.x - here.x
                let dz = next.z - here.z
                chevron.position = here
                chevron.orientation = simd_quatf(angle: atan2(-dx, -dz), axis: [0, 1, 0])
                chevron.isEnabled = true
            }

            // 목적지 핀: 멀면 같은 방향 40m 지점에 띄워 방향만 알려준다
            if let destination {
                let camXZ = SIMD2<Float>(cam.x, cam.z)
                var p = worldPosition(destination)
                let toDest = SIMD2<Float>(p.x, p.z) - camXZ
                let dist = simd_length(toDest)
                if dist > 40 {
                    let clamped = camXZ + toDest / dist * 40
                    p = SIMD3(clamped.x, floor, clamped.y)
                }
                destinationMarker.position = p
                destinationMarker.isEnabled = true
            } else {
                destinationMarker.isEnabled = false
            }
        }

        /// 지금 GPS 위치와 카메라 위치를 이용해 AR 원점의 지도상 위치를 보정한다.
        private func calibrate(user: CLLocation, cameraXZ: SIMD2<Float>, cameraY: Float) {
            if referenceCoordinate == nil { referenceCoordinate = user.coordinate }
            guard let ref = referenceCoordinate else { return }
            let o = GeoMath.enuOffset(from: ref, to: user.coordinate)
            // 카메라 위치 = 원점 + (동, -북) 이므로 원점 = 카메라 - (동, -북)
            let measured = cameraXZ - SIMD2(Float(o.east), -Float(o.north))

            // 휴대폰을 들고 있는 높이를 약 1.4m로 본다
            let measuredFloor = cameraY - 1.4

            if let current = worldOrigin {
                // GPS 정확도가 좋을수록 많이 반영 (5m → 0.3, 30m 이상 → 0.05)
                let acc = Float(min(max(user.horizontalAccuracy, 5), 30))
                let weight: Float = 0.3 - (acc - 5) / 25 * 0.25
                worldOrigin = current + (measured - current) * weight
                floorY = (floorY ?? measuredFloor) * 0.9 + measuredFloor * 0.1
            } else {
                worldOrigin = measured
                floorY = measuredFloor
            }
        }
    }
}

// MARK: - 3D 모양

enum ARMarkers {
    /// 바닥에 눕힌 "^" 모양 화살표. 로컬 -Z 방향을 가리킨다.
    static func chevron() -> Entity {
        let material = UnlitMaterial(color: UIColor(red: 0.0, green: 0.78, blue: 0.85, alpha: 1))
        let arm = MeshResource.generateBox(size: [0.45, 0.02, 0.09], cornerRadius: 0.01)
        let left = ModelEntity(mesh: arm, materials: [material])
        left.position = [-0.16, 0, 0]
        left.orientation = simd_quatf(angle: .pi / 4, axis: [0, 1, 0])
        let right = ModelEntity(mesh: arm, materials: [material])
        right.position = [0.16, 0, 0]
        right.orientation = simd_quatf(angle: -.pi / 4, axis: [0, 1, 0])

        let chevron = Entity()
        chevron.addChild(left)
        chevron.addChild(right)
        return chevron
    }

    /// 목적지 표시: 세로 기둥 + 빨간 공
    static func destinationPin() -> Entity {
        let pin = Entity()
        let poleMaterial = UnlitMaterial(color: .white)
        let pole = ModelEntity(mesh: .generateBox(size: [0.06, 2.2, 0.06]), materials: [poleMaterial])
        pole.position = [0, 1.1, 0]
        let ball = ModelEntity(mesh: .generateSphere(radius: 0.4), materials: [UnlitMaterial(color: .systemRed)])
        ball.position = [0, 2.5, 0]
        pin.addChild(pole)
        pin.addChild(ball)
        return pin
    }
}
