import AppKit
import os

@MainActor
final class MenuLight: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let log = Logger(subsystem: "local.codex.menu-light", category: "Status")
    private let queue = DispatchQueue(label: "local.codex.menu-light.sessions", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var pulseTimer: Timer?
    private var pulseIsBright = true
    private var statusItem: NSStatusItem?
    private var statusRow: NSMenuItem?
    private var sessionRows: [NSMenuItem] = []
    private var displayedSessions: [URL] = []
    private var snapshot = SessionSnapshot(status: .unavailable)
    private var status: CodexStatus?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: 49)
        let menu = NSMenu()
        menu.delegate = self
        let row = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        menu.addItem(row)
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 Codex 状态灯", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
        statusRow = row
        render(snapshot)

        let monitor = MonitorPoller()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .seconds(1), leeway: .milliseconds(150))
        timer.setEventHandler { @Sendable [weak self] in
            let snapshot = monitor.snapshot()
            RunLoop.main.perform(inModes: [.common, .eventTracking]) { [weak self] in
                MainActor.assumeIsolated { self?.render(snapshot) }
            }
        }
        self.timer = timer
        timer.resume()
    }

    func menuWillOpen(_ menu: NSMenu) {
        updateSessionRows(in: menu)
    }

    private func updateSessionRows(in menu: NSMenu) {
        let sessions = snapshot.sessions
        let ids = sessions.map(\.file)
        if displayedSessions != ids {
            sessionRows.forEach(menu.removeItem)
            sessionRows = sessions.indices.map { index in
                let row = NSMenuItem(title: "", action: nil, keyEquivalent: "")
                menu.insertItem(row, at: index + 1)
                return row
            }
            displayedSessions = ids
        }

        let now = Date()
        for (session, row) in zip(sessions, sessionRows) {
            let title = session.title.count > 42 ? "\(session.title.prefix(41))…" : session.title
            let text = "\(title)   \(session.elapsedDescription(now: now))"
            if row.title != text { row.title = text }
            if row.toolTip != session.title { row.toolTip = session.title }
        }
    }

    private func render(_ snapshot: SessionSnapshot) {
        self.snapshot = snapshot
        if let menu = statusItem?.menu { updateSessionRows(in: menu) }
        let next = snapshot.status
        guard status != next else { return }
        status = next
        statusRow?.title = next.description
        guard let button = statusItem?.button else { return }

        updatePulse(on: button, for: next)
        button.toolTip = next.description
        button.setAccessibilityLabel(next.description)
        log.info("\(next.description, privacy: .public)")
    }

    private func updatePulse(on button: NSStatusBarButton, for status: CodexStatus) {
        pulseTimer?.invalidate()
        pulseTimer = nil
        pulseIsBright = true
        let bright = TrafficLightIcon.image(for: status, bright: true)
        button.image = bright
        guard status != .unavailable else { return }
        let dim = TrafficLightIcon.image(for: status, bright: false)
        // This timer is attached only to the main run loop, including when its menu is open.
        let timer = Timer(timeInterval: 0.75, repeats: true) { @Sendable [weak self] _ in
            MainActor.assumeIsolated {
                self?.togglePulse(bright: bright, dim: dim)
            }
        }
        pulseTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func togglePulse(bright: NSImage, dim: NSImage) {
        guard let button = statusItem?.button else { return }
        pulseIsBright.toggle()
        button.image = pulseIsBright ? bright : dim
    }
}

// The serial polling queue owns all access to the monitor.
private final class MonitorPoller: @unchecked Sendable {
    private let monitor = SessionMonitor()
    func snapshot() -> SessionSnapshot { monitor.snapshot() }
}

if CommandLine.arguments.dropFirst() == ["--status"] {
    print(SessionMonitor().snapshot().status.description)
} else {
    let app = NSApplication.shared
    let delegate = MenuLight()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
