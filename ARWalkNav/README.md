# AR 길안내 (ARWalkNav)

카메라 화면 위에 화살표를 띄워 길을 알려주는 **실외 도보 AR 내비게이션** iOS 앱입니다.
SwiftUI + ARKit + RealityKit, iOS 17 이상, iPhone 전용입니다.

## 기능

| 화면 | 내용 |
|---|---|
| 지도 (첫 화면) | 목적지 검색(Apple 지도 장소 검색), 지도를 탭해서 위치 고르기, 직선 거리 표시 |
| AR 길안내 | 바닥에 3m 간격 경로 화살표, 목적지 빨간 핀, 다음 안내(회전·횡단보도)와 남은 거리, 나침반 기준 2D 방향 화살표, 미니맵(탭하면 확대) |
| 음성 안내 | 시작, 회전 60m 전과 15m 전, 경로 이탈, 도착을 한국어로 안내 |
| 경로 이탈 | 30m 넘게 벗어난 상태가 3번 이어지면 자동으로 경로 재탐색 |
| 안전 | 처음 시작할 때 안전 안내, 빠르게 이동하면(시속 약 14km 이상) 경고, GPS·나침반이 부정확하면 경고 |
| 설정 | 경로 제공(자동 / Apple 지도 / TMAP), TMAP 앱 키(키체인 저장), 음성 안내 켜기/끄기 |

AR을 지원하지 않는 기기나 시뮬레이터에서는 AR 대신 지도로 안내합니다.

## 실행

1. Mac에서 **Xcode 16 이상**으로 `ARWalkNav.xcodeproj`를 엽니다.
2. 왼쪽에서 `ARWalkNav` 프로젝트 → `Signing & Capabilities` → **Team**에 본인 Apple ID를 고릅니다.
   - 무료 Apple ID도 됩니다. 이때 Bundle Identifier(`com.example.arwalknav`)를 `com.내이름.arwalknav`처럼 본인만의 값으로 바꿔야 합니다.
3. 아이폰을 연결하고 실행합니다. **AR은 실제 아이폰에서만 동작**합니다(iPhone XS 이후).
   - 처음 설치하면 아이폰 `설정 → 일반 → VPN 및 기기 관리`에서 개발자 앱을 신뢰해야 합니다.
   - 아이폰에서 `설정 → 개인정보 보호 및 보안 → 개발자 모드`를 켜야 할 수 있습니다.
4. 위치·카메라 권한을 허용하고, 밖에서 목적지를 골라 **AR 길안내 시작**을 누릅니다.

## 경로 데이터: Apple 지도 vs TMAP

- 기본값은 **Apple 지도 도보 경로**입니다. 키 없이 바로 동작합니다.
- 국내에서는 **TMAP 보행자 경로**가 더 정확합니다(횡단보도, 육교, 지하도 안내 포함).
  1. [SK open API](https://openapi.sk.com)에 가입하고 앱을 만듭니다.
  2. `TMAP API` 상품 중 **보행자 경로안내**를 사용 신청합니다(일정량 무료).
  3. 앱의 `설정 → TMAP 앱 키`에 키를 넣고 저장합니다. 키는 기기 키체인에만 저장됩니다.
  - 경로 제공이 `자동`이면 TMAP 키가 있을 때 TMAP을, 없으면 Apple 지도를 씁니다.
- 앱 키를 앱에 넣어 배포하면 다른 사람이 키를 꺼내 쓸 수 있습니다. 여러 사람에게 배포하려면 서버를 거쳐 TMAP을 호출하는 구조로 바꾸는 것이 안전합니다.

## AR 화살표가 위치를 잡는 원리

1. ARKit을 `gravityAndHeading` 모드로 실행하면 AR 좌표계의 -Z축이 **진북**, +X축이 **동쪽**이 됩니다.
2. 경로 좌표(위도·경도)를 현재 위치 기준 "동쪽 몇 m, 북쪽 몇 m"로 바꾸면 그대로 AR 좌표가 됩니다.
3. GPS는 도심에서 5~20m씩 흔들리므로, "AR 원점이 지도상 어디인가"를 GPS 정확도에 따라 조금씩만 보정합니다(저역 필터). 그래서 화살표가 갑자기 튀지 않습니다.
4. 바닥 높이는 휴대폰을 약 1.4m 높이로 든다고 보고 정합니다.

### 알려진 한계

- **방향 오차**: `gravityAndHeading`은 세션을 시작할 때의 나침반 값을 기준으로 삼습니다. 시작할 때 나침반이 틀리면 화살표 전체가 돌아가 보입니다. 이때 **재보정** 버튼을 누르세요. 2D 방향 화살표는 매번 나침반 값을 쓰므로 AR보다 덜 틀어집니다.
- **GPS 오차**: 고층 건물 사이에서는 화살표가 옆 골목을 가리킬 수 있습니다.
- 정확도를 더 높이려면 ARKit 위치 앵커(`ARGeoTrackingConfiguration`, 지원 도시 한정)나 Google ARCore Geospatial API(VPS)를 붙이는 방법이 있습니다.

## 폴더 구조

```
ARWalkNav/
├── ARWalkNav.xcodeproj
└── ARWalkNav/                     ← 이 폴더의 파일은 Xcode 프로젝트에 자동으로 포함됨
    ├── App/ARWalkNavApp.swift     앱 시작점, Place 모델, 설정 키
    ├── Geo/GeoMath.swift          거리·방위각·좌표 변환, 거리/시간 표시 형식
    ├── Services/
    │   ├── WalkingRoute.swift     경로 모델 (경로 위 위치 찾기, n m 앞 좌표)
    │   ├── RouteService.swift     Apple 지도 / TMAP 경로 요청
    │   ├── NavigationEngine.swift 진행률, 다음 안내, 경로 이탈, 도착 판정
    │   ├── LocationService.swift  GPS + 나침반
    │   ├── SpeechGuide.swift      한국어 음성 안내
    │   └── KeychainStore.swift    TMAP 키 저장
    ├── AR/ARNavigationView.swift  ARKit/RealityKit 화면, 화살표·핀 배치
    ├── Views/                     지도, 길안내, 설정, 안전 안내 화면
    └── Assets.xcassets            앱 아이콘, 강조색
```

## 앞으로 해볼 만한 것

- 검색어 자동완성(`MKLocalSearchCompleter`)과 최근 목적지 저장
- 화면이 꺼져도 음성 안내 계속하기(백그라운드 위치 권한)
- 경유지, 계단 회피 옵션(TMAP `searchOption`)
- Apple Watch 진동으로 회전 알림
