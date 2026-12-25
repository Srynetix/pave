// SPDX-License-Identifier: MIT OR Apache-2.0
import Testing

@testable import PaveCore

@Suite struct SecureInputTests {
    let grace = SecureInput.grace

    @Test func aPasswordTypedQuicklyIsNotReported() {
        var input = SecureInput()
        #expect(input.observe(isOn: true, sessionLocked: false, now: 100) == nil)
        #expect(input.observe(isOn: true, sessionLocked: false, now: 100 + grace - 1) == nil)
        #expect(input.observe(isOn: false, sessionLocked: false, now: 100 + grace) == nil)
        // The next hold starts from zero.
        #expect(input.observe(isOn: true, sessionLocked: false, now: 101 + grace) == nil)
        #expect(!input.isBlocking)
    }

    @Test func aLongHoldIsReportedOnceThenReleased() {
        var input = SecureInput()
        _ = input.observe(isOn: true, sessionLocked: false, now: 0)
        #expect(input.observe(isOn: true, sessionLocked: false, now: grace) == .blocked)
        #expect(input.isBlocking)
        #expect(input.observe(isOn: true, sessionLocked: false, now: grace + 5) == nil)
        #expect(input.observe(isOn: false, sessionLocked: false, now: grace + 10) == .released)
        #expect(!input.isBlocking)
        #expect(input.observe(isOn: false, sessionLocked: false, now: grace + 15) == nil)
    }

    @Test func theLockScreenIsNotReported() {
        var input = SecureInput()
        #expect(input.observe(isOn: true, sessionLocked: true, now: 0) == nil)
        #expect(input.observe(isOn: true, sessionLocked: true, now: grace * 10) == nil)
        // Unlocked: the lock screen gets the grace period to let go.
        #expect(input.observe(isOn: true, sessionLocked: false, now: grace * 10 + 1) == nil)
        #expect(input.observe(isOn: true, sessionLocked: false, now: grace * 11 + 1) == .blocked)
        #expect(input.observe(isOn: true, sessionLocked: true, now: grace * 11 + 2) == .released)
    }
}
