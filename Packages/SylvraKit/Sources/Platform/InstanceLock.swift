import Darwin
import Foundation

/// Whether another Sylvra already runs: the first one holds an exclusive lock on a file with its process ID, a
/// later one finds the lock taken and reads who holds it. The lock goes with the process, also when it crashes.
public final class InstanceLock: Sendable {
    /// The lock file this process holds open (and locked); `nil` when another one holds it.
    private let descriptor: Int32?
    /// The Sylvra already running; `nil`: this process is the first (or the lock file couldn't be opened).
    public let runningInstance: pid_t?

    public init(url: URL = InstanceLock.defaultURL, processID: pid_t = getpid()) {
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let file = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
        guard file >= 0 else {
            // No lock file (no permission): run, as before there was a lock.
            descriptor = nil
            runningInstance = nil
            return
        }
        if flock(file, LOCK_EX | LOCK_NB) == 0 {
            ftruncate(file, 0)
            _ = "\(processID)\n".withCString { pwrite(file, $0, strlen($0), 0) }
            descriptor = file
            runningInstance = nil
        } else {
            var buffer = [UInt8](repeating: 0, count: 32)
            let count = pread(file, &buffer, buffer.count, 0)
            close(file)
            descriptor = nil
            let text = String(decoding: buffer.prefix(max(count, 0)), as: UTF8.self)
            runningInstance = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    deinit {
        if let descriptor { close(descriptor) }
    }

    public static var defaultURL: URL {
        let support =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support")
        return support.appending(path: "Sylvra/instance.lock")
    }
}
