import SwiftUI
import AppKit
import UserNotifications
import ServiceManagement
import AIUsageCore

@MainActor final class Monitor: ObservableObject {
    @Published var codex: Snapshot?
    @Published var claude: ClaudeStatus?
    @Published var status = "Not checked"
    @Published var updated: Date?
    @Published var busy = false
    @Published var claudeDate: Date?
    private var previous: Snapshot?
    private let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/AIUsage")
    var menuTitle: String {
        let c = codex?.rateLimits?.primary.map { String(Int($0.remaining)) + "%" } ?? "—"
        let cl = claude?.rate_limits?.five_hour.map { String(Int($0.window.remaining)) + "%" } ?? "—"
        return "C " + c + "  CL " + cl + "  AG —"
    }
    func refresh() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let file = root.appendingPathComponent("claude.json")
        claude = nil
        claudeDate = nil
        if let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
           let date = attrs[.modificationDate] as? Date,
           let data = try? Data(contentsOf: file),
           let parsed = try? JSONDecoder().decode(ClaudeStatus.self, from: data) {
            claude = parsed
            claudeDate = date
        }
        do {
            let next = try await Task.detached { try Codex.read() }.value
            if Snapshot.recovered(previous, next) {
                let content = UNMutableNotificationContent()
                content.title = "Codex available"
                content.body = "Included usage is available again."
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
            }
            previous = next
            codex = next
            status = next.ordinaryUsageAllowed.map { $0 ? "Available" : "Blocked" } ?? "Availability unknown"
            updated = Date()
        } catch {
            codex = nil
            status = "Unavailable: check CLI and login"
        }
    }
    func loop() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: .seconds(60))
        }
    }
}

@main struct AIUsageApp: App {
    @StateObject private var model = Monitor()
    // Writing to a pipe whose reader (codex app-server) has exited must fail with EPIPE, not kill the app.
    init() { signal(SIGPIPE, SIG_IGN) }
    var body: some Scene {
        MenuBarExtra {
            Dashboard(model: model)
        } label: {
            // Keep the status item narrow so macOS doesn't hide it behind the notch on crowded menu bars.
            HStack(spacing: 2) {
                Image(systemName: "gauge.with.dots.needle.33percent")
                Text(model.codex?.rateLimits?.primary.map { String(Int($0.remaining)) + "%" } ?? "")
            }
            .help(model.menuTitle)
            .task { await model.loop() }
        }
        .menuBarExtraStyle(.window)
    }
}

struct Dashboard: View {
    @ObservedObject var model: Monitor
    @State private var message = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("AI Usage").font(.headline)
                Spacer()
                Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(model.busy)
            }
            Text("Codex").font(.headline)
            Text(model.status).font(.caption).foregroundStyle(.secondary)
            quota("Primary", model.codex?.rateLimits?.primary)
            quota("Secondary", model.codex?.rateLimits?.secondary)
            Divider()
            Text("Claude Code").font(.headline)
            quota("Five hour", model.claude?.rate_limits?.five_hour?.window)
            quota("Seven day", model.claude?.rate_limits?.seven_day?.window)
            if let date = model.claudeDate {
                Text("Cached status: " + date.formatted()).font(.caption)
            } else {
                Text("Status-line integration not connected").font(.caption)
            }
            Divider()
            Text("Antigravity").font(.headline)
            Text("Disabled — no reviewed quota interface").font(.caption).foregroundStyle(.secondary)
            Divider()
            if let date = model.updated { Text("Codex checked " + date.formatted()).font(.caption) }
            Button("Enable Mac notifications") {
                Task {
                    do {
                        let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                        message = allowed ? "Notifications enabled" : "Notifications denied"
                    } catch { message = "Notification setup failed" }
                }
            }
            Button("Toggle launch at login") {
                do {
                    if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
                    else { try SMAppService.mainApp.register() }
                    message = "Login item updated"
                } catch { message = error.localizedDescription }
            }
            if !message.isEmpty { Text(message).font(.caption) }
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }.padding(16).frame(width: 320)
    }
    @ViewBuilder func quota(_ title: String, _ window: AIUsageCore.Window?) -> some View {
        if let window {
            HStack { Text(title); Spacer(); Text(window.remaining.formatted(.number.precision(.fractionLength(0))) + "% left") }
            ProgressView(value: window.remaining, total: 100)
                .tint(window.remaining < 20 ? Color.orange : Color.green)
            if let reset = window.resetsAt {
                Text("Reset: " + Date(timeIntervalSince1970: reset).formatted()).font(.caption).foregroundStyle(.secondary)
            }
        } else { Text(title + ": unavailable").font(.caption).foregroundStyle(.secondary) }
    }
}
