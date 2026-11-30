import Foundation

public struct LocalUsage: Decodable, Sendable {
    public struct Tokens: Decodable, Sendable {
        public let fiveHourTokens: Int
        public let sevenDayTokens: Int
        public let filesScanned: Int
    }
    public struct Antigravity: Decodable, Sendable {
        public struct Model: Decodable, Sendable {
            public let name: String
            public let window: Window
        }
        public let models: [Model]
        public let status: String
        public let checkedAt: Double?
    }
    public let claudeTokens: Tokens
    public let antigravity: Antigravity
    public let claudeDesktop: Antigravity

    public static func read() throws -> LocalUsage {
        let packaged = Bundle.main.url(forResource: "collect_usage", withExtension: "py")
        guard let script = packaged ?? Bundle.module.url(forResource: "collect_usage", withExtension: "py") else {
            throw CodexError.missingExecutable
        }
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = [script.path]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 40, execute: timeout)
        defer { timeout.cancel() }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CodexError.failed }
        return try JSONDecoder().decode(LocalUsage.self, from: data)
    }
}
