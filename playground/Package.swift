// swift-tools-version: 5.9
import PackageDescription
import AppleProductTypes

let package = Package(
    name: "Noesis",
    platforms: [.iOS("18.0")],
    products: [
        .iOSApplication(
            name: "Noesis",
            targets: ["NoesisApp"],
            bundleIdentifier: "app.noesis.learning.playground",
            displayVersion: "0.3.2",
            bundleVersion: "5",
            appIcon: .asset("AppIcon"),
            supportedDeviceFamilies: [.pad],
            supportedInterfaceOrientations: [
                .portrait, .portraitUpsideDown(.when(deviceFamilies: [.pad])),
                .landscapeLeft, .landscapeRight
            ],
            capabilities: [
                .microphone(purposeString: "Dictate a question to your study tutor."),
                .speechRecognition(purposeString: "Turn your spoken question into editable text on this iPad.")
            ]
        )
    ],
    targets: [
        .executableTarget(name: "NoesisApp", path: "App", resources: [.process("Assets.xcassets"), .copy("StudyUI")])
    ]
)
