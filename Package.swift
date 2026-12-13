// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LCARSWorkShelf",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "LCARSWorkShelf", targets: ["LCARSWorkShelf"]),
    ],
    dependencies: [
        .package(path: "Dependencies/SwiftTerm"),
    ],
    targets: [
        .executableTarget(
            name: "LCARSWorkShelf",
            dependencies: [
                "LCARSStationSupport", "LCARSChronometry", "LCARSControls", "LCARSFileManager", "LCARSNotebook", "LCARSTerminal",
                "LCARSCalendarAndClock", "LCARSCalculator", "LCARSMail",
            ]
        ),
        .target(name: "LCARSStationSupport"),
        .target(name: "LCARSChronometry"),
        .target(name: "LCARSControls", dependencies: ["LCARSChronometry"]),
        .target(
            name: "LCARSShellSupport",
            dependencies: [.product(name: "SwiftTerm", package: "SwiftTerm")]
        ),
        .target(name: "LCARSCalendarAndClock", dependencies: ["LCARSStationSupport", "LCARSChronometry", "LCARSControls"]),
        .target(name: "LCARSCalculator", dependencies: ["LCARSStationSupport", "LCARSChronometry", "LCARSControls"]),
        .target(name: "LCARSMail", dependencies: ["LCARSStationSupport", "LCARSChronometry", "LCARSControls"]),
        .target(name: "LCARSNotebook", dependencies: ["LCARSStationSupport", "LCARSChronometry", "LCARSControls"]),
        .target(
            name: "LCARSTerminal",
            dependencies: [
                "LCARSStationSupport", "LCARSChronometry", "LCARSControls", "LCARSShellSupport",
                .product(name: "SwiftTerm", package: "SwiftTerm"),
            ]
        ),
        .target(name: "LCARSFileManagerCore", dependencies: ["LCARSChronometry"]),
        .target(
            name: "LCARSFileManager",
            dependencies: [
                "LCARSStationSupport", "LCARSChronometry", "LCARSControls", "LCARSFileManagerCore", "LCARSShellSupport",
                .product(name: "SwiftTerm", package: "SwiftTerm"),
            ],
            resources: [.process("Resources")],
            linkerSettings: [
                .linkedFramework("Quartz"),
                .linkedFramework("QuickLookThumbnailing"),
                .linkedFramework("Metal"),
                .linkedFramework("IOKit"),
            ]
        ),
        .testTarget(name: "LCARSChronometryTests", dependencies: ["LCARSChronometry"]),
        .testTarget(name: "LCARSFileManagerTests", dependencies: ["LCARSFileManagerCore", "LCARSChronometry"]),
    ]
)
