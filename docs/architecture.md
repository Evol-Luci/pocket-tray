# Pocket Tray architecture

Pocket Tray is a single Omarchy bar widget written in QML, with its logic kept in one plain JavaScript file so it can be tested with Node.

## Files

| File | Role |
|---|---|
| `manifest.json` | ID `lucievol.pocket-tray`, kind `bar-widget`, entry point `TrayButton.qml`, default section `centerEnd`, cloned from `omarchy.tray`. |
| `TrayButton.qml` | The root widget. Owns the bar icon, the on-bar app icons beside it, the page state (`favorites`, `full`, `menu`, `context`), settings, hover timers, keyboard navigation, the two-pane Concept 1B drawer layout and the auto-sizing popup card. |
| `AppRail.qml` | Concept 1B recessed `48px` vertical rail nested beside `EdgeTabs`. Displays tray app icons in one clean column with outset corner badges (urgent dot, neutral muted running pip, opacity-driven star badge) and vertical drag-to-reorder across groups. |
| `AppGrid.qml` | Legacy multi-column grid of tray app icons under editable headings (kept for reference/standalone reuse). |
| `WidgetShelf.qml` | Lays out hosted bar widgets on a sparse `(row, col)` grid with headings, stars, phantom `GridLayout` track-holders, `+1` drag expansion ring and drag-and-drop. Re-inks widgets when contrast is too low. |
| `EdgeTabs.qml` | The Pocket apps' tabs beside the card and the peek that slides out of one. Reports `reservedSideWidth` for the popup drawer. |
| `icons/` | Copies of the Pocket apps' pocket glyphs (plugins can't share files). |
| `WidgetDrawer.qml` | The layer-shell popup window. Auto-sizes smoothly on both axes (`drawnWidth` + `drawnHeight`), respects `sideReserve` for edge tabs and `lockOrigin` while dragging, and briefly takes exclusive keyboard focus when summoned by a hotkey. |
| `TrayIcon.qml` | Draws one tray icon, with symbolic-icon recoloring and the optional monochrome-until-hover mode. |
| `TrayLayout.js` | Pure logic: entry building, ID normalization, category guessing, app placements, layout editing, filtering and grid cursor movement. |
| `i18n/en.json` | English strings, including plural forms. |
| `test/layout.test.js` | Node tests for `TrayLayout.js`. |

## Tray entries

`buildTrayEntries` turns Quickshell's `SystemTray.items` into a stable list:

