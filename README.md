# Pocket Tray

![Pocket Tray full tray with recessed vertical app rail and sparse 2D widget grid](preview.png)

A tidier system tray for the [Omarchy](https://omarchy.org) bar. Pocket Tray folds every tray app and any bar widget you choose into one icon, with a favorites card on hover and a full, arrangeable tray on click. The apps you reach for most can sit right on the bar beside it.

Pocket Tray is the hub of the [Pocket suite](https://github.com/Evol-Luci/pocket-suite). **Pocket HiFi** ([pocket-hifi](https://github.com/Evol-Luci/pocket-hifi)), **Pocket TV** ([pocket-tv](https://github.com/Evol-Luci/pocket-tv)), and **Pocket Cam** ([pocket-cam](https://github.com/Evol-Luci/pocket-cam)) ship bar widgets that land inside it by default.

| | |
|---|---|
| Plugin ID | `lucievol.pocket-tray` |
| Kind | Bar widget (QML only, no build step) |
| Version | 1.2.0 |
| Default bar section | `centerEnd` |
| Requirements | Omarchy 4.6+ shell (`sectionHost` support) |
| License | [MIT](LICENSE) (see also [NOTICE.md](NOTICE.md)) |
| Based on | Omarchy's built-in `omarchy.tray` |

## In action

![Pocket Tray walkthrough: hover favorites drag, full tray sparse grid expansion, and optional Pocket app edge-tab peek](preview.gif)

## What it does

- **One icon in the bar.** Hover to see your favorites. Click for the full tray. Right-click for the menu. An accent dot appears when a tray app needs attention.
- **Three places for every app and widget.** Each star cycles through where the item lives:

  | Star | Placement | Where the app shows |
  |---|---|---|
  | ☆ uncolored | `in-tray` | Only in the full tray: hidden but a click away |
  | ★ blue | `in-tray-favorite` | Also in the favorites card on hover |
  | ★ green | `on-tray` | Right on the bar, next to the Pocket Tray icon |

  Items on the bar act just like they do in the tray: click, right-click for the menu, middle-click, scroll. They keep the full tray's order. Pocket Tray stays in charge of them, so putting something on the bar for a while and sending it back is one click each way. Every on-bar item keeps its place and its green star in the full tray. For a widget, that place holds a live snapshot stand-in (falling back to the widget's name if no snapshot is available), since the widget itself is on the bar.

  The star only moves an item. To take a widget out of Pocket Tray for good, drag it into another bar section instead.
- **Icon-only vertical app rail.** In the full tray and favorites card, tray apps sit in a recessed `48px` vertical rail nested beside the Pocket app edge tabs, separated by subtle hairline dividers instead of bulky headers. Status badges sit on the outer corners (urgent dot, muted running pip, opacity-driven star badge) so they never cover an icon, and dragging vertically reorders apps across groups in the full tray or independently in favorites.
- **Widgets live here too.** Anything you put in the bar's `tray` section is drawn inside Pocket Tray as a real, working bar widget on a **sparse 2D freeform grid**. Drop widgets into any cell, leave gaps or isolate icons, and drag onto the `+1` expansion ring to grow the grid; collisions resolve swap-first or nudge smoothly to the nearest free cell.
- **Auto-sizing drawer.** The popup grows and shrinks smoothly on both axes to fit your icons and widgets instead of forcing you to scroll inside a fixed box.
- **Independently arrangeable favorites.** Favorites keeps its own saved app rail order (`favoriteLayout`) and sparse widget grid (`favoriteWidgetLayout`) separate from the full tray, with group headers and star badges hidden and hover-close paused while dragging.
- **Steady widths.** Hosted widgets with live readouts (CPU %, temperatures, RPM) keep a steady cell width so updates don't shift neighboring widgets.
- **Tabs for the Pocket apps.** Pocket HiFi, Pocket TV and Pocket Cam, when they are in the `tray` section, stick out of the card's side as three tabs instead. A short, dim tab is closed, a longer one is open or paused, and the longest one, in the app's color with a stitch on its edge, is live. Hover a tab for a peek: what's playing with a seek bar and buttons, or whether an app gets your camera.
- **Keyboard friendly.** In the full tray, arrow keys move between icons, `/` filters apps by name, `t` goes to the Pocket app tabs and `Escape` closes the filter or the tray.
- **Readable on any theme.** Symbolic and flat single-color icons are recolored to match the theme. Colored icons keep their colors, or stay gray until hovered if you turn on *Monochrome icons*. Hosted widgets are recolored if a transparent bar would make them hard to read on the popup.
- **Per-app tweaks.** Hide apps you never use, or make a left click open an app's menu instead of the app.
- **Less clutter.** Skips LocalSend's empty tray stub, and the Dropbox or Superwhisper tray icons when their Omarchy widgets are already in the bar.

## Using it

| On the bar icon | Result |
|---|---|
| Hover | Favorites card |
| Left click | Full tray |
| Right click | Menu: open full tray, new app group, new widget group, *Show tray apps*, *Monochrome icons*, a switch for each Pocket app to put it on the bar, and the *Tray apps* list for hiding apps, choosing left-click-opens-menu, or cycling an app's place with its star |

| On an app icon | Result |
|---|---|
| Left click | Activate the app, or open its menu if you chose that for this app |
| Right click | The app's own menu |
| Middle click | The app's secondary action |
| Scroll | Sent to the app |
| Drag (full tray or favorites) | Reorder vertically in the app rail (between groups in full tray, or independently in favorites) |
| Star (full tray) | Cycle full tray only → favorites → on the bar → full tray only |

| On a hosted widget | Result |
|---|---|
| Drag (full tray or favorites) | Place on any sparse grid cell or `+1` edge ring (full tray and favorites save independently) |
| Star (full tray) | Cycle full tray only → favorites → on the bar → full tray only |

| On a Pocket app's tab | Result |
|---|---|
| Hover | The peek |
| Left, right or middle click, scroll | What the app's own widget does on the bar |
| `t` (full tray) | Go to the tabs: up and down change tab, left and right move through the peek, `Enter` presses, `t` or `Escape` goes back |

To put a widget inside Pocket Tray, move it to the `tray` section:

```bash
omarchy bar put lucievol.pocket-hifi --section tray
```

## Requirements & external dependencies

- **Omarchy 4.6 shell or newer** (provides `sectionHost` support used to host widgets in the `tray` section).
- **No external runtime binaries or packages required.** Pocket Tray is pure QML/JavaScript and uses only Omarchy's built-in shell APIs (`Util.execArgv` for opening the plugin's context menu via `omarchy bar` helpers).
- **Optional companion apps:** [Pocket HiFi](https://github.com/Evol-Luci/pocket-hifi), [Pocket TV](https://github.com/Evol-Luci/pocket-tv), and [Pocket Cam](https://github.com/Evol-Luci/pocket-cam) integrate with the side edge tabs when installed in the `tray` section.
- **Network behavior:** Pocket Tray makes no background network requests on its own. Hovering an edge-tab peek for a playing Pocket app passes the app's player artwork URL (`https://` or local `file:///`) to the shell's image loader.
- **Node.js** is needed only to run the unit tests in `test/`.

## Install

Install from Git via Omarchy's plugin CLI:

```bash
omarchy plugin add https://github.com/Evol-Luci/pocket-tray.git --enable
```

If you prefer placing it explicitly in `centerEnd`:

```bash
omarchy bar put lucievol.pocket-tray --section centerEnd
```

Remove or disable Omarchy's built-in `omarchy.tray` widget from your bar so tray icons don't appear twice.

For local development from a checkout (back up any existing installed copy first), see [Development](docs/development.md).

## Uninstall / Remove

```bash
omarchy plugin remove lucievol.pocket-tray
omarchy bar put omarchy.tray --section right
```

If you placed other bar widgets in the `tray` section while using Pocket Tray, move them back to another bar section (for example `right` or `centerEnd`) with `omarchy bar put <widget-id> --section right`. Restart the shell (`omarchy restart shell`) if your bar layout does not refresh immediately.

## Settings

Settings are saved by Omarchy as this widget's bar settings. Most are changed from the UI.

| Key | Meaning |
|---|---|
| `glyph` | Optional bar text override, up to 4 characters (defaults to the bundled `pocket-glyph-symbolic.svg` pocket outline) |
| `pinned` | App keys in favorites (`in-tray-favorite`) |
| `onTray` | App keys shown on the bar (`on-tray`). Absent in older configs, which keeps every app where it was |
| `widgetPins` | Widget IDs in favorites (`in-tray-favorite`) |
| `widgetOnTray` | Widget IDs shown on the bar (`on-tray`). They stay in the tray section |
| `hidden` | Hidden app keys. Hiding an app also takes it off the bar and out of favorites |
| `menuOnClick` | Apps whose left click opens their menu |
| `itemOverrides` | Per-app overrides keyed by app key or raw ID, for example `{ "label": "Mail", "icon": "file:///path/icon.svg" }` |
| `showTrayApps` | `false` hides all tray apps and shows only widgets |
| `monochromeIcons` | `true` shows colored icons in gray until hovered |
| `layout`, `widgetLayout` | Saved groups for apps and sparse `(row, col)` widget layouts |
| `favoriteLayout`, `favoriteWidgetLayout` | Independent saved app rail order and sparse `(row, col)` widget grid for the Favorites card |

## Documentation

- [Documentation index](docs/README.md)
- [Architecture](docs/architecture.md): the files, the layout model and how widget hosting works
- [Development](docs/development.md): tests, checks and release steps

## License

MIT. See [LICENSE](LICENSE) and [NOTICE.md](NOTICE.md).
