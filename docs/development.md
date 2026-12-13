# Developing Pocket Tray

Pocket Tray has no build step. Edit the QML and JavaScript, copy the folder into Omarchy's plugin directory, and reload.

## Try a change

```bash
rsync -a --delete --exclude docs --exclude test ./ ~/.config/omarchy/plugins/lucievol.pocket-tray/
omarchy plugin validate ~/.config/omarchy/plugins/lucievol.pocket-tray
omarchy-shell shell reloadPlugins
```

Omarchy's validator rejects symlinks, so copy the files rather than linking the folder. Leaving `docs/` and `test/` out keeps the installed plugin to the files it needs at runtime.

## Test

```bash
node test/layout.test.js
```

The tests cover `TrayLayout.js`: entry building and deduplication, ID normalization, category guessing, app placements, filtering, grid cursor movement, every layout edit, and the steady-width rules (rounding, spikes, holds, mode-change shrink, floors and caps).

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

- [ ] `node test/layout.test.js` passes
- [ ] `omarchy plugin validate` passes on the installed copy
- [ ] Real-bar checks above done
- [ ] Version bumped in `manifest.json`

## Housekeeping

As of December 2026 this folder is not a Git repository and has no `LICENSE`. Both are worth adding before publishing, to match Pocket HiFi and Pocket TV.
