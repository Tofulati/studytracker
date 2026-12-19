// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StudyTrackerKit",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "StudyCore", targets: ["StudyCore"]),
        .library(name: "StudyStorage", targets: ["StudyStorage"]),
        .library(name: "StudySignals", targets: ["StudySignals"]),
        .library(name: "StudyClassify", targets: ["StudyClassify"]),
        .library(name: "StudySession", targets: ["StudySession"]),
        .library(name: "StudyLLM", targets: ["StudyLLM"]),
        .executable(name: "EvalClassifier", targets: ["EvalClassifier"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.12.1"),
        .package(url: "https://github.com/pointfreeco/swift-clocks.git", from: "1.1.1"),
    ],
    targets: [
        .target(
            name: "StudyCore",
            dependencies: []
        ),
        .target(
            name: "StudyStorage",
            dependencies: [
                "StudyCore",
                .product(name: "GRDB", package: "GRDB.swift"),
            ]
        ),
        .target(
            name: "StudySignals",
            dependencies: ["StudyCore"]
        ),
        .target(
            name: "StudyClassify",
            dependencies: ["StudyCore"]
        ),
        .target(
            name: "StudySession",
            dependencies: ["StudyCore"]
        ),
        .target(
            name: "StudyLLM",
            dependencies: ["StudyCore"]
        ),
        .executableTarget(
            name: "EvalClassifier",
            dependencies: ["StudyCore", "StudyClassify", "StudyLLM"]
        ),
        .testTarget(
            name: "StudyCoreTests",
            dependencies: [
                "StudyCore",
                .product(name: "Clocks", package: "swift-clocks"),
            ]
        ),
        .testTarget(
            name: "StudyStorageTests",
            dependencies: [
                "StudyStorage",
                "StudyCore",
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "Clocks", package: "swift-clocks"),
            ]
        ),
        .testTarget(
            name: "StudySignalsTests",
            dependencies: [
                "StudySignals",
                "StudyCore",
                .product(name: "Clocks", package: "swift-clocks"),
            ]
        ),
        .testTarget(
            name: "StudyClassifyTests",
            dependencies: [
                "StudyClassify",
                "StudyCore",
                .product(name: "Clocks", package: "swift-clocks"),
            ]
        ),
        .testTarget(
            name: "StudySessionTests",
            dependencies: [
                "StudySession",
                "StudyCore",
                .product(name: "Clocks", package: "swift-clocks"),
            ]
        ),
        .testTarget(
            name: "StudyLLMTests",
            dependencies: [
                "StudyLLM",
                "StudyCore",
                .product(name: "Clocks", package: "swift-clocks"),
            ]
        ),
        .testTarget(
            name: "EvalClassifierTests",
            dependencies: [
                "EvalClassifier",
                "StudyCore",
            ]
        ),
        .testTarget(
            name: "StudyIntegrationTests",
            dependencies: [
                "StudyCore",
                "StudyStorage",
                "StudyClassify",
                "StudyLLM",
                "StudySignals",
                "StudySession",
                .product(name: "Clocks", package: "swift-clocks"),
            ]
        ),
    ]
)
