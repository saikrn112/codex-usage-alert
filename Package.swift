// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "AIUsage", platforms: [.macOS(.v14)], products: [.executable(name: "AIUsageApp", targets: ["AIUsageApp"])], targets: [.target(name: "AIUsageCore", resources: [.copy("Resources/collect_usage.py")]), .executableTarget(name: "AIUsageApp", dependencies: ["AIUsageCore"]), .testTarget(name: "AIUsageCoreTests", dependencies: ["AIUsageCore"])])
