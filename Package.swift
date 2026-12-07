// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PluginManager",
    defaultLocalization: "ru",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "PluginManager", targets: ["PluginManager"]),
        .library(name: "PluginCore", targets: ["PluginCore"]),
    ],
    targets: [
        // Сканирование, группировка, поиск связанных файлов, команды удаления. Без UI, покрыто тестами.
        .target(name: "PluginCore"),
        // SwiftUI-приложение.
        .executableTarget(name: "PluginManager", dependencies: ["PluginCore"]),
        .testTarget(
            name: "PluginCoreTests",
            dependencies: ["PluginCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
