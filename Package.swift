// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ClankerTab",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ClankerTab", targets: ["ClankerTab"])
    ],
    targets: [
        .executableTarget(
            name: "ClankerTab",
            path: "Sources/ClankerTab"
        )
    ]
)
