// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "XML2Benchmarks",
    platforms: [.macOS(.v13)],
    dependencies: [.package(name: "XML2", path: "..")],
    targets: [
        .target(name: "HeapMetrics"),
        .executableTarget(
            name: "XML2Benchmarks",
            dependencies: ["HeapMetrics", .product(name: "XML2", package: "XML2")]
        ),
    ]
)
