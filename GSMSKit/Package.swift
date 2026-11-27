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
        .package(path: "Vendor/swift-gmessages"),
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
