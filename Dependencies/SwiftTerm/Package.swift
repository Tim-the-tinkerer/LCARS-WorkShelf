// swift-tools-version: 5.9
import PackageDescription

#if os(Linux) || os(Windows)
let excludedSources = ["Apple", "Mac", "iOS"]
let resources: [Resource] = []
#else
let excludedSources = ["Mac/README.md"]
let resources: [Resource] = [.copy("Apple/Metal/Shaders.metal")]
#endif

let package = Package(
    name: "SwiftTerm",
    platforms: [.macOS(.v11), .iOS(.v14), .tvOS(.v13), .visionOS(.v1)],
    products: [.library(name: "SwiftTerm", targets: ["SwiftTerm"])],
    targets: [
        .target(name: "SwiftTerm", exclude: excludedSources, resources: resources),
    ],
    swiftLanguageVersions: [.v5]
)
