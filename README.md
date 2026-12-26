# Pocket Tray

A tidier system tray for the [Omarchy](https://omarchy.org) bar. Pocket Tray folds every tray app and any bar widget you choose into one icon, with a favorites card on hover and a full, arrangeable tray on click. The apps you reach for most can sit right on the bar beside it.

Pocket Tray is the hub of the [Pocket suite](../pocket-suite/README.md). **Pocket HiFi** and **Pocket TV** ship bar widgets that land inside it by default.

| | |
|---|---|
| Plugin ID | `lucievol.pocket-tray` |
| Kind | Bar widget (QML only, no build step) |
| Version | 1.2.0 |
| Default bar section | `centerEnd` |
| Based on | Omarchy's built-in `omarchy.tray` |

## What it does

- **One icon in the bar.** Hover to see your favorites. Click for the full tray. Right-click for the menu. An accent dot appears when a tray app needs attention.
- **Three places for every app and widget.** Each star cycles through where the item lives:

  | Star | Placement | Where the app shows |
  |---|---|---|
  | ☆ uncolored | `in-tray` | Only in the full tray: hidden but a click away |
  | ★ blue | `in-tray-favorite` | Also in the favorites card on hover |
  | ★ green | `on-tray` | Right on the bar, next to the Pocket Tray icon |

  Items on the bar act just like they do in the tray: click, right-click for the menu, middle-click, scroll. They keep the full tray's order. Pocket Tray stays in charge of them, so putting something on the bar for a while and sending it back is one click each way. Every on-bar item keeps its place and its green star in the full tray. For a widget that place holds a stand-in tile with its name, since the widget itself is on the bar.

  The star only moves an item. To take a widget out of Pocket Tray for good, drag it into another bar section instead.
- **Your own groups.** Apps start in Apps, Communication, System and Hardware groups, guessed from their names. Rename a heading, leave it blank to get a plain divider line, add, reorder or remove groups, and drag apps between them.
- **Widgets live here too.** Anything you put in the bar's `tray` section is drawn inside Pocket Tray as a real, working bar widget, in its own groups with the same stars and drag-to-arrange.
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
| Drag (full tray) | Move it within or between groups |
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

## Install

Pocket Tray is plain QML. From this folder, copy the runtime files into Omarchy's plugin directory, check them, and add the widget to the bar:

```bash
rsync -a --delete --exclude .git --exclude docs --exclude test ./ ~/.config/omarchy/plugins/lucievol.pocket-tray/
omarchy plugin validate ~/.config/omarchy/plugins/lucievol.pocket-tray
omarchy bar put lucievol.pocket-tray --section centerEnd
omarchy restart shell
```

You'll usually want to remove Omarchy's built-in tray from the bar so the icons don't appear twice.

It needs the Omarchy 4.6 shell or newer, which provides the `sectionHost` support used to host other widgets.

## Settings

Settings are saved by Omarchy as this widget's bar settings. Most are changed from the UI.

| Key | Meaning |
|---|---|
| `glyph` | Bar icon, up to 4 characters (default is a Nerd Font tray glyph) |
| `pinned` | App keys in favorites (`in-tray-favorite`) |
| `onTray` | App keys shown on the bar (`on-tray`). Absent in older configs, which keeps every app where it was |
| `widgetPins` | Widget IDs in favorites (`in-tray-favorite`) |
| `widgetOnTray` | Widget IDs shown on the bar (`on-tray`). They stay in the tray section |
| `hidden` | Hidden app keys. Hiding an app also takes it off the bar and out of favorites |
| `menuOnClick` | Apps whose left click opens their menu |
| `itemOverrides` | Per-app overrides keyed by app key or raw ID, for example `{ "label": "Mail", "icon": "file:///path/icon.svg" }` |
| `showTrayApps` | `false` hides all tray apps and shows only widgets |
| `monochromeIcons` | `true` shows colored icons in gray until hovered |
| `layout`, `widgetLayout` | Saved groups for apps and widgets |

## Documentation

- [Documentation index](docs/README.md)
- [Architecture](docs/architecture.md): the files, the layout model and how widget hosting works
- [Development](docs/development.md): tests, checks and release steps

## License

Not yet stated. Pocket HiFi and Pocket TV are MIT. Add a `LICENSE` file before publishing.
