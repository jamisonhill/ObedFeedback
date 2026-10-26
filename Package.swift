// swift-tools-version: 6.0
// ObedFeedback — the in-app "Send Feedback" form for Obed Works apps.
// Reports go to feedback.obedworks.com and become tasks in the app's REPORTS.md.

import PackageDescription

let package = Package(
    name: "ObedFeedback",
    defaultLocalization: "en",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "ObedFeedback", targets: ["ObedFeedback"]),
    ],
    targets: [
        .target(name: "ObedFeedback", resources: [.process("Resources")]),
        .testTarget(name: "ObedFeedbackTests", dependencies: ["ObedFeedback"]),
    ]
)
