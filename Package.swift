// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OutlookNotifier",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "OutlookNotifier", path: "Sources/OutlookNotifier")]
)
