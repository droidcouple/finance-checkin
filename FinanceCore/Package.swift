// swift-tools-version:6.0
import PackageDescription

// FinanceCore holds everything that does not need AppKit/SwiftUI: models, parsers,
// analytics (XIRR, benchmarks, check-in comparison) and the encrypted vault format.
// It has zero third-party dependencies and no networking code.
// The vault uses CryptoKit, so it is compiled on Apple platforms only; the rest also
// builds on Linux so the logic can be unit-tested anywhere.
let package = Package(
    name: "FinanceCore",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "FinanceCore", targets: ["FinanceCore"]),
    ],
    targets: [
        .target(name: "FinanceCore"),
        .testTarget(name: "FinanceCoreTests", dependencies: ["FinanceCore"]),
    ],
    swiftLanguageModes: [.v5]
)
