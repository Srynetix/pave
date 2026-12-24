// SPDX-License-Identifier: MIT OR Apache-2.0
import Carbon.HIToolbox
import Foundation
import PaveCore

/// Watches macOS's secure input, which hides the keys from the event tap:
/// every shortcut stops, and nothing else says why.
///
/// Polled: macOS sends no notification for it. Pavé can only tell the user,
/// it cannot turn off what another process turned on.
@MainActor
public final class SecureInputMonitor {
    /// Shortcuts became blocked, or work again.
    public var onChange: (() -> Void)?
    public var isBlocking: Bool { state.isBlocking }

    static let interval: TimeInterval = 5
    private var state = SecureInput()
    private var timer: Timer?
    private let isSessionLocked: () -> Bool

    public init(isSessionLocked: @escaping () -> Bool) {
        self.isSessionLocked = isSessionLocked
    }

    public func start() {
        guard timer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = 1
        self.timer = timer
        check()
    }

    private func check() {
        let now = Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9
        guard
            let change = state.observe(
                isOn: IsSecureEventInputEnabled(), sessionLocked: isSessionLocked(), now: now)
        else { return }
        switch change {
        case .blocked:
            Log.info("secure input has stayed on for \(Int(SecureInput.grace)) s: shortcuts are BLOCKED")
        case .released:
            Log.info("secure input released: shortcuts work again")
        }
        onChange?()
    }
}
