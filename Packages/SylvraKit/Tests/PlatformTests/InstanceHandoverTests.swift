import Foundation
import Testing

@testable import Platform

struct InstanceHandoverTests {
    @Test func linksGoToTheRunningCopyUnlessItIsThisVeryBundle() {
        let installed = URL(filePath: "/Applications/Sylvra.app")
        let xcodeBuild = URL(filePath: "/Users/me/Library/Developer/Xcode/DerivedData/Sylvra/Debug/Sylvra.app")
        #expect(InstanceHandover.route(runningBundle: installed, ownBundle: xcodeBuild) == .runningCopy)
        #expect(InstanceHandover.route(runningBundle: installed, ownBundle: installed) == .dropped)
        #expect(
            InstanceHandover.route(runningBundle: URL(filePath: "/Applications/./Sylvra.app"), ownBundle: installed)
                == .dropped)
    }
}
