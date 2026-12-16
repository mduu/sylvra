import AppKit
import OSLog
import Platform

/// One Sylvra at a time: macOS may start another copy (an Xcode build, a mounted DMG) for a link. That copy hands
/// the link to the running Sylvra and quits (`InstanceHandover`). Exceptions: demo launches, and debug builds
/// started without a link.
@MainActor
final class SingleInstanceDelegate: NSObject, NSApplicationDelegate {
    /// Taken before `AppEnvironment` exists, so a copy that hands over starts no background work.
    static let launch = Launch()

    struct Launch {
        let lock: InstanceLock?
        let running: NSRunningApplication?
        var handsOver: Bool { running != nil }

        /// Demo launches (screenshots, measurements) take no lock. A debug build only looks: holding the lock, it
        /// would make the installed Sylvra quit when started after it.
        init(arguments: [String] = CommandLine.arguments) {
            let lock = arguments.contains("--demo") ? nil : InstanceLock()
            let running = lock?.runningInstance.flatMap(NSRunningApplication.init(processIdentifier:))
            self.lock = SingleInstanceDelegate.isDebugBuild ? nil : lock
            self.running = running?.isTerminated == false ? running : nil
        }
    }

    private var receivedLink = false
    /// A debug build launched without a link stays (started from Xcode); links it gets later only pass on.
    private var keepsRunning = false
    private var pendingOpens = 0
    private let logger = Logger(subsystem: "com.marcduerst.sylvra", category: "instance")

    fileprivate static var isDebugBuild: Bool {
        #if DEBUG
            true
        #else
            false
        #endif
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        guard let running = Self.launch.running else { return }
        logger.info("Sylvra already runs (pid \(running.processIdentifier, privacy: .public)): handing over")
        // Replaces SwiftUI's handler in this process only: its links go to the running Sylvra.
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleGetURL(_:reply:)), forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard Self.launch.running != nil else { return }
        // A link that launched this process arrives around now; without one, only the running Sylvra comes forward.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !receivedLink else { return }
            // A debug build started from Xcode stays beside the running Sylvra.
            keepsRunning = Self.isDebugBuild
            finish()
        }
    }

    @objc private func handleGetURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
            let url = URL(string: text), let running = Self.launch.running, let app = running.bundleURL
        else { return }
        receivedLink = true
        switch InstanceHandover.route(runningBundle: app, ownBundle: Bundle.main.bundleURL) {
        case .dropped:
            logger.error("Same copy runs twice: link not handed over")
            if pendingOpens == 0 { finish() }
        case .runningCopy:
            pendingOpens += 1
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: configuration) { _, error in
                Task { @MainActor in self.opened(error: error) }
            }
        }
    }

    private func opened(error: Error?) {
        if let error {
            logger.error("Handing the link over failed: \(error.localizedDescription, privacy: .public)")
        }
        pendingOpens -= 1
        if pendingOpens == 0 { finish() }
    }

    /// Brings the running Sylvra forward and quits, unless this is a debug build that stays beside it.
    private func finish() {
        Self.launch.running?.activate()
        if !keepsRunning { NSApp.terminate(nil) }
    }
}
