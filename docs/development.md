# Developing Pocket Tray

Pocket Tray has no build step. Edit the QML and JavaScript, copy the folder into Omarchy's plugin directory, and reload.

## Try a change

```bash
rsync -a --delete --exclude .git --exclude docs --exclude test ./ ~/.config/omarchy/plugins/lucievol.pocket-tray/
omarchy plugin validate ~/.config/omarchy/plugins/lucievol.pocket-tray
omarchy restart shell
```

It has to be a restart. The shell notices the copied files and reloads its plugins by itself, and `omarchy-shell shell reloadPlugins` does the same, but both build them again from the QML and JavaScript already in memory: `reloadPlugins` in Omarchy's `shell.qml` only clears that cache if `Qt.clearComponentCache` exists, and it doesn't. Tested in December 2026.

To be able to go back, first copy the installed folder somewhere outside `~/.config/omarchy/plugins`:

```bash
mkdir -p ~/.local/share/pocket-backups && cp -a ~/.config/omarchy/plugins/lucievol.pocket-tray ~/.local/share/pocket-backups/lucievol.pocket-tray.bak-$(date +%Y%m%d-%H%M%S)
```

Omarchy's validator rejects symlinks, so copy the files rather than linking the folder. Leaving `docs/` and `test/` out keeps the installed plugin to the files it needs at runtime.

## Test

```bash
for t in test/*.test.js; do node "$t"; done
```

The tests cover `TrayLayout.js`: entry building and deduplication, ID normalization, category guessing, app placements, filtering, grid cursor movement, every layout edit, and the steady-width rules (rounding, spikes, holds, mode-change shrink, floors and caps). `edge-tabs.test.js` covers the Pocket apps' tabs, and that saved layouts keep them. `accent-ink.test.js` covers the accent colors.

Keep new logic in `TrayLayout.js` where you can, so it stays testable outside Quickshell.

## Visual check

```bash
omarchy agent look plugin ~/.config/omarchy/plugins/lucievol.pocket-tray
```

Check on a real bar as well:

- Hover card, full tray and right-click menu open and close cleanly.
- An app's star cycles uncolored, blue, green. Green apps appear on the bar after the Pocket icon, in full-tray order, and click, right-click, middle-click and scroll there. Hovering them shows the bar tooltip, not the favorites card.
- A widget's star cycles the same way. A green widget moves onto the bar and keeps working (Pocket HiFi and Pocket TV popouts open from it and stay anchored). Its stand-in tile keeps its place and green star in the full tray, and that star sends it back. `omarchy bar` layout is unchanged throughout.
- Switch the bar between horizontal and vertical with items on the bar.
- Put a widget with a live readout (System Stats) on the bar and leave the full tray open: across refreshes, the Pocket icon, the widgets after it, and the columns in every group of the full tray stay put. A brief spike may shift once and come back; growth that holds shifts once and then stays.
- Pocket HiFi, TV and Cam are tabs, not grid widgets. Closed, open or paused, and live tabs differ in length; the stitch shows only while live; a hidden camera picture is never green.
- A peek opens on hover, joined to its tab, and the favorites card stays open while the pointer is on it. Leaving closes both. Seek, previous, play and next work; clicking a tab does what the widget did.
- Switch a Pocket app on the bar and back in the right-click menu: its panel opens from the bar, then from the tab again.
- With the Pocket icon near the left edge of the screen, the tabs are on the card's right.
- On a light and a dark theme, blue and green stars are both easy to tell apart.
- Dragging apps and widgets between groups, renaming and removing groups.
- A transparent bar over a bright and a dark wallpaper (widget re-inking).
- Pocket HiFi and Pocket TV popouts opened from inside the tray stay anchored.
- A multi-monitor setup: clicks on the other monitor still close the tray.

## Conventions

- Every text element showing app or widget text uses `textFormat: Text.PlainText`.
- Animations use `Style.duration(ms)` and `Style.easeOut`.
- Bind to Quickshell services. Don't poll.
- New strings go in `i18n/en.json`. There are no other languages yet.

## Before a release

- [ ] All of `test/*.test.js` pass
- [ ] `omarchy plugin validate` passes on the installed copy
- [ ] Real-bar checks above done
- [ ] Version bumped in `manifest.json`

## Housekeeping

As of December 2026 this repository has no `LICENSE`. It is worth adding before publishing, to match Pocket HiFi and Pocket TV.
