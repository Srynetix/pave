# 9. Pavé warns when secure input blocks its shortcuts

- **Status:** accepted
- **Date:** 2026-12-24
- **Deciders:** Denis Bourge

## Context and problem statement

While a password is typed, macOS turns on secure input: event taps no longer receive the keys.
A process can leave it on by mistake. Every Pavé shortcut then stops, the switcher first, while
the mouse, the taskbar and the `hidutil` remap keep working. Nothing in the menu or the log
said why.

How does the user learn what happened?

## Decision

1. **The menu's warning line and the log say it**, without naming a process.
2. **Only after 20 seconds**, and never while the session is locked: typing a password is
   normal, and the lock screen always holds secure input. The rule is `SecureInput` in
   `PaveCore`, with its tests.
3. **`SecureInputMonitor` polls every 5 seconds**: macOS sends no notification for it. It asks
   `IsSecureEventInputEnabled`.

## Options considered

### Poll and warn — chosen

One cheap call every 5 seconds, no permission, no private function.

### Name the process — rejected

The session dictionary has a `kCGSSessionSecureInputPID`, but on macOS 27.2.1, with secure input
stuck, it followed the frontmost application from one app to the next. The warning would accuse
whatever the user is working in.

### Register the shortcuts with `RegisterEventHotKey` too — rejected

A second path for every shortcut, and it only reports a key press: the switcher and the pickers
need every key and the release of the modifiers, which stay hidden.

### Turn secure input off — rejected

Only the process that turned it on can do that, and it protects passwords.

## Consequences

1. **The user still has to find the process**: quit the apps that ask for passwords one by one,
   or log out.
2. **An app that keeps secure input on by design** (Terminal's Secure Keyboard Entry) is
   reported too: the shortcuts are blocked all the same.
