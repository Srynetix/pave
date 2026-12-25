// SPDX-License-Identifier: MIT OR Apache-2.0
/// Whether macOS's secure input keeps the keys from Pavé.
///
/// Secure input hides the keyboard from event taps while a password is typed.
/// A process that forgets to turn it off silently kills every shortcut. Pure:
/// PaveMac says when it is on; this says when it is worth a warning.
public struct SecureInput: Equatable, Sendable {
    public enum Change: Equatable, Sendable {
        case blocked, released
    }

    /// Typing a password is normal: only a longer hold (seconds) is reported.
    public static let grace: Double = 20

    /// Shortcuts have been blocked for long enough to warn.
    public private(set) var isBlocking = false
    private var onSince: Double?

    public init() {}

    /// `now` is in seconds, on any clock that never goes back. A locked
    /// session counts as off: the lock screen always turns secure input on.
    public mutating func observe(isOn: Bool, sessionLocked: Bool, now: Double) -> Change? {
        guard isOn, !sessionLocked else {
            onSince = nil
            guard isBlocking else { return nil }
            isBlocking = false
            return .released
        }
        let since = onSince ?? now
        onSince = since
        guard !isBlocking, now - since >= Self.grace else { return nil }
        isBlocking = true
        return .blocked
    }
}
