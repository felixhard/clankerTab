// swift-tools-version:6.0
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
            path: "Sources/ClankerTab",
            exclude: ["BrowserCookies.swift", "CookieCache.swift"]
        ),
        .testTarget(
            name: "ClankerTabTests",
            dependencies: ["ClankerTab"]
        )
    ]
)
