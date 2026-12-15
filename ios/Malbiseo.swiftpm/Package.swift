// swift-tools-version: 5.8

// 말비서 iOS (Swift Playgrounds 앱 프로젝트)
// iPad의 Swift Playgrounds 또는 Mac의 Xcode에서 열 수 있다.
// 앱 이름·아이콘·번들 ID 등은 Swift Playgrounds의 "앱 설정" 화면에서 바꾸는 것이 안전하다.

import PackageDescription
import AppleProductTypes

let package = Package(
    name: "Malbiseo",
    platforms: [
        .iOS("16.0")
    ],
    products: [
        .iOSApplication(
            name: "Malbiseo",
            targets: ["AppModule"],
            bundleIdentifier: "com.malbiseo",
            teamIdentifier: "",
            displayVersion: "0.1",
            bundleVersion: "1",
            appIcon: .placeholder(icon: .leaf),
            accentColor: .presetColor(.indigo),
            supportedDeviceFamilies: [
                .pad,
                .phone
            ],
            supportedInterfaceOrientations: [
                .portrait,
                .landscapeRight,
                .landscapeLeft,
                .portraitUpsideDown(.when(deviceFamilies: [.pad]))
            ]
        )
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            path: "."
        )
    ]
)
