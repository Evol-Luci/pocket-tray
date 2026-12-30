# Pocket Tray branding

Pocket Tray follows the suite brand in [pocket-suite/docs/branding](https://github.com/Evol-Luci/pocket-suite/blob/main/docs/branding/README.md). This folder holds anything specific to Pocket Tray.

## So far

- **Mark:** the Pocket flap pocket with a dot grid inside it.
- **Accent:** light blue `#5AC8FA`, used on the pocket's button and sparingly in the UI.
- **Everything else** follows the user's Omarchy theme.
- **Bar icon:** the outline pocket glyph, `pocket-glyph-symbolic.svg`, in the bar's color. The attention dot uses the accent.

## Panels

Added 2026-12-07. `PocketGlyph.qml` draws the pocket in one color; the bar button and the panel header both use it.

- **Header:** a compact row at the top of the favorites card and the full tray with the pocket glyph and "Pocket Tray" in the popup text color. The full-tray button in Favorites stays at the top right.
- **App rail:** a flush `48px` recessed vertical column (`AppRail.qml`) nested beside the Pocket app edge tabs, icon-only with hairline group dividers and outset corner badges.
- **Accent:** the attention dot on the bar button, and the filled star on pinned apps and widgets. On a dark popup the star is light blue. On a light popup light blue is too faint as a glyph, so the star pill is filled light blue and the star is dark (`#0B2533`).
- **Theme:** unpinned stars, hover states and everything else.
- **Empty states:** short and lightly nostalgic, for example "Nothing in your pocket yet."
