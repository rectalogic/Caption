// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Caption",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        .library(
            name: "CaptionLib",
            targets: ["CaptionLib"]),
    ],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.7.9")
    ],
    targets: [
        .target(
            name: "CaptionLib",
            dependencies: [
                .product(name: "FluidAudio", package: "FluidAudio")
            ],
            path: "Sources"
        )
    ]
)
