// swift-tools-version: 6.4
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let settings: [SwiftSetting] = [
    .enableUpcomingFeature("ApproachableConcurrency"),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .swiftLanguageMode(.v6),
]

#if os(Windows)
    // vcpkg supplies the MSVC import library and headers via LIB and INCLUDE.
    let bridge = Target.target(
        name: "CLibXML2",
        path: "Sources/CLibXML2",
        sources: ["WindowsResources.c"],
        publicHeadersPath: ".",
        linkerSettings: [.linkedLibrary("libxml2"), .linkedLibrary("ntdll")]
    )
    let xmlLinkerSettings: [LinkerSetting] = []
#else
    let bridge = Target.systemLibrary(
        name: "CLibXML2",
        pkgConfig: "libxml-2.0",
        providers: [.apt(["libxml2-dev", "pkg-config"])]
    )
    #if os(macOS)
        // On case-insensitive volumes, -lxml2 can resolve to SwiftPM's own libXML2.a.
        let xmlLinkerSettings: [LinkerSetting] = [.linkedLibrary("xml2.2")]
    #else
        let xmlLinkerSettings: [LinkerSetting] = [.linkedLibrary("xml2")]
    #endif
#endif

let package = Package(
    name: "swift-libxml2",
    products: [
        .library(name: "XML2", targets: ["XML2"]),
    ],
    targets: [
        bridge,
        .target(
            name: "XML2",
            dependencies: ["CLibXML2"],
            swiftSettings: settings + [.enableExperimentalFeature("Lifetimes")],
            linkerSettings: xmlLinkerSettings
        ),
        .testTarget(
            name: "XML2Tests",
            dependencies: ["XML2"],
            swiftSettings: settings
        ),
    ]
)
