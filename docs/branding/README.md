# Pocket Tray branding

Pocket Tray uses a compact pocket mark with theme-first colors so it blends cleanly into any Omarchy theme.

## Conventions

- **Mark:** the Pocket flap pocket with a 2×2 grid inside it (`pocket-glyph-symbolic.svg`), drawn in one color via `PocketGlyph.qml` for both the bar button and the panel header.
- **Accents:**
  - Light blue `#5AC8FA` for favorite stars (`in-tray-favorite`) and the bar attention dot.
  - Green `#30D158` for on-bar stars (`on-tray`).
  - `AccentInk.js` steps accent lightness so thin marks (like the bar attention dot and menu stars) keep at least 3.5:1 contrast against their surface.
- **Light popups:** light blue and green can be faint as bare glyphs on bright backgrounds, so pinned star pills fill with the accent color and draw a dark star inside (`#0B2533`).
- **Layout:** a flush `48px` recessed vertical app rail (`AppRail.qml`) sits alongside the main widget pane, icon-only with subtle hairline group dividers and outset corner badges.
- **Theme:** unpinned stars, hover states, text, surfaces, and borders follow the active Omarchy theme live.
- **Empty states:** short and lightly nostalgic, for example "Nothing in your pocket yet."
