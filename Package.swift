// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MeetingHostTimer",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "MeetingHostTimer", targets: ["MeetingHostTimer"])
    ],
    targets: [
        .executableTarget(
            name: "MeetingHostTimer",
            path: "Sources/MeetingHostTimer"
        )
    ]
)
