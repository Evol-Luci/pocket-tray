# Changelog

All notable changes to Pocket Tray are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.2.0] - 2026-12-30

### Added
- Recessed `48px` icon-only vertical app rail (`AppRail.qml`) with hairline group dividers, outset corner badges (urgent dot, muted running pip, opacity-driven star badge), and vertical drag-to-reorder across populated groups.
- Sparse 2D freeform widget grid (`12×12` with automatic overflow rows so no widget is ever lost), phantom `GridLayout` track-holders, `+1` drag expansion ring, and swap-first / BFS-nudge collision resolution.
- Auto-sizing popup drawer (`WidgetDrawer.qml`) animating smoothly on both axes with scroll fallback and origin locking while dragging.
- Independent saved Favorites layouts (`favoriteLayout` and `favoriteWidgetLayout`) separate from the full tray, with hover-close paused during active drags.
- Deterministic per-instance widget IDs (`assignWidgetIds`) for multiple hosted instances of the same widget.
- Dormant, optional edge-tab framework (`EdgeTabs.qml`) for future companion widgets.
- MIT `LICENSE`, `NOTICE.md`, `preview.png`, and `preview.gif` preview assets.

### Changed
- Reworked documentation, `manifest.json` description, and search aliases for standalone Omarchy 4.6+ marketplace publication.
- Removed the legacy unused `AppGrid.qml` component and unused translation keys from `i18n/en.json`.
- Replaced `file:///` examples in `itemOverrides` docs with absolute paths supported by `Quickshell.iconPath`.
- Clarified `omarchy bar move` vs `omarchy bar put` and automatic `omarchy.tray` replacement/restoration via `clonedFrom`.

### Fixed
- Removed the non-functional "New app group" context menu item (empty app groups were hidden by the vertical rail and skipped as drag targets).
- Bounded persisted collection iteration in `TrayLayout.asList`, `TrayLayout.effective`, and `TrayButton.qml` settings reads, including malformed non-finite or oversized array-like lengths.
- Preserved unplaced widgets on overflow rows (`row >= maxRows`) instead of silently dropping them when a `12×12` grid is full.
- Preserved click suppression across drag release in `AppRail.qml` so finishing a drag on the origin tile does not trigger activation.
- Reserved suffix space in `trayKeyFor` and `assignWidgetIds` so long duplicate identifiers keep their `#2` suffix within `MAX_ID_CHARS`.
- Cleared `activeTrayItem` and `activeTrayKey` when closing the tray menu drawer.
- Stripped Unicode bidi control characters in `TrayLayout.clampText`.
- Added explicit `Easing.OutCubic` easing to remaining color/opacity transitions in `AppRail.qml` and `TrayButton.qml`.

## [1.1.0] - 2026-12-13

### Added
- Steady widget widths (`TrayLayout.steadyStep`) so live readouts (CPU %, temperatures, fan speeds) keep steady column and bar-cell widths across refreshes.
- Contrast-adjusted accent ink (`AccentInk.js`) with shared contrast test vectors (`test/accent-ink.json`) so thin accents keep at least `3.5:1` contrast on light and dark themes.
- Opaque bar-color cutout ring on the bar attention dot for transparent bars.
- Shared `PocketGlyph.qml` and `pocket-glyph-symbolic.svg` 2×2 pocket bar mark.

## [1.0.0] - 2026-12-13

### Added
- Initial version-controlled release of Pocket Tray: single bar icon replacing `omarchy.tray`, hover favorites card, full tray drawer, 3-state placement stars (`in-tray`, `in-tray-favorite`, `on-tray`), hosted `tray` section widgets, inline keyboard filter, monochrome-until-hover mode, and per-app hide/menu-on-click settings.
