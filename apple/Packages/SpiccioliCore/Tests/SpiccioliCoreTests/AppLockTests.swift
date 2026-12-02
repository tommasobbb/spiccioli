import Foundation
import Testing

@testable import SpiccioliCore

@Suite("When the app locks")
struct AppLockTests {
    private let start = Date(timeIntervalSince1970: 1_796_000_000)

    /// A lock that is on and was opened by its owner.
    private func opened() -> AppLock {
        var lock = AppLock(isEnabled: true)
        lock.unlock()
        return lock
    }

    @Test func launchIsLockedOnlyWhenOn() {
        #expect(AppLock(isEnabled: true).isLocked)
        #expect(!AppLock(isEnabled: false).isLocked)
    }

    @Test(arguments: [(0.0, false), (59, false), (60, true), (3600, true), (-5, true)])
    func locksAfterAMinuteAwayOrAClockMovedBack(away: TimeInterval, locked: Bool) {
        var lock = opened()
        lock.left(at: start)
        lock.returned(at: start.addingTimeInterval(away))
        #expect(lock.isLocked == locked)
    }

    @Test func neverLocksWhenOff() {
        var lock = AppLock(isEnabled: false)
        lock.left(at: start)
        lock.returned(at: start.addingTimeInterval(3600))
        #expect(!lock.isLocked)
    }

    @Test func staysLockedAfterAShortAbsence() {
        var lock = AppLock(isEnabled: true)
        lock.left(at: start)
        lock.returned(at: start.addingTimeInterval(1))
        #expect(lock.isLocked)
    }

    @Test func countsOnlyTheLastAbsence() {
        var lock = opened()
        lock.left(at: start)
        lock.returned(at: start.addingTimeInterval(120))
        lock.unlock()
        lock.left(at: start.addingTimeInterval(200))
        lock.returned(at: start.addingTimeInterval(210))
        #expect(!lock.isLocked)
    }

    @Test func returningWithoutHavingLeftDoesNothing() {
        var lock = opened()
        lock.returned(at: start)
        #expect(!lock.isLocked)
    }

    @Test func turningItOnDoesNotLockAtOnceAndOffUnlocks() {
        var lock = AppLock(isEnabled: false)
        lock.setEnabled(true)
        #expect(!lock.isLocked)
        var locked = AppLock(isEnabled: true)
        locked.setEnabled(false)
        #expect(!locked.isLocked)
    }
}
