// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "SwiftVideoPlayer", platforms: [.iOS(.v17)],
    products: [.library(name: "SwiftVideoPlayer", targets: ["SwiftVideoPlayer"])],
    targets: [.target(name: "SwiftVideoPlayer"),
              .testTarget(name: "SwiftVideoPlayerTests", dependencies: ["SwiftVideoPlayer"])])
