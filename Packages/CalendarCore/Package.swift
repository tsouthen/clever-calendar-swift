// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CalendarCore",
    platforms: [
        .macOS(.v26),
        .iOS(.v26),
    ],
    products: [
        .library(name: "CalendarCore", targets: ["CalendarCore"]),
    ],
    targets: [
        .target(name: "CalendarCore"),
        .testTarget(name: "CalendarCoreTests", dependencies: ["CalendarCore"]),
    ]
)
