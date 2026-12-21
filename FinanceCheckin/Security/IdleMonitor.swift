import AppKit

/// Locks the app after a period without keyboard/mouse activity in the app,
/// and immediately when the Mac sleeps, the screen locks, or the user switches away
/// via fast user switching.
@MainActor
final class IdleMonitor {
    var onLockRequired: (@MainActor () -> Void)?

    private var lastActivity = Date()
    private var eventMonitor: Any?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var minutes = 5

    func start(minutes: Int) {
        stop()
        self.minutes = minutes
        lastActivity = Date()
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .mouseMoved, .scrollWheel, .otherMouseDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.lastActivity = Date() }
            return event
        }
        if minutes > 0 {
            timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.check() }
            }
        }
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.onLockRequired?() }
            })
        }
        observers.append(DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.onLockRequired?() }
        })
    }

    func stop() {
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        eventMonitor = nil
        timer?.invalidate()
        timer = nil
        for o in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(o)
            DistributedNotificationCenter.default().removeObserver(o)
        }
        observers.removeAll()
    }

    private func check() {
        guard minutes > 0 else { return }
        if Date().timeIntervalSince(lastActivity) > Double(minutes) * 60 {
            onLockRequired?()
        }
    }
}
