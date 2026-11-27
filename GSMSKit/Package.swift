// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GSMSKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "GSMSDomain", targets: ["GSMSDomain"]),
        .library(name: "GSMSData", targets: ["GSMSData"]),
    ],
    dependencies: [
        .package(
            url: "https://github.com/mweinbach/swift-gmessages.git",
            revision: "f639d33c7f2d7c091d1c75c967f0af22423367b2"
        ),
    ],
    targets: [
        .target(name: "GSMSDomain"),
        .target(
            name: "GSMSData",
            dependencies: [
                "GSMSDomain",
                .product(name: "LibGM", package: "swift-gmessages"),
            ]
        ),
        .testTarget(
            name: "GSMSKitTests",
            dependencies: ["GSMSDomain", "GSMSData"]
        ),
    ]
)
