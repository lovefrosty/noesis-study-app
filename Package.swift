// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "NoesisCore", platforms: [.macOS(.v13), .iOS("18.0")], products: [.library(name: "NoesisCore", targets: ["NoesisCore"])], targets: [.target(name: "NoesisCore"), .testTarget(name: "NoesisCoreTests", dependencies: ["NoesisCore"])])
