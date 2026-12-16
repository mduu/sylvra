import Foundation
import Testing

@testable import Platform

struct InstanceLockTests {
    private func lockURL() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "sylvra-lock-\(UUID().uuidString)/instance.lock")
    }

    @Test func theFirstInstanceHoldsTheLock() {
        let url = lockURL()
        let first = InstanceLock(url: url, processID: 4242)
        #expect(first.runningInstance == nil)
        let second = InstanceLock(url: url, processID: 5151)
        #expect(second.runningInstance == 4242)
        withExtendedLifetime(first) {}
    }

    @Test func theLockGoesWithItsHolder() {
        let url = lockURL()
        var first: InstanceLock? = InstanceLock(url: url, processID: 4242)
        #expect(first?.runningInstance == nil)
        first = nil
        // The file is still there; only the lock counts.
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(InstanceLock(url: url, processID: 5151).runningInstance == nil)
    }

    @Test func runsWhenThereIsNoLockFile() {
        let url = URL(filePath: "/dev/null/sylvra/instance.lock")
        #expect(InstanceLock(url: url).runningInstance == nil)
    }
}
