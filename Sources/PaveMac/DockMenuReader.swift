// SPDX-License-Identifier: MIT OR Apache-2.0
import AppKit
import ApplicationServices
import PaveCore

/// Reads and presses the menu the Dock shows for an app, where the app's quick
/// actions are. No API gives that menu: the Dock is asked to open it on its
/// item (`AXShowMenu`), it is read, then closed, under a `DockMenuMask` that
/// hides it (ADR 0004).
///
/// The Accessibility calls run on their own queue: the Dock may be slow to
/// answer, and no AX call runs on the main thread. Entries may hold window
/// titles: only counts are logged.
@MainActor
final class DockMenuReader {
    /// A menu that takes longer is logged (it usually takes ~40 ms).
    nonisolated static let slowMenu: TimeInterval = 0.3
    private let queue = DispatchQueue(label: "pave.dock-menu")
    private let mask = DockMenuMask()
    /// One menu at a time: the Dock only shows one, and so does the mask.
    private var isBusy = false

    /// The Dock menu of the app with this bundle ID, empty if it has no item.
    /// nil while another menu is open.
    func read(bundleID: String) async -> [DockMenuEntry]? {
        guard !isBusy else { return nil }
        return await masked(bundleID) { Self.withMenu(of: bundleID, pressing: false) { Self.entries(of: $0) } ?? [] }
    }

    /// Presses the entry at `path` (its title, then those of its submenus):
    /// the menu is opened again, as the app only answers its own menu's items.
    func press(bundleID: String, path: [String]) async {
        while isBusy { try? await Task.sleep(for: .milliseconds(20)) }
        let pressed = await masked(bundleID) {
            Self.withMenu(of: bundleID, pressing: true) { menu -> Bool in
                guard let entry = Self.find(path, in: menu) else { return false }
                return AXUIElementPerformAction(entry, kAXPressAction as CFString) == .success
            } ?? false
        }
        Log.info("taskbar: quick action of \(bundleID) \(pressed ? "pressed" : "FAILED")")
    }

    /// Runs `body` on the queue, the band the Dock's menu opens in covered.
    private func masked<T: Sendable>(_ bundleID: String, _ body: @escaping @Sendable () -> T) async -> T {
        isBusy = true
        defer { isBusy = false }
        let item = await onQueue { Self.itemFrame(bundleID) }
        let screens = NSScreen.screens.map(Screens.axFrame)
        let covered =
            if let item, let band = DockMenu.maskedBand(item: item, screens: screens) {
                await mask.cover(band)
            } else { false }
        let result = await onQueue(body)
        if covered { await mask.uncover() }
        return result
    }

    private func onQueue<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: body()) }
        }
    }

    // MARK: - Accessibility

    private nonisolated static func itemFrame(_ bundleID: String) -> Rect? {
        dockItem(bundleID)?.frame
    }

    /// Returns once the menu is off the screen, so that the mask can go.
    private nonisolated static func withMenu<T>(
        of bundleID: String, pressing: Bool, _ body: (AXUIElement) -> T
    ) -> T? {
        guard let item = dockItem(bundleID) else { return nil }
        let asked = AXUIElementPerformAction(item, "AXShowMenu" as CFString)
        // No answer in time is not a refusal: the menu may still open.
        guard asked == .success || asked == .cannotComplete else { return nil }
        let start = DispatchTime.now()
        guard let menu = waitForMenu(of: item, since: start) else {
            Log.info("taskbar: no Dock menu for \(bundleID)")
            return nil
        }
        let opened = elapsed(since: start)
        if opened > slowMenu { Log.info("taskbar: Dock menu of \(bundleID) took \(Int(opened * 1000)) ms") }
        let result = body(menu)
        close(menu, of: item, pressed: pressing)
        return result
    }

    private nonisolated static func waitForMenu(of item: AXUIElement, since start: DispatchTime) -> AXUIElement? {
        while true {
            let menu = children(item).first { role($0) == kAXMenuRole && !children($0).isEmpty }
            switch DockMenu.opening(hasEntries: menu != nil, elapsed: elapsed(since: start)) {
            case .ready: return menu
            case .giveUp: return nil
            case .wait: usleep(10_000)
            }
        }
    }

    private nonisolated static func close(_ menu: AXUIElement, of item: AXUIElement, pressed: Bool) {
        let start = DispatchTime.now()
        while true {
            let isListed = children(item).contains { role($0) == kAXMenuRole }
            switch DockMenu.closing(
                isListed: isListed, isOnScreen: isMenuOnScreen(), pressed: pressed, elapsed: elapsed(since: start))
            {
            case .done: return
            case .cancel: AXUIElementPerformAction(menu, kAXCancelAction as CFString)
            case .wait: break
            }
            usleep(5_000)
        }
    }

    /// Whether a menu of the Dock is still drawn. Its windows belong to a
    /// process of its own, `DockHelper`.
    private nonisolated static func isMenuOnScreen() -> Bool {
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains {
            ($0[kCGWindowLayer as String] as? Int) == Int(CGWindowLevelForKey(.popUpMenuWindow))
                && ($0[kCGWindowOwnerName as String] as? String)?.hasPrefix("Dock") == true
        }
    }

    private nonisolated static func elapsed(since start: DispatchTime) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9
    }

    private nonisolated static func dockItem(_ bundleID: String) -> AXUIElement? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return nil
        }
        let dock = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(dock, 0.5)
        for list in children(dock) {
            for item in children(list) {
                if let url = attribute(item, kAXURLAttribute) as? URL, Bundle(url: url)?.bundleIdentifier == bundleID {
                    return item
                }
            }
        }
        return nil
    }

    private nonisolated static func entries(of menu: AXUIElement) -> [DockMenuEntry] {
        children(menu).filter { role($0) == kAXMenuItemRole }.map { item in
            let mark = attribute(item, kAXMenuItemMarkCharAttribute) as? String
            let submenu = children(item).first { role($0) == kAXMenuRole }
            return DockMenuEntry(
                attribute(item, kAXTitleAttribute) as? String ?? "",
                isEnabled: (attribute(item, kAXEnabledAttribute) as? Bool) ?? true,
                isChecked: !(mark ?? "").isEmpty,
                children: submenu.map(entries(of:)) ?? [])
        }
    }

    private nonisolated static func find(_ path: [String], in menu: AXUIElement) -> AXUIElement? {
        guard let title = path.first,
            let item = children(menu).first(where: { attribute($0, kAXTitleAttribute) as? String == title })
        else { return nil }
        if path.count == 1 { return item }
        return children(item).first { role($0) == kAXMenuRole }.flatMap { find(Array(path.dropFirst()), in: $0) }
    }

    private nonisolated static func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    private nonisolated static func role(_ element: AXUIElement) -> String? {
        attribute(element, kAXRoleAttribute) as? String
    }

    private nonisolated static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
}
