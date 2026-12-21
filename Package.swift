// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Typesetter",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Typesetter", targets: ["Typesetter"]),
        .library(name: "TypesetterCore", targets: ["TypesetterCore"]),
    ],
    targets: [
        // Alle sync-logica, zonder AppKit/SwiftUI, zodat hij ook los te testen is.
        .target(name: "TypesetterCore"),
        // De menubalk-app zelf (alleen macOS).
        .executableTarget(name: "Typesetter", dependencies: ["TypesetterCore"]),
        .testTarget(name: "TypesetterCoreTests", dependencies: ["TypesetterCore"]),
    ]
)
