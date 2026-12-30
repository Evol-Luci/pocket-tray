# Developing Pocket Tray

Pocket Tray has no build step. Edit the QML and JavaScript, sync runtime files into Omarchy's plugin directory, and restart the shell.

## Try a change (local development)

Run these commands from the repository root. Back up any existing installed copy first and abort if the backup fails:

```bash
set -e
DEST="$HOME/.config/omarchy/plugins/lucievol.pocket-tray"
if [ -d "$DEST" ]; then
  mkdir -p "$HOME/.local/share/pocket-backups"
  cp -a "$DEST" "$HOME/.local/share/pocket-backups/lucievol.pocket-tray.bak-$(date +%Y%m%d-%H%M%S)"
fi
rsync -a --delete \
  --exclude .git --exclude docs --exclude test \
  --exclude README.md --exclude CHANGELOG.md \
  --exclude preview.png --exclude preview.gif \
  ./ "$DEST/"
omarchy plugin validate "$DEST"
omarchy restart shell
```

A full shell restart is needed when testing JS/QML changes because `omarchy-shell shell reloadPlugins` reloads from Quickshell's in-memory component cache when `Qt.clearComponentCache` is unavailable.

Omarchy's validator rejects symlinks, so copy files rather than symlinking the checkout. Excluding `docs/`, `test/`, and preview assets keeps the installed plugin limited to runtime and license files (including `LICENSE` and `NOTICE.md`).

## Test

```bash
for t in test/*.test.js; do
  node "$t" || exit 1
done
```

The suites cover:
- `test/layout.test.js`: entry building and deduplication, ID normalization and suffix-safe truncation, category guessing, placements, bidi/control-char stripping, malformed/oversized array-like bounds, filtering, grid cursor movement, layout edits, sparse 2D grid helpers, overflow placement, span-aware legacy migration, deterministic multi-instance widget IDs (`assignWidgetIds`), independent Favorites layouts, and steady-width rules.
- `test/edge-tabs.test.js`: dormant optional edge-tab state and artwork URL validation helpers.
- `test/accent-ink.test.js`: accent contrast calculation against shared vectors in `test/accent-ink.json`.

Keep new pure logic in `TrayLayout.js` or `AccentInk.js` so it remains testable outside Quickshell.

## Visual & real-bar check

```bash
omarchy agent look plugin ~/.config/omarchy/plugins/lucievol.pocket-tray
```

Verify on a live bar (without requiring any companion apps):

- Enabling Pocket Tray replaces `omarchy.tray` in place; removing it restores `omarchy.tray`.
- Favorites hover card, full tray, and right-click menu open and close cleanly.
- Star cycling (`in-tray` → `in-tray-favorite` → `on-tray` → `in-tray`) works for both apps and widgets; green apps and widgets work on the bar, keep their order, and return cleanly when cycled.
- Dragging a rail icon and releasing over its origin tile commits the reorder without triggering click activation.
- Sparse freeform widget placement (gaps, isolated icons, `+1` expansion ring, overflow rows beyond 12×12) and auto-sizing drawer growth/shrink work on both axes.
- Independent Favorites rearranging saves separate app rail order and sparse widget grid, hides headers and stars, and keeps hover-close paused while dragging.
- Switch the bar between horizontal and vertical with items pinned on the bar.
- Hosted widgets with live readouts hold steady widths across refreshes without shifting neighbors.
- Keyboard navigation works: arrows / `h j k l`, `/`, `Enter` / `Space`, `Shift+Enter` / `m`, `s`, `Tab` / `Shift+Tab`, `Escape`.
- Light and dark themes keep blue/green stars and the attention dot clearly legible; transparent bars over bright/dark wallpapers re-ink hosted widgets cleanly.
- Hosted widget popouts opened from inside the tray remain anchored.
- Multi-monitor clicks on another monitor close the tray cleanly.
- Moving a hosted widget back to another section works with `omarchy bar move <widget-id> --section right`.

## Conventions

- Every `Text` element displaying app or widget text uses `textFormat: Text.PlainText`.
- Pass untrusted dynamic tooltip strings through `TrayLayout.safeTooltip(...)`.
- Animations use `Style.duration(ms)` and `Style.easeOut` (or `Easing.OutCubic` for simple fades/color transitions).
- Bind to Quickshell services; avoid unconditional idle polling timers.
- Add new user-facing strings to `i18n/en.json`.

## Before a release

- [ ] All suites in `test/*.test.js` pass (`|| exit 1`)
- [ ] `omarchy plugin validate` and `/usr/lib/qt6/bin/qmllint --bare -s *.qml` exit 0
- [ ] Marketplace `compat-check.js` and `security-baseline-analysis.mjs` pass cleanly
- [ ] Root `preview.png`, `preview.gif`, `LICENSE`, `NOTICE.md`, `CHANGELOG.md`, and `manifest.json` are current
- [ ] Zero links to private or unreleased repositories
- [ ] Clean-install and live-bar checks above completed (with no companion apps required)
- [ ] Version bumped in `manifest.json` and matching release tag published

## Licensing

Pocket Tray is licensed under the MIT License ([LICENSE](../LICENSE)), with upstream attributions in [NOTICE.md](../NOTICE.md).
