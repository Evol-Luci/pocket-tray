# Pocket Tray

![Pocket Tray full tray with recessed vertical app rail and sparse 2D widget grid](preview.png)

A tidier system tray for the [Omarchy](https://omarchy.org) bar. Pocket Tray replaces Omarchy's built-in `omarchy.tray` in place (`clonedFrom: "omarchy.tray"`), folding running tray apps and any bar widgets you move into the `tray` section behind one icon: hover for a favorites card, click for the full arrangeable tray, and pin the items you reach for most right onto the bar beside it.

| | |
|---|---|
| Plugin ID | `lucievol.pocket-tray` |
| Kind | Bar widget (pure QML/JS, no build step) |
| Version | 1.2.0 |
| Default bar section | `centerEnd` |
| Requirements | Omarchy 4.6+ shell (`sectionHost` support) |
| License | [MIT](LICENSE) (see also [NOTICE.md](NOTICE.md)) |
| Based on | Omarchy's built-in `omarchy.tray` |

## In action

![Pocket Tray walkthrough: hover favorites drag, full tray sparse grid expansion, and an early preview of optional companion edge-tab peeks](preview.gif)

## What it does

- **One icon in the bar.** Hover to see your favorites. Click for the full tray. Right-click for the menu. An accent dot appears when a hidden or in-tray app needs attention.
- **Three places for every app and widget.** Each star cycles through where the item lives:

  | Star | Placement | Where it shows |
  |---|---|---|
  | ☆ uncolored | `in-tray` | Full tray only: tucked away but one click from reach |
  | ★ blue | `in-tray-favorite` | Also in the favorites card on hover |
  | ★ green | `on-tray` | Right on the bar, beside the Pocket Tray icon |

  On-bar items work just like normal bar items: click, right-click for the menu, middle-click, scroll. On-bar tray apps keep their full-tray order, and on-bar widgets keep their `tray` section order. Every on-bar item retains its place and green star in the full tray — for a hosted widget, that slot holds a still snapshot refreshed when displayed (falling back to the widget's name if unavailable), so cycling its star returns it cleanly.

  The star only changes placement inside Pocket Tray. To move a hosted widget back to a regular bar section, use `omarchy bar move <widget-id> --section right`.
- **Icon-only vertical app rail.** In the full tray and favorites card, tray apps sit in a recessed `48px` vertical rail separated by subtle hairline dividers. Status badges sit on the outer corners (urgent dot, muted running pip, opacity-driven star badge) so they never cover an icon, and dragging vertically reorders apps across populated groups in the full tray or independently in favorites.
- **Widgets live here too.** Any bar widget moved into the `tray` section is hosted inside Pocket Tray as a real, working bar widget on a **sparse 2D freeform grid** (up to 12×12 before overflowing to additional rows so nothing is ever lost). Leave gaps, isolate icons, or drag onto the `+1` expansion ring to grow the grid; collisions swap first or nudge smoothly to the nearest free cell.
- **Auto-sizing drawer.** The popup grows and shrinks smoothly on both axes to fit your icons and widgets, with scroll fallback if content exceeds the screen height.
- **Independently arrangeable favorites.** Favorites keeps its own saved app rail order (`favoriteLayout`) and sparse widget grid (`favoriteWidgetLayout`) separate from the full tray, with headers and star badges hidden and hover-close paused while dragging.
- **Steady widths.** Hosted widgets with live readouts (CPU %, temperatures, fan speeds) keep a steady cell width so refreshes don't shift neighboring widgets.
- **Keyboard friendly.** In the full tray, arrow keys (or `h`/`j`/`k`/`l`) move between tray apps, `/` opens the inline app filter, `Enter`/`Space` activates, `Shift+Enter` or `m` opens the app's menu, `s` cycles placement, `Tab`/`Shift+Tab` switches neighboring shell panels, and `Escape` closes the filter or tray.
- **Readable on any theme.** Symbolic and flat single-color icons are recolored to match the theme. Colored icons keep their colors, or stay gray until hovered with *Monochrome icons*. Hosted widgets are re-inked when a transparent bar would reduce contrast against the popup.
- **Per-app controls & less clutter.** Hide apps you never use, or force a left click to open an app's menu. Skips LocalSend's empty tray stub, and skips Dropbox or Superwhisper tray icons when their Omarchy bar widgets are already present.

## Using it

| On the bar icon | Result |
|---|---|
| Hover | Favorites card |
| Left click | Full tray |
| Right click | Menu: open full tray, new widget group, *Show tray apps*, *Monochrome icons*, and the *Tray apps* list (hide apps, left-click-opens-menu, or cycle placement with each star) |

| On an app icon | Result |
|---|---|
| Left click | Activate the app, or open its menu if set for this app (or required by menu-only/AppIndicator items) |
| Right click | The app's own menu |
| Middle click | The app's secondary action |
| Scroll | Sent to the app when the rail isn't scrolling |
| Drag (full tray or favorites) | Reorder vertically in the app rail (across populated groups in full tray, or independently in favorites) |
| Star (full tray) | Cycle full tray only → favorites → on the bar → full tray only |

| On a hosted widget | Result |
|---|---|
| Drag (full tray or favorites) | Place on any sparse grid cell or `+1` edge ring (full tray and favorites save independently) |
| Star (full tray) | Cycle full tray only → favorites → on the bar → full tray only |

### Moving widgets into Pocket Tray

Use `omarchy bar move` to move an existing bar widget into the `tray` section (`omarchy bar put` only adds a widget that isn't already on the bar):

```bash
omarchy bar move omarchy.clock --section tray
```

## Requirements & external dependencies

- **Omarchy 4.6 shell or newer** (provides `sectionHost` support used to host widgets in the `tray` section).
- **No extra runtime binaries or packages required.** Pocket Tray is pure QML/JavaScript and uses only Omarchy's built-in shell APIs (`Util.execArgv` invokes Omarchy's `omarchy-tray-context-menu` helper when a tray app lacks a D-Bus menu).
- **Network behavior:** Pocket Tray makes no background network requests for its standalone tray and widget features. Hosted bar widgets retain their own network behavior. Optional media integrations (dormant unless compatible widgets are installed) can load artwork from local files or HTTPS URLs when a preview peek is displayed.
- **Node.js** is needed only to run the unit tests in `test/`.

## Install

Install from Git via Omarchy's plugin CLI:

```bash
omarchy plugin add https://github.com/Evol-Luci/pocket-tray.git --enable
```

Because `manifest.json` declares `clonedFrom: "omarchy.tray"`, enabling Pocket Tray automatically replaces Omarchy's built-in tray in place. To move Pocket Tray to a different bar section afterwards:

```bash
omarchy bar move lucievol.pocket-tray --section centerEnd
```

For local development from a checkout, see [Development](docs/development.md).

## Uninstall / Remove

If you want any hosted widgets placed in another section first, move them out before removing Pocket Tray:

```bash
omarchy bar move omarchy.clock --section right
```

Then remove the plugin:

```bash
omarchy plugin remove lucievol.pocket-tray
```

Removing Pocket Tray automatically restores Omarchy's built-in `omarchy.tray` in its slot (which also hosts the `tray` section). Run `omarchy restart shell` if your bar layout does not refresh immediately.

## Settings

Settings are saved by Omarchy as this widget's inline bar settings. Most are managed directly from the UI.

| Key | Meaning |
|---|---|
| `glyph` | Optional bar text override, up to 4 characters (longer values are truncated with `…`). Defaults to the bundled `pocket-glyph-symbolic.svg` pocket outline |
| `pinned` | App keys in favorites (`in-tray-favorite`) |
| `onTray` | App keys shown on the bar (`on-tray`). Absent in older configs, leaving existing apps where they were |
| `widgetPins` | Widget IDs in favorites (`in-tray-favorite`) |
| `widgetOnTray` | Widget IDs shown on the bar (`on-tray`). They remain in the `tray` section |
| `hidden` | Hidden app keys. Hiding an app also removes it from the bar and favorites |
| `menuOnClick` | Apps whose left click opens their menu |
| `itemOverrides` | Per-app overrides keyed by app key or raw ID, for example `{ "label": "Mail", "icon": "/path/to/icon.svg" }` (supports absolute file paths or icon-theme names) |
| `showTrayApps` | `false` hides all tray apps and shows only widgets |
| `monochromeIcons` | `true` shows colored icons in gray until hovered |
| `layout`, `widgetLayout` | Saved groups for apps and sparse `(row, col)` widget layouts |
| `favoriteLayout`, `favoriteWidgetLayout` | Independent saved app rail order and sparse `(row, col)` widget grid for the Favorites card |

## Documentation

- [Documentation index](docs/README.md)
- [Changelog](CHANGELOG.md)
- [Architecture](docs/architecture.md): file map, layout model, widget hosting, and steady widths
- [Development](docs/development.md): local install, tests, checks, and release checklist
- [Branding](docs/branding/README.md): mark, accents, and panel conventions

## License

MIT. See [LICENSE](LICENSE) and [NOTICE.md](NOTICE.md).