1. At most 64 items are taken.
2. Items Omarchy already shows elsewhere are dropped (LocalSend's stub always; Dropbox and Superwhisper when their Omarchy widgets are in the bar layout).
3. Each item gets a stable key. Numeric per-launch suffixes are removed (`chrome_status_icon_1` becomes `chrome_status_icon`), and normalized duplicates get `#2`, `#3` in registration order. That prevents collisions within a session and keeps favorites working for unique apps across restarts; however, because StatusNotifierItem provides no persistent per-window ID when multiple apps share an identical base ID without a distinguishing SNI identifier, their `#2`/`#3` assignment depends on launch order across restarts.

Text from tray apps arrives over D-Bus and is treated as untrusted. Control characters are stripped, IDs are clamped to 128 characters, labels to 256 characters and tooltips to 512. Model reads are bounded at the source (`MAX_TRAY_ITEMS = 64`, `MAX_MENU_ITEMS = 200`), menus are limited to 8 levels, and saved layouts are capped at 32 groups and 256 entries. App-supplied icons are limited to Quickshell's in-process `image://icon/` and `image://qspixmap/` providers; `TrayIcon.qml` unloads superseded, cleared, and destroyed probe images from its Canvas. Only user-set overrides may use `file://`.

## Placements

Every tray app and hosted widget has one of three placements. The star in the full tray, the `s` key on a focused app, and the star in the right-click *Tray apps* list all move it one step along the cycle. Widgets use the same functions with `widgetPins` and `widgetOnTray`.

| Placement | Saved as | Star | Shown in |
|---|---|---|---|
| `in-tray` | in neither list | ☆ | Full tray |
| `in-tray-favorite` | key in `pinned` | ★ `#5AC8FA` | Full tray and favorites card |
| `on-tray` | key in `onTray` | ★ `#30D158` | Full tray and the bar, after the Pocket icon |

`placementOf` reads a placement from the two lists, `nextPlacement` steps the cycle, and `placementPatch` builds the settings change. A patch always removes the app from both lists before adding it to one, drops legacy raw-ID entries for it, and unhides it when the new placement is visible. If a key is in both lists, `on-tray` wins.

Older configs have no `onTray` list, so nothing moves on upgrade: starred apps stay favorites.

On-bar apps are drawn by `TrayButton.qml` in a row after the Pocket icon (a column on a vertical bar), in full-tray order, at Omarchy's `Style.bar.iconSlot` and `Style.bar.iconSize`, with the bar tooltip, just like Omarchy's own tray. Only the Pocket icon opens the favorites card on hover. A right-click opens the app's menu in Pocket Tray's popup, and Back closes it. While a widget is being dragged onto the tray, the row steps aside so the whole widget is one drop zone. Attention on an on-bar app shows on its own icon, not on the Pocket icon's dot.

An on-tray widget never leaves the tray section. `WidgetShelf.syncBarSlots` lends its module slot from the section's grid to a holder on the bar after the Pocket icon (an `Item` with steady-width cells on a horizontal bar, or a `Column` on a vertical bar), and hands it back to the grid when the star moves on. It is the same widget instance throughout, so its services, popouts and hotkeys keep working, and the bar layout never changes. While lent, the slot's own bar reorder drag is turned off, the slot is centered across the bar, and the holder stays visible so the shell never unloads it. In its place in the grid, `syncBarSlots` puts a stand-in tile (`standInComponent`) that captures a widget snapshot (falling back to the widget's name) and looks like a slot to the shelf: same key, module name, host and size. So the widget keeps its group position, its green star and drag-to-arrange in the full tray, and cycling the star there brings the real slot back and drops the stand-in. A drag into another bar section is still the way to take a widget out of Pocket Tray entirely.

## App rail (Concept 1B)

In the full tray and favorites card, `TrayButton.qml` replaces the stacked app grid with a flush two-pane layout: a recessed `48px` vertical `AppRail.qml` nested against the edge where `EdgeTabs` attach (`railOnLeft` tracks `edgeTabs.onLeft`), and the main widget pane filling the remaining width (`card.padding` is `0` on those pages so the rail meets the card border cleanly).

- **Inline filter.** Pressing `/` in the full tray still toggles the inline `filterField` directly under the main header with no extra chrome on the sidebar.
- **Tiles & outset badges.** Each `30×30` tile centers an `18×18` `TrayIcon` and places status badges around its outer corners so they never overlap the glyph:
  - Urgent (`Status.NeedsAttention`): `6×6` urgent dot with a `1px` rail-background cutout ring at top-left (`-1, -1`).
  - Running (non-urgent): `3.5×3.5` neutral muted `foreground` pip (`opacity: 0.45`) at bottom-right (`2, 2`).
  - Star badge (always mounted, opacity-driven to avoid hover binding loops): `10×10` resting when starred, expanding to `13×13` on hover at top-right (`-2, -2`) with an expanded hit area. Light popups fill the pill with `favoriteAccent`/`barAccent` and dark ink.
- **Navigation & reorder.** Dragging vertically in `editable` mode reorders apps across groups with a `2px` horizontal insertion bar and floating ghost in `dragLayer`. `showStars` decouples star-badge visibility from drag editability so Favorites allows vertical app reordering while keeping stars hidden (`showStars: root.drawer`). Keyboard cursor movement uses `Layout.moveGroupedCursor(..., 1)` for the single-column rail.

## Groups

The saved layout is an ordered list of groups:

```js
{ cat: 2,          // tray category 0–3, or -1 for a group you created
  name: "Apps",    // only present once you set it; "" draws a divider line
  items: ["key", …],
  cells: [{ id: "key", row: 0, col: 0 }, …] } // optional sparse coordinates for widgets
```

Categories follow Quickshell's `SystemTray.Category`: 0 Hardware, 1 System services, 2 Application status, 3 Communications. The default order is Apps, Communication, System, Hardware. A new app with no saved place is put in a group by its category, or by matching its name against known communication, system and hardware apps.

`effective()` merges the saved layout with what is running now. Each group keeps the full ordered key list, so an app that is offline keeps its slot, but only running apps are drawn. `moveItem`, `moveItemToCell`, `renameGroup`, `addGroup`, `shiftGroup` and `removeGroup` return new layouts, which `TrayButton.qml` saves to settings.

Widget groups use the same model, saved under `widgetLayout`, with sparse `(row, col)` placement bounded by `MAX_WIDGET_COLS = 12` and `MAX_WIDGET_ROWS = 12`:

- **Sparse cells.** `effective(..., { legacyCols: 6, maxCols, maxRows, spans })` preserves saved `cells` coordinates and upgrades legacy flat `items` lists with span-aware placement (`TrayLayout.js` defaults `legacyCols` to `4`; `TrayButton.qml` passes `6`).
- **Phantom track-holders.** `WidgetShelf.qml` keeps empty sparse rows and columns open using invisible `GridLayout` track-holders so gaps and custom positions survive reflows.
- **Drag expansion & collision resolution.** While dragging, the grid exposes a `+1` expansion ring so widgets can be dropped into a new adjacent row or column. `moveItemToCell` resolves collisions swap-first when footprints fit, falling back to a BFS nudge to the nearest free cell.

Favorites keeps its own independent persisted layouts under `favoriteLayout` (app rail order) and `favoriteWidgetLayout` (sparse `(row, col)` widget grid), seeded from Full Tray order until customized. In Favorites mode, `WidgetShelf.qml` and `AppRail.qml` enable drag reordering, the sparse grid overlay, and the `+1` expansion ring while keeping group headers, empty drop boxes, and star badges hidden. `pointerOverFavorites` includes `shelf.dragging || appRail.dragging` so passive hover-close never dismisses the card mid-drag, and `WidgetDrawer.lockOrigin` freezes the card origin during either drag.

## Auto-sizing drawer

`WidgetDrawer.qml` sizes the popup bottom-up instead of clamping the full tray and favorites card to fixed widths/heights:

- `drawnWidth` and `drawnHeight` animate smoothly toward `contentWidth` and `contentHeight` as content changes; `EdgeTabs` tracks `card.drawnWidth` so tabs stay welded to the card edge.
- `sideReserve` passes `edgeTabs.reservedSideWidth` so the drawer never crowds its tabs or peek against a screen edge.
- `lockOrigin` freezes the card origin during `shelf.dragging || appRail.dragging` so expanding the grid with the `+1` drop ring or dragging apps never shifts the surface out from under the pointer.
- `mainPane`, `body` and `widgetFlick` stay effectively visible while `shelfInDrawer` is true so `Bar.qml` never tears down hosted widget instances when switching to a menu page.

## Hosting widgets

Omarchy 4.6 lets a bar widget act as the host of a bar section. Pocket Tray hosts the `tray` section. Omarchy's own `Bar.qml` still creates every widget in that section as a normal, shell-managed module slot, inside a `GridLayout` that Pocket Tray provides. `WidgetShelf.qml` arranges that grid only through `GridLayout`'s row, column, span and margin properties. Widgets are never copied, and the only time one changes parent is when its slot is lent to the bar (see Placements), so their services, popouts and hotkeys keep working. When multiple instances of the same widget are hosted, `assignWidgetIds` maps each unique `widgetKey` to a deterministic per-instance ID (`moduleName`, `moduleName#2`, …), keeping existing single-instance settings unchanged while allowing independent placement, ordering, and stand-ins. The Pocket apps' slots are lent to their tabs the same way (next section).

## Edge tabs

`TrayLayout.SUITE_APPS` lists the widgets that get a tab instead of a place in the grid, in tab order. The pure parts (state, how far a tab sticks out, glyph, side, where the peek goes) are in `TrayLayout.js` too.

- **Slots.** `WidgetShelf.slots` leaves the suite's slots out, so groups, favorites and cells never see them. `targetFor` sends each to its holder in `EdgeTabs`, or to the bar if its ID is in `widgetOnTray`. The saved `widgetLayout` and `widgetPins` keep their IDs untouched, so an older Pocket Tray finds them where they were.
- **Never unloaded.** The holders are always visible, like the rest of the shelf, and `EdgeTabs` moves with the shelf between `parked` and the drawer (`WidgetDrawer.edgeLayer`). A holder is only see-through and disabled. Don't give it, or anything above it, `visible: false`.
- **Clicks.** The tab draws the glyph itself and passes presses to the widget's own `WidgetButton.triggerPress`, and scrolls to `wheelMoved`. So a tab does what the widget does, wherever its slot is, and the plain tooltip never shows. The widget's own panel is anchored to its slot in the tab.
- **Data.** Omarchy gives a plugin only its own service (`shell.serviceFor` returns null for another plugin's ID). `EdgeTabs` reads public properties of the hosted widget instead, and feature-detects callable methods on its public `service` (and on the widget's bar button) before invoking them. From Pocket HiFi: `isRunning`, `isPlaying`, `hasTrack`, `trackTitle`, `trackArtist`, `artUrl`, `qualitySpec`, `qualityBadge`, `trackLength`, `trackPosition`. From Pocket TV: `hasPlayer`, `playing`, `hasMedia`, `title`, `channel`, `artUrl`, `duration`, `position`, `canSeek`. From Pocket Cam: `camState`, `lineText`, `line.error`. Renaming one of these in an app disables or hides the corresponding tab control and falls back gracefully to ordinary widget hosting if a suite app lacks the expected edge-tab interface. A Cam state the tray doesn't know shows as unknown, never as on air.
- **Input.** While hovering (`passive`), the drawer's input mask is the card plus `EdgeTabs.hitRects`: each tab and the open peek. Everything between stays click-through.
- **Time.** The players are asked for their position once a second, only while a peek is open over something playing.

## Steady widths

Widgets with live readouts (CPU %, temperatures, fan speeds) change width on every refresh. Laid out by their live width they would move every neighbour each time, so Pocket Tray lays every hosted widget out by a *steady width* and centres the widget inside it. Nothing here knows about any particular widget: it learns from the width each one reports, so a newly added widget is covered too.

`TrayLayout.steadyStep` keeps one small state per bar entry (`widgetKey`, so two instances of a widget learn apart):

- Widths are rounded up to `Style.space(8)`, so jitter inside a step never moves anything.
- Growth up to 1.5× the kept width is kept at once: that is a readout getting longer (9 % to 100 %), and readouts flip back and forth faster than any hold could confirm.
- Bigger growth shows at once, so nothing overlaps, but is kept only once it has held for 3 s. A one-frame spike shifts once and comes back.
- A drop to within 60 % of the kept width is a readout getting shorter and is ignored. A drop below that lasting 30 s is a change of mode (a player going idle), and the kept width follows it.
- What is kept is capped at `Style.space(240)`. A widget may declare its own widest normal width as `steadyWidth`, which is a floor.

`WidgetShelf` learns from real slots only (never stand-ins), whenever a slot's `widgetWidth` or visibility changes, and once a second while a hold or a drop is being timed. The learned widths are kept for the session and cleared when the font, the scale or the bar's orientation changes.

Where it is used:

- **On the bar**, lent widgets sit in an `Item` rather than a `Row`. `WidgetShelf.barLayout` stacks one cell per widget at its steady width (zero for a hidden, empty or leaving slot) and `TrayButton` places each slot in its cell, centred. Pocket Tray's own width is the sum of the cells, so the Pocket icon and on-bar apps hold still. A vertical bar keeps its `Column`.
- **In the full tray and favorites card**, the column count, spans and stand-in tiles use steady widths, and each slot's left and right margins centre it in its cell and fill exactly the columns it spans. Every grid column is then `colWidth` wide (measured between whole-pixel boundaries) whatever it holds, so a readout growing never resizes columns under other groups. The one exception is a widget wider than the whole tray, which overflows its row. Drag hit-testing and the drop marker use the widget's steady width, not its live width.

Consequences for widget authors are written up in the [suite integration contract](https://github.com/Evol-Luci/pocket-suite/blob/main/docs/tray-integration-contract.md). In short: always have a size above zero, keep the background transparent, avoid the top-right corner where the star sits, don't steal left-button drags, and expose `opened`, `open()` and `close()` if you have a popout.

When a hosted widget opens its own popout, the bar's `traySectionPopoutOpen` flag tells Pocket Tray to keep its drawer mapped, invisible and click-through, until that popout closes, so the popout keeps a valid anchor.
