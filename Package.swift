// swift-tools-version:5.9
// This package exists only so the app's rules (NextUp/Core, Shared/Plates.swift and Shared/Units.swift) can be unit-tested
// from the command line with `swift test`, on a Mac or on Linux.
// The iPhone app itself is built from NextUp.xcodeproj.
import PackageDescription
import Foundation

// The two app targets use their own asset catalogs. Keep generated builds and
// unrelated top-level folders out of SwiftPM's recursive scan of the repo.
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let outsideCore = try FileManager.default.contentsOfDirectory(atPath: root.path)
    .filter { !$0.hasPrefix(".") && !["NextUp", "Shared", "Package.swift"].contains($0) }

let package = Package(
    name: "WorkoutCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "WorkoutCore", targets: ["WorkoutCore"])],
    targets: [
        .target(name: "WorkoutCore", path: ".",
                exclude: outsideCore + ["NextUp/Assets.xcassets", "NextUp/Design", "NextUp/Models", "NextUp/Services", "NextUp/Views",
                          "NextUp/NextUpApp.swift", "NextUp/PrivacyInfo.xcprivacy",
                          "Shared/RestActivity.swift"],
                sources: ["NextUp/Core", "Shared/Plates.swift", "Shared/Units.swift", "Shared/WatchModels.swift"]),
        .testTarget(name: "WorkoutCoreTests", dependencies: ["WorkoutCore"], path: "Tests/WorkoutCoreTests"),
    ]
)
