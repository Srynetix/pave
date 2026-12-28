# 10. The Dock's menu stays covered until its window is gone

- **Status:** accepted, revises [ADR 4](0004-quick-actions-from-the-dock-menu.md)
- **Date:** 2026-12-28
- **Deciders:** Denis Bourge

## Context and problem statement

ADR 4 gives the Dock 0.3 s to fill its menu, then shows Pavé's menu without quick actions. But
the Dock still opens its own: it waits up to 2 s for a slow app, then shows the menu without the
app's entries. Pavé had stopped looking, so that menu opened uncovered and stayed there until a
click.

Measured on macOS 27.3.1, with an app stopped (`kill -STOP`): the Dock's menu opens after 2.05 s
and stays in full view. Its window also outlives the menu by 15 to 70 ms after it is canceled,
where the mask went away after a fixed frame.

## Decision

1. **Once asked, the menu is waited for** up to 3 s, longer than the Dock itself waits, covered
   all along, then read and closed as usual.
2. **The mask goes when the menu's window is gone**, read from the window list, not after a
   fixed delay; after 1 s at most. A pressed entry gets 0.3 s to close the menu by itself.
3. **The Dock is not asked for an app known to be hung**: Pavé's menu shows at once, without
   quick actions.
4. **One menu at a time**: a right-click while another menu is being read is ignored.

The rules are `DockMenu.opening` and `DockMenu.closing` in `PaveCore`, with their tests.

## Options considered

### Wait under the mask — chosen

Nothing shows, and a slow app still gets its quick actions.

### Show Pavé's menu after 0.3 s, close the Dock's when it opens — rejected

Faster for a slow app, but the Dock's menu would open while Pavé's is in use, and the mask would
cover both, or neither.

## Consequences

1. **The menu of a slow app comes late**, up to about 2 s, the band along the Dock's edge frozen
   meanwhile. A menu slower than 0.3 s is logged, with the app's bundle ID.
2. **An app that hangs just before the right-click** is not known to be hung yet: it is waited for.
