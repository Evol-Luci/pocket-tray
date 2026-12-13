# Pocket Tray architecture

Pocket Tray is a single Omarchy bar widget written in QML, with its logic kept in one plain JavaScript file so it can be tested with Node.

## Files

| File | Role |
|---|---|
| `manifest.json` | ID `lucievol.pocket-tray`, kind `bar-widget`, entry point `TrayButton.qml`, default section `centerEnd`, cloned from `omarchy.tray`. |
| `TrayButton.qml` | The root widget. Owns the bar icon, the on-bar app icons beside it, the page state (`favorites`, `full`, `menu`, `context`), settings, hover timers, keyboard navigation and the popup card. |
| `AppGrid.qml` | Grid of tray app icons under editable headings. Handles clicks, scroll forwarding, stars, attention dots and drag-and-drop between groups. |
| `WidgetShelf.qml` | Lays out hosted bar widgets into groups with headings, stars and drag-and-drop. Re-inks widgets when contrast is too low. |
| `WidgetDrawer.qml` | The layer-shell popup window. Takes keyboard focus briefly when it opens so it works when summoned by a hotkey, then releases exclusive focus so clicks on other monitors still work. |
| `TrayIcon.qml` | Draws one tray icon, with symbolic-icon recoloring and the optional monochrome-until-hover mode. |
| `TrayLayout.js` | Pure logic: entry building, ID normalization, category guessing, app placements, layout editing, filtering and grid cursor movement. |
| `i18n/en.json` | English strings, including plural forms. |
| `test/layout.test.js` | Node tests for `TrayLayout.js`. |

## Tray entries

`buildTrayEntries` turns Quickshell's `SystemTray.items` into a stable list:

1. At most 64 items are taken.
2. Items Omarchy already shows elsewhere are dropped (LocalSend's stub always; Dropbox and Superwhisper when their Omarchy widgets are in the bar layout).
3. Each item gets a stable key. Numeric per-launch suffixes are removed (`chrome_status_icon_1` becomes `chrome_status_icon`), and real duplicates get `#2`, `#3`, so several Chromium web apps never collide and favorites survive restarts.

Text from tray apps arrives over D-Bus and is treated as untrusted. Control characters are stripped, labels are capped at 256 characters and tooltips at 512. Menus are limited to 200 items and 8 levels. App-supplied icons are limited to Quickshell's in-process `image://` providers. Only user-set overrides may use `file://`.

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

An on-tray widget never leaves the tray section. `WidgetShelf.syncBarSlots` lends its module slot from the section's grid to a holder on the bar after the Pocket icon (a `Row`, or a `Column` on a vertical bar), and hands it back to the grid when the star moves on. It is the same widget instance throughout, so its services, popouts and hotkeys keep working, and the bar layout never changes. While lent, the slot's own bar reorder drag is turned off, the slot is centered across the bar, and the holder stays visible so the shell never unloads it. In its place in the grid, `syncBarSlots` puts a stand-in tile (`standInComponent`) that looks like a slot to the shelf: same key, module name, host and size. So the widget keeps its group position, its green star and drag-to-arrange in the full tray, and cycling the star there brings the real slot back and drops the stand-in. A drag into another bar section is still the way to take a widget out of Pocket Tray entirely.

## Groups

The saved layout is an ordered list of groups:

```js
{ cat: 2,          // tray category 0–3, or -1 for a group you created
  name: "Apps",    // only present once you set it; "" draws a divider line
  items: ["key", …] }
```

Categories follow Quickshell's `SystemTray.Category`: 0 Hardware, 1 System services, 2 Application status, 3 Communications. The default order is Apps, Communication, System, Hardware. A new app with no saved place is put in a group by its category, or by matching its name against known communication, system and hardware apps.

`effective()` merges the saved layout with what is running now. Each group keeps the full ordered key list, so an app that is offline keeps its slot, but only running apps are drawn. `moveItem`, `renameGroup`, `addGroup`, `shiftGroup` and `removeGroup` return new layouts, which `TrayButton.qml` saves to settings.

Widget groups use the same model, saved under `widgetLayout`.

## Hosting widgets

Omarchy 4.6 lets a bar widget act as the host of a bar section. Pocket Tray hosts the `tray` section. Omarchy's own `Bar.qml` still creates every widget in that section as a normal, shell-managed module slot, inside a `GridLayout` that Pocket Tray provides. `WidgetShelf.qml` arranges that grid only through `GridLayout`'s row, column, span and margin properties. Widgets are never reparented or copied, so their services, popouts and hotkeys keep working.

Consequences for widget authors are written up in the [suite integration contract](../../pocket-suite/docs/tray-integration-contract.md). In short: always have a size above zero, keep the background transparent, avoid the top-right corner where the star sits, don't steal left-button drags, and expose `opened`, `open()` and `close()` if you have a popout.

When a hosted widget opens its own popout, the bar's `traySectionPopoutOpen` flag tells Pocket Tray to keep its drawer mapped, invisible and click-through, until that popout closes, so the popout keeps a valid anchor.
