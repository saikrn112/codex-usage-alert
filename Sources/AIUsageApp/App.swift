import SwiftUI
import AppKit
import UserNotifications
import ServiceManagement
import AIUsageCore

@MainActor final class Monitor: ObservableObject {
    @Published var codex: Snapshot?
    @Published var claude: ClaudeStatus?
    @Published var local: LocalUsage?
    @Published var localError: String?
    @Published var status = "Not checked"
    @Published var updated: Date?
    @Published var busy = false
    @Published var claudeDate: Date?
    private var previous: Snapshot?
    private let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/AIUsage")
    var menuTitle: String {
        let c = codex?.rateLimits?.primary.map { String(Int($0.remaining)) + "%" } ?? "—"
        let cl = claude?.rate_limits?.five_hour.map { String(Int($0.window.remaining)) + "%" } ?? "—"
        let ag = local?.antigravity.models.map { $0.window.remaining }.min().map { String(Int($0)) + "%" } ?? "—"
        return "C " + c + "  CL " + cl + "  AG " + ag
    }
    func refresh() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        async let localRead: Void = refreshLocal()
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
        await localRead
    }
    private func refreshLocal() async {
        do {
            local = try await Task.detached { try LocalUsage.read() }.value
            localError = nil
        } catch {
            local = nil
            localError = "Local usage collector unavailable"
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

    private var agModels: [LocalUsage.Antigravity.Model] { model.local?.antigravity.models ?? [] }
    private var desktopStale: Bool {
        guard let at = model.local?.claudeDesktop.checkedAt else { return true }
        return Date().timeIntervalSince1970 - at > 300
    }
    private func tone(_ remaining: Double, stale: Bool = false) -> Color {
        stale ? .secondary : remaining <= 5 ? .red : remaining < 20 ? .orange : .green
    }
    private func compact(_ count: Int) -> String {
        if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000) }
        if count >= 1_000 { return String(format: "%.1fK", Double(count) / 1_000) }
        return String(count)
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("AI Usage").font(.title2.bold())
                    Text("Quota remaining · more is better").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if model.busy { ProgressView().controlSize(.small) }
                Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .help("Refresh all usage sources").disabled(model.busy)
            }.padding(16)
            Divider()
            ScrollView {
                VStack(spacing: 10) {
                    card {
                        heading("Codex", icon: "terminal", badge: model.codex == nil ? "Unavailable" : "Live", stale: model.codex == nil)
                        quota("Session", model.codex?.rateLimits?.primary)
                        quota("Weekly", model.codex?.rateLimits?.secondary)
                        if model.codex == nil { Text(model.status).font(.caption).foregroundStyle(.secondary) }
                    }
                    card {
                        heading("Antigravity", icon: "sparkles", badge: agModels.isEmpty ? "Unavailable" : "Live", stale: agModels.isEmpty)
                        if let lowest = agModels.min(by: { $0.window.remaining < $1.window.remaining }) {
                            quota("Lowest model quota", lowest.window)
                            Text("\(agModels.count) models tracked · \(agModels.filter { $0.window.remaining <= 5 }.count) at or below 5%")
                                .font(.caption).foregroundStyle(.secondary)
                            DisclosureGroup("Model breakdown") {
                                VStack(alignment: .leading, spacing: 12) {
                                    ForEach(Array(agModels.enumerated()), id: \.offset) { _, item in
                                        quota(item.name, item.window)
                                    }
                                }.padding(.top, 8)
                            }.font(.caption)
                        } else {
                            Text(model.local?.antigravity.status ?? model.localError ?? "Checking local service…")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    card {
                        heading("Claude Desktop", icon: "bubble.left.and.bubble.right", badge: desktopStale ? "Stale cache" : "Cached", stale: desktopStale)
                        if let desktop = model.local?.claudeDesktop, !desktop.models.isEmpty {
                            ForEach(Array(desktop.models.enumerated()), id: \.offset) { _, item in
                                quota(item.name, item.window, stale: desktopStale, showReset: false)
                            }
                            if let at = desktop.checkedAt {
                                Text("Snapshot " + Date(timeIntervalSince1970: at).formatted(.dateTime.month(.abbreviated).day().hour().minute()))
                                    .font(.caption).foregroundStyle(desktopStale ? Color.orange : Color.secondary)
                            }
                            Text("Reset times aren't included in Desktop's cache.").font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text("No personal plan snapshot yet").font(.caption).foregroundStyle(.secondary)
                        }
                        Link("Check current limits & resets ↗", destination: URL(string: "https://claude.ai/settings/usage")!)
                            .font(.caption)
                    }
                    card {
                        heading("Claude Code", icon: "chevron.left.forwardslash.chevron.right", badge: "Local tokens", stale: false)
                        if let tokens = model.local?.claudeTokens {
                            HStack(spacing: 24) {
                                tokenTotal("LAST 5 HOURS", tokens.fiveHourTokens)
                                tokenTotal("LAST 7 DAYS", tokens.sevenDayTokens)
                                Spacer(minLength: 0)
                            }
                            Text("This Mac · includes cache reads · not a plan limit")
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text(model.localError ?? "Reading local usage…").font(.caption).foregroundStyle(.secondary)
                        }
                        if let rates = model.claude?.rate_limits {
                            DisclosureGroup("Code subscription quotas") {
                                let stale = model.claudeDate.map { Date().timeIntervalSince($0) > 300 } ?? true
                                quota("Five hour", rates.five_hour?.window, stale: stale)
                                quota("Seven day", rates.seven_day?.window, stale: stale)
                                if stale { Text("Cached status is stale").font(.caption).foregroundStyle(.orange) }
                            }.font(.caption)
                        }
                    }
                }.padding(12)
            }
            Divider()
            HStack {
                Text("Updates every minute").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Menu {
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
                    Divider()
                    Button("Quit AIUsage") { NSApplication.shared.terminate(nil) }
                } label: { Image(systemName: "gearshape") }.menuStyle(.borderlessButton).frame(width: 25)
            }.padding(.horizontal, 16).padding(.vertical, 10)
            if !message.isEmpty { Text(message).font(.caption).padding(.bottom, 8) }
        }.frame(width: 400, height: 680)
    }
    private func heading(_ title: String, icon: String, badge: String, stale: Bool) -> some View {
        HStack {
            Label(title, systemImage: icon).font(.headline)
            Spacer()
            Text(badge).font(.caption2.weight(.medium))
                .foregroundStyle(stale ? Color.orange : Color.secondary)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background((stale ? Color.orange : Color.secondary).opacity(0.10), in: Capsule())
        }
    }
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .padding(13).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
    }
    private func tokenTotal(_ label: String, _ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            Text(compact(count)).font(.title2.bold().monospacedDigit()).help(count.formatted() + " tokens")
        }
    }
    @ViewBuilder private func quota(_ title: String, _ window: AIUsageCore.Window?, stale: Bool = false, showReset: Bool = true) -> some View {
        if let window {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.subheadline)
                    Spacer()
                    Text(window.remaining.formatted(.number.precision(.fractionLength(0))) + "%")
                        .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(tone(window.remaining, stale: stale))
                    Text(stale ? "was left" : "left").font(.caption).foregroundStyle(.secondary)
                }
                ProgressView(value: window.remaining, total: 100).tint(tone(window.remaining, stale: stale))
                if showReset {
                    if let reset = window.resetsAt {
                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            let date = Date(timeIntervalSince1970: reset)
                            let seconds = reset - context.date.timeIntervalSince1970
                            let minutes = max(1, Int(ceil(seconds / 60)))
                            let relative = minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
                            Text(seconds <= 0 ? "Reset time passed · refresh to confirm" : "Resets in \(relative) · " + date.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                                .font(.caption2).foregroundStyle(.secondary)
                                .help(date.formatted(date: .complete, time: .shortened))
                        }
                    } else {
                        Text("Reset time not reported").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        } else {
            HStack { Text(title); Spacer(); Text("Not reported") }.font(.caption).foregroundStyle(.secondary)
        }
    }
}
