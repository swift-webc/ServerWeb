// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "ServerWeb",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "ServerWeb",
            targets: ["ServerWeb"]
        ),
        .executable(
            name: "webserve",
            targets: ["ServerWebCLI"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/swift-webc/HTTP.git", branch: "master"),
        .package(url: "https://github.com/swift-webc/Server.git", branch: "master"),
        .package(url: "https://github.com/swift-webc/Constructors.git", branch: "master"),
        .package(url: "https://github.com/swift-lco/Path.git", branch: "master"),
        .package(url: "https://github.com/swift-lco/IO.git", branch: "master"),
        .package(url: "https://github.com/swift-lco/Loggers.git", branch: "master"),
    ],
    targets: [
        .target(
            name: "ServerWeb",
            dependencies: [
                .product(name: "HTTP", package: "HTTP"),
                .product(name: "Server", package: "Server"),
                .product(name: "Constructors", package: "Constructors"),
                .product(name: "Path", package: "Path"),
                .product(name: "IO", package: "IO"),
                .product(name: "Loggers", package: "Loggers"),
            ]
        ),
        .executableTarget(
            name: "ServerWebCLI",
            dependencies: [
                "ServerWeb",
            ]
        ),
    ]
)
