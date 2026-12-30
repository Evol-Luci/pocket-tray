# Pocket Tray architecture

Pocket Tray is a single Omarchy bar widget written in QML, with its pure layout and contrast logic kept in two plain JavaScript files so they can be tested with Node.

## Files

| File | Role |
|---|---|
| `manifest.json` | ID `lucievol.pocket-tray`, kind `bar-widget`, entry point `TrayButton.qml`, default section `centerEnd`, `clonedFrom: "omarchy.tray"`. |
| `TrayButton.qml` | Root widget. Owns the bar icon, on-bar app icons, page state (`favorites`, `full`, `menu`, `context`), settings, hover timers, keyboard navigation, two-pane drawer layout, and auto-sizing popup card. |
| `AppRail.qml` | Recessed `48px` vertical app rail. Displays tray app icons in one column with outset corner badges (urgent dot, neutral muted running pip, opacity-driven star badge) and vertical drag-to-reorder across populated groups. |
| `WidgetShelf.qml` | Lays out hosted bar widgets on a sparse `(row, col)` grid with headings, stars, phantom `GridLayout` track-holders, `+1` drag expansion ring, drag-and-drop, and automatic re-inking on low-contrast transparent bars. |
| `WidgetDrawer.qml` | Layer-shell popup window (derived from Omarchy's `Ui/KeyboardPanel.qml`). Auto-sizes smoothly on both axes (`drawnWidth` + `drawnHeight`), respects `sideReserve` and `lockOrigin`, and briefly takes exclusive keyboard focus when summoned by a hotkey. |
| `TrayIcon.qml` | Draws one tray icon with symbolic-icon recoloring and optional monochrome-until-hover mode. |
| `PocketGlyph.qml` | Renders the bundled monochrome pocket mark for the bar button and drawer header. |
| `pocket-glyph-symbolic.svg` | Vector source for the default bar icon. |
| `EdgeTabs.qml` | Dormant, optional side-tab integration layer (invisible unless compatible companion widgets are installed in the `tray` section). |
| `icons/` | Bundled SVG glyphs used by `EdgeTabs.qml` when optional companion widgets are present. |
| `TrayLayout.js` | Pure logic: entry building, ID normalization, category guessing, placements, layout editing, sparse grid resolution, filtering, keyboard cursor helpers, steady-width state machine, and input sanitization. |
| `AccentInk.js` | Pure contrast-adjustment helper ensuring thin accent marks meet at least `3.5:1` contrast on their surface. |
| `i18n/en.json` | English UI string catalog. |
| `test/layout.test.js` | Node tests for `TrayLayout.js`. |
| `test/edge-tabs.test.js` | Node tests for the optional edge-tab state and artwork validation helpers. |
| `test/accent-ink.test.js` | Node tests running `AccentInk.js` against `test/accent-ink.json`. |
| `test/accent-ink.json` | Shared contrast test vectors for `AccentInk.js`. |
| `preview.png`, `preview.gif` | Static and animated preview assets for README and marketplace listings. |
| `README.md`, `CHANGELOG.md` | User guide and release history. |
| `LICENSE`, `NOTICE.md` | MIT license and upstream attribution notices. |

## Tray entries

`buildTrayEntries` turns Quickshell's `SystemTray.items` into a stable list:

1. Scans at most `MAX_RAW_SCAN` (512) raw items and accepts at most `MAX_TRAY_ITEMS` (64) visible items.
2. Drops items Omarchy already shows elsewhere (LocalSend's empty stub always; Dropbox and Superwhisper when their Omarchy widgets are in the bar layout).
3. Assigns each item a stable key. Numeric per-launch suffixes are removed (`chrome_status_icon_1` becomes `chrome_status_icon`), and normalized duplicates get `#2`, `#3` in registration order (reserving suffix space so keys stay within `MAX_ID_CHARS = 128`). Because StatusNotifierItem provides no persistent per-window ID for identical base IDs without a distinguishing SNI identifier, `#2`/`#3` assignment depends on launch order and surviving instances when duplicates close.

Text from tray apps arrives over D-Bus and is treated as untrusted:

- `clampText` strips ASCII control characters and Unicode bidi controls (`U+200E`, `U+200F`, `U+202A–U+202E`, `U+2066–U+2069`).
- IDs are capped at 128 characters, labels at 256, and tooltips at 512.
- `safeTooltip` also strips angle brackets as defense-in-depth for shared tooltip sinks.
- Persisted settings lists are capped via `asList(..., MAX_LAYOUT_ITEMS)` and `effective()` bounds both group count (`MAX_LAYOUT_GROUPS = 32`), entry count (`MAX_LAYOUT_ITEMS = 256`), and raw array-like iteration (`MAX_RAW_SCAN = 512`) while validating finite non-negative lengths.
- Menu reads are capped (`MAX_MENU_ITEMS = 200`, `MAX_MENU_DEPTH = 8`).
- App-supplied icons are restricted to Quickshell's in-process `image://icon/` and `image://qspixmap/` providers; `TrayIcon.qml` unloads superseded, cleared, and destroyed probe images from its Canvas. Only user-configured `itemOverrides` may use absolute file paths or icon-theme names.

## Placements

Every tray app and hosted widget has one of three placements. The star in the full tray, the `s` key on a focused app, and the star in the right-click *Tray apps* list all advance it one step along the cycle. Widgets use the same helpers with `widgetPins` and `widgetOnTray`.

| Placement | Saved as | Star | Shown in |
|---|---|---|---|
| `in-tray` | in neither list | ☆ | Full tray |
| `in-tray-favorite` | key in `pinned` | ★ `#5AC8FA` | Full tray and favorites card |
| `on-tray` | key in `onTray` | ★ `#30D158` | Full tray and the bar, after the Pocket icon |

`placementOf` reads a placement from the two lists, `nextPlacement` steps the cycle, and `placementPatch` builds the settings change (removing the key from both lists before adding it to one, dropping legacy raw-ID entries, and unhiding when the new placement is visible). If a key sits in both lists, `on-tray` wins.

Older configs without `onTray` keep every starred app in favorites on upgrade.

On-bar apps are drawn by `TrayButton.qml` beside the Pocket icon in full-tray order, using Omarchy's `Style.bar.iconSlot` and `Style.bar.iconSize`. Only the Pocket icon opens the favorites card on hover. Right-clicking an on-bar app opens its menu in Pocket Tray's popup. While a widget is dragged onto the tray, the row steps aside so the whole widget is one drop zone. Attention on an on-bar app shows on its own icon, not on the Pocket icon's dot.

An on-tray widget never leaves the `tray` section. `WidgetShelf.syncBarSlots` lends its module slot from the section's grid to a holder on the bar after the Pocket icon (an `Item` with steady-width cells on a horizontal bar, or a `Column` on a vertical bar), and returns it when the star moves on. Because it is the same widget instance throughout, its services, popouts, and hotkeys keep working and the bar layout never changes. In the full tray, `syncBarSlots` places a still-snapshot stand-in tile (falling back to the widget's name) with the same key, green star, and drag-to-arrange support. Because bar reorder drag handlers are disabled while hosted, moving a widget out of Pocket Tray to another bar section is done with `omarchy bar move <widget-id> --section <target>`.

## Vertical app rail

In the full tray and favorites card, `TrayButton.qml` renders a flush two-pane layout: a recessed `48px` vertical `AppRail.qml` beside the main widget pane (`card.padding` is `0` on those pages so the rail meets the card border cleanly).

- **Inline filter.** Pressing `/` in the full tray opens the inline `filterField` directly under the main header with no extra chrome on the rail.
- **Tiles & outset badges.** Each `30×30` tile centers an `18×18` `TrayIcon` with status badges around the outer corners so they never cover the glyph:
  - Urgent (`Status.NeedsAttention`): `6×6` urgent dot with a `1px` rail-background cutout ring at top-left (`-1, -1`).
  - Running (non-urgent): `3.5×3.5` muted foreground pip (`opacity: 0.45`) at bottom-right (`2, 2`).
  - Star badge (always mounted, opacity-driven to avoid hover binding loops): `10×10` resting when starred, expanding to `13×13` on hover at top-right (`-2, -2`). Light popups fill the pill with the accent color and dark ink (`#0B2533`).
- **Navigation & reorder.** Dragging vertically in `editable` mode reorders apps across populated groups with a `2px` insertion bar and floating ghost in `dragLayer`. A release suppression flag prevents drag completion on the origin tile from triggering click activation. `showStars` decouples star-badge visibility from editability so Favorites allows vertical reordering while hiding stars. Keyboard cursor movement uses `Layout.moveGroupedCursor(..., 1)`.

## Groups

The saved layout is an ordered list of groups:

```js
{ cat: 2,          // tray category 0–3, or -1 for a custom group
  name: "Apps",    // only present once set; "" draws a divider line
  items: ["key", …],
  cells: [{ id: "key", row: 0, col: 0 }, …] } // optional sparse coordinates for widgets
```

Categories follow Quickshell's `SystemTray.Category`: `0` Hardware, `1` System services, `2` Application status, `3` Communications. Default order is Apps, Communication, System, Hardware.

`effective()` merges the saved layout with active items so offline entries retain their slot while only active items are drawn. `TrayLayout.js` exposes `moveItem`, `moveItemToCell`, `renameGroup`, `addGroup`, `shiftGroup`, and `removeGroup`. The active UI exposes group creation, renaming, reordering, and removal for widget groups; app-group creation is intentionally not exposed in the vertical rail while empty app groups are hidden.

Widget groups are saved under `widgetLayout`, with sparse `(row, col)` placement targeting `MAX_WIDGET_COLS = 12` and `MAX_WIDGET_ROWS = 12`:

- **Sparse cells.** `effective(..., { legacyCols: 6, maxCols, maxRows, spans })` preserves saved `cells` coordinates and migrates legacy flat `items` lists with span-aware placement (`TrayLayout.js` defaults `legacyCols` to `4`; `TrayButton.qml` passes `6`).
- **Overflow safety.** If a `12×12` group runs out of free cells, `resolveSpans` places remaining widgets on overflow rows (`row >= maxRows`) rather than dropping them.
- **Phantom track-holders.** `WidgetShelf.qml` keeps empty sparse rows and columns open with invisible `GridLayout` track-holders so gaps and isolated placements survive reflows.
- **Drag expansion & collision resolution.** While dragging, the grid shows a `+1` expansion ring for dropping onto a new adjacent row or column. `moveItemToCell` resolves collisions swap-first when footprints fit, falling back to a BFS nudge to the nearest free cell.

Favorites stores independent persisted layouts under `favoriteLayout` (app rail order) and `favoriteWidgetLayout` (sparse widget grid), seeded from full-tray order until customized. `pointerOverFavorites` includes `shelf.dragging || appRail.dragging` so passive hover-close never dismisses the card mid-drag, and `WidgetDrawer.lockOrigin` freezes the card origin during either drag.

## Auto-sizing drawer

`WidgetDrawer.qml` sizes the popup bottom-up instead of clamping it to fixed dimensions:

- `drawnWidth` and `drawnHeight` animate smoothly toward `contentWidth` and `contentHeight`.
- `sideReserve` accounts for `edgeTabs.reservedSideWidth` when optional edge tabs are active.
- `lockOrigin` freezes the card origin during active drags so expanding the grid never shifts the popup out from under the pointer.
- `mainPane`, `body`, and `widgetFlick` remain effectively visible while `shelfInDrawer` is true so `Bar.qml` never tears down hosted widget instances when switching to a menu page.

## Hosting widgets

Omarchy 4.6 lets a bar widget act as the host of a bar section (`sectionHost`). Pocket Tray hosts the `tray` section. Omarchy's `Bar.qml` still instantiates every widget in that section as a normal shell-managed module slot inside Pocket Tray's `GridLayout`. `WidgetShelf.qml` positions slots through `GridLayout` row, column, span, and margin properties without copying them, and only transfers a slot's parent when lending it to the bar (see Placements). When multiple instances of the same widget are hosted, `assignWidgetIds` assigns deterministic per-instance IDs (`moduleName`, `moduleName#2`, …) clamped to `MAX_ID_CHARS`.

Guidelines for bar widgets hosted inside Pocket Tray:
- Always report a non-zero size when visible.
- Keep backgrounds transparent so popup surfaces show through cleanly.
- Avoid placing interactive controls directly under the top-right corner where Pocket Tray's star badge appears.
- Do not steal left-button drags if you want drag reordering to work smoothly.
- If the widget opens a popout, expose `opened`, `open()`, and `close()` so the drawer keeps its anchor valid while the popout is open.

When a hosted widget opens its own popout, the bar's `traySectionPopoutOpen` flag tells Pocket Tray to keep its drawer mapped, invisible, and click-through until that popout closes.

## Optional edge tabs (dormant)

`TrayLayout.SUITE_APPS` and `EdgeTabs.qml` contain dormant optional integration for future companion widgets. Unless those companion widget IDs are installed in the `tray` section, `edgeTabs.ids` is empty and no tabs, peeks, or artwork loads are rendered. When active, `EdgeTabs` reads only public properties and feature-detected methods on the hosted widget (falling back gracefully to normal grid hosting if missing), passes pointer clicks/scrolls through to the widget, limits artwork URLs to local paths without literal `..` or credential-free HTTPS URLs (`<= 2048` chars), and polls playback position once per second only while a playing peek is open.

## Steady widths

Widgets with live readouts (CPU %, temperatures, fan speeds) change width on every refresh. Pocket Tray lays every hosted widget out by a learned *steady width* and centers the widget inside it (`TrayLayout.steadyStep`, keyed by `widgetKey`):

- Widths round up to `Style.space(8)` steps so minor jitter never shifts neighbors.
- Growth up to `1.5×` the kept width is adopted immediately.
- Larger growth renders immediately to prevent overlap, but is only kept once held for `3 s`.
- Shrinks down to `60%` of the kept width are ignored; drops below `60%` held for `30 s` adopt the smaller width.
- Learned widths are capped at `Style.space(240)`, unless a widget declares a larger `steadyWidth` floor.

`WidgetShelf` learns from real slots only (never stand-ins), clears learned widths when font, scale, or bar orientation changes, and applies them both in the on-bar holder (`WidgetShelf.barLayout`) and inside the full tray / favorites grids.
