// swift-tools-version: 5.8

// 말비서 iOS (Swift Playgrounds 앱 프로젝트)
// iPad의 Swift Playgrounds 또는 Mac의 Xcode에서 열 수 있다.
// 앱 이름·아이콘·번들 ID 등은 Swift Playgrounds의 "앱 설정" 화면에서 바꾸는 것이 안전하다.

import PackageDescription
import AppleProductTypes

let package = Package(
    name: "Malbiseo",
    // 앱 기본 언어를 한국어로: 카메라·사진 고르기 같은 시스템 화면도 한국어로 나온다
    defaultLocalization: "ko",
    platforms: [
        .iOS("16.0")
    ],
    products: [
        .iOSApplication(
            // 홈 화면·단축어·검색에 보이는 이름 (Swift Playgrounds 앱 설정의 "이름"과 같은 칸)
            name: "말비서",
            targets: ["AppModule"],
            bundleIdentifier: "com.malbiseo.app",
            teamIdentifier: "87N6H65VPW",
            displayVersion: "1.1.1",
            bundleVersion: "42",
            appIcon: .asset("AppIcon"),
            accentColor: .presetColor(.indigo),
            supportedDeviceFamilies: [
                .phone
            ],
            supportedInterfaceOrientations: [
                .portrait
            ],
            capabilities: [
                .microphone(purposeString: "회의 내용을 받아 적고, 비서에게 말로 부탁할 때 마이크를 사용합니다."),
                .speechRecognition(purposeString: "말한 내용을 글자로 바꾸기 위해 음성 인식을 사용합니다."),
                .camera(purposeString: "메모에 사진을 찍어 첨부할 때 카메라를 사용합니다.")
            ]
        )
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            path: ".",
            resources: [
                .process("Assets.xcassets"),
                .process("Localization")
            ]
        )
    ]
)
