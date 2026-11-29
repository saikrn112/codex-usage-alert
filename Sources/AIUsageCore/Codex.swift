import Foundation

public enum CodexError: Error { case missingExecutable, failed, invalidResponse, timeout }
public enum Codex {
    public static func executable() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let paths = ["/opt/homebrew/bin/codex", "/usr/local/bin/codex",
                     home.appendingPathComponent(".local/bin/codex").path,
                     "/Applications/Codex.app/Contents/Resources/codex"]
        return paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }).map { URL(fileURLWithPath: $0) }
    }
    public static func read() throws -> Snapshot {
        guard let binary = executable() else { throw CodexError.missingExecutable }
        let process = Process()
        let input = Pipe(), output = Pipe()
        process.executableURL = binary
        process.arguments = ["app-server"]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer {
            try? input.fileHandleForWriting.close()
            if process.isRunning { process.terminate() }
        }
        let timeout = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: timeout)
        defer { timeout.cancel() }
        func send(_ object: [String: Any]) throws {
            var data = try JSONSerialization.data(withJSONObject: object)
            data.append(10)
            try input.fileHandleForWriting.write(contentsOf: data)
        }
        var buffer = Data()
        func receive(_ id: Int) throws -> Data {
            while true {
                if let newline = buffer.firstIndex(of: 10) {
                    let line = Data(buffer.prefix(upTo: newline))
                    buffer.removeSubrange(...newline)
                    guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                          object["id"] as? Int == id else { continue }
                    guard let result = object["result"] else { throw CodexError.failed }
                    return try JSONSerialization.data(withJSONObject: result)
                }
                // availableData returns as soon as any bytes arrive; read(upToCount:) would block until 4096 bytes or EOF.
                let chunk = output.fileHandleForReading.availableData
                guard !chunk.isEmpty else { throw CodexError.failed }
                buffer.append(chunk)
                if buffer.count > 2_000_000 { throw CodexError.invalidResponse }
            }
        }
        try send(["id": 1, "method": "initialize", "params": ["clientInfo": ["name": "ai-usage", "version": "0.1.0"]]])
        _ = try receive(1)
        try send(["method": "initialized"])
        try send(["id": 2, "method": "account/rateLimits/read", "params": NSNull()])
        return try JSONDecoder().decode(Snapshot.self, from: receive(2))
    }
}
