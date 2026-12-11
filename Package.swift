// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "StarHub",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "StarHub", targets: ["StarHub"])
    ],
    dependencies: [
        // O terminal embutido. Versão exata: atualização só de propósito.
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.99.6")
    ],
    targets: [
        .target(name: "StarHubCore", resources: [.copy("Templates")]),
        // Telas e sessões numa biblioteca, para os testes usarem o app de verdade.
        .target(name: "StarHubUI", dependencies: ["StarHubCore", .product(name: "SwiftTerm", package: "SwiftTerm")]),
        .executableTarget(name: "StarHub", dependencies: ["StarHubUI"]),
        .testTarget(name: "StarHubCoreTests", dependencies: ["StarHubCore"]),
        .testTarget(name: "StarHubUITests", dependencies: ["StarHubUI", "StarHubCore"]),
    ],
    swiftLanguageModes: [.v6]
)
