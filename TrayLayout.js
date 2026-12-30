.pragma library

// Pure layout and tray-item model for Pocket Tray. No QML types in here, so
// everything can be exercised under node (see test/layout.test.js).
//
// Quickshell SystemTray.Category enum values:
//   0 = Hardware
//   1 = SystemServices
//   2 = ApplicationStatus
//   3 = Communications
//
// Stored form (settings.layout), an ordered array of groups:
//   { cat: <tray category 0-3, or -1 for a user-created group>,
//     name: <string, present only once the user has set it; "" is a divider>,
//     items: [app key, ...],
//     cells: [{ id: app key, row: <int>, col: <int> }, ...] }
//
// Effective form (what the UI draws) resolves default labels, keeps the full
// ordered key/cell lists in `allItems` / `allCells` (so offline apps keep their
// exact slot), and exposes only currently running apps in `items` / `cells`.

var CAT_HARDWARE = 0
var CAT_SYSTEM = 1
var CAT_APPS = 2
var CAT_COMMS = 3
var DEFAULT_ORDER = [CAT_APPS, CAT_COMMS, CAT_SYSTEM, CAT_HARDWARE]

var MAX_TRAY_ITEMS = 64
var MAX_RAW_SCAN = MAX_TRAY_ITEMS * 8
var MAX_LAYOUT_GROUPS = 32
var MAX_LAYOUT_ITEMS = 256
var MAX_LIST_SCAN = MAX_LAYOUT_ITEMS * 4
var MAX_WIDGET_COLS = 12
var MAX_WIDGET_ROWS = 12
var MAX_GRID_COLS = 16
var MAX_GRID_ROWS = 16
var MAX_MENU_ITEMS = 200
var MAX_MENU_DEPTH = 8
var MAX_LABEL_CHARS = 256
var MAX_TOOLTIP_CHARS = 512
var MAX_ID_CHARS = 128

var BAR_SECTIONS = ["left", "centerBegin", "center", "centerEnd", "right", "tray"]
var WIDGETS_FOR_TRAY_ITEMS = [
  { widget: "omarchy.dropbox", item: "dropbox" },
  { widget: "superwhisper.panel", item: "superwhisper" }
]

var COMMS_RE = /\b(discord|vesktop|armcord|webcord|slack|telegram|signal|element|matrix|teams|zoom|whatsapp|thunderbird|geary|mailspring|hexchat|irc|pidgin|mattermost|zulip|rocketchat|skype|viber|ferdium|beeper)\b/i
var SYSTEM_RE = /\b(nm-applet|network|tailscale|wireguard|mullvad|openvpn|protonvpn|vpn|firewall|udiskie|dropbox|syncthing|nextcloud|onedrive|insync|rclone|megasync|copyq|clipboard|flameshot|spectacle|obs|fcitx|ibus|redshift|gammastep|caffeine|keepass|1password|bitwarden|polkit|pamac|update|pacman)\b/i
var HARDWARE_RE = /\b(blueman|bluetooth|battery|power|solaar|piper|openrgb|razer|logi|nvidia|amd|radeon|intel|printer|cups|scanner|audio|pulse|pipewire|pavucontrol|easyeffects|mic|camera|webcam|yubikey|cooler|fan)\b/i

// QML can hand a settings array across property boundaries as a variant-list
// proxy where Array.isArray() is false even though `.length` and indexing work.
function asList(value, limit) {
  var hasLimit = typeof limit === "number" && isFinite(limit) && limit > 0
  var cap = hasLimit ? Math.floor(limit) : MAX_LIST_SCAN
  if (Array.isArray(value)) return value.slice(0, cap)
  if (value && typeof value === "object" && typeof value.length === "number") {
    var rawLen = value.length
    if (!isFinite(rawLen) || rawLen <= 0) return []
    var end = Math.min(Math.floor(rawLen), cap)
    var out = []
    for (var i = 0; i < end; i++) out.push(value[i])
    return out
  }
  return []
}

function asObject(value) {
  return value && typeof value === "object" && !Array.isArray(value) ? value : {}
}

// Strips ASCII control characters (keeping newlines only when requested),
// Unicode bidi control characters, and truncates long D-Bus strings cleanly
// with an ellipsis.
function clampText(value, maxChars, allowNewlines) {
  var str = String(value === undefined || value === null ? "" : value)
  str = str.replace(/[\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]+/g, "")
  str = allowNewlines
    ? str.replace(/[\x00-\x09\x0b-\x1f\x7f]+/g, "")
    : str.replace(/[\x00-\x1f\x7f]+/g, " ")
  var lim = maxChars > 0 ? maxChars : MAX_LABEL_CHARS
  return str.length > lim ? str.substring(0, lim) + "\u2026" : str
}

// Neutralizes markup-shaped input for shared Omarchy tooltip sinks as
// defense-in-depth (Omarchy 4.6 tooltips render plain text).
function safeTooltip(value) {
  return clampText(String(value === undefined || value === null ? "" : value).replace(/[<>]/g, ""), MAX_TOOLTIP_CHARS, true)
}

// App-supplied icon sources (D-Bus tray & menu icons) are accepted only from
// Quickshell's own in-process image providers (image://icon/, image://qspixmap/).
function safeAppIconSource(src) {
  var s = String(src === undefined || src === null ? "" : src)
  return /^image:\/\/(?:icon|qspixmap)\//.test(s) ? s : ""
}

function _lower(value) {
  return String(value || "").toLowerCase()
}

function _itemNamed(item, name) {
  if (!item) return false
  return _lower(item.id).indexOf(name) !== -1
    || _lower(item.title).indexOf(name) !== -1
    || _lower(item.tooltipTitle).indexOf(name) !== -1
}

function _entryId(entry) {
  if (typeof entry === "string") return entry
  if (entry && typeof entry === "object" && !Array.isArray(entry)) {
    var id = entry.id
    if (id !== undefined && id !== null && String(id) !== "") return String(id)
  }
  return ""
}

function layoutHasWidget(layout, id) {
  if (!layout || typeof layout !== "object") return false
  for (var s = 0; s < BAR_SECTIONS.length; s++) {
    var entries = asList(layout[BAR_SECTIONS[s]])
    for (var i = 0; i < entries.length; i++) {
      if (_entryId(entries[i]) === id) return true
    }
  }
  return false
}

// Suppresses redundant items owned by Omarchy widgets (LocalSend's no-op stub,
// plus Dropbox/Superwhisper when their dedicated Omarchy widget is active).
function ownedByOmarchy(item, layout) {
  if (!item) return false
  if (_itemNamed(item, "localsend")) return true
  for (var i = 0; i < WIDGETS_FOR_TRAY_ITEMS.length; i++) {
    var owner = WIDGETS_FOR_TRAY_ITEMS[i]
    if (_itemNamed(item, owner.item) && layoutHasWidget(layout, owner.widget)) return true
  }
  return false
}

// Normalizes per-launch numeric SNI instance suffixes (e.g.
// "chrome_status_icon_1" -> "chrome_status_icon") while leaving wine-* and
// purely numeric IDs intact, then disambiguates live collisions with "#2", "#3".
function normalizeRawId(rawId) {
  var raw = String(rawId || "").trim()
  if (!raw) return ""
  if (raw.length > MAX_ID_CHARS) raw = raw.slice(0, MAX_ID_CHARS)
  if (raw.indexOf("wine-") === 0) return raw
  var stripped = raw.replace(/[_-]?\d+$/, "")
  return stripped !== "" ? stripped : raw
}

function trayKeyFor(rawId, used) {
  var base = normalizeRawId(rawId) || "unknown"
  var key = base
  var n = 2
  while (used[key]) {
    var suffix = "#" + n
    key = base.slice(0, Math.max(1, MAX_ID_CHARS - suffix.length)) + suffix
    n++
  }
  used[key] = true
  return { key: key, dupIndex: n > 2 ? n - 1 : 0 }
}

// Builds the single canonical, capped list of reporting tray items with stable
// deduplicated keys. `passiveStatus` is Status.Passive (typically 0).
function buildTrayEntries(rawItems, layout, passiveStatus) {
  if (!rawItems || typeof rawItems !== "object" || typeof rawItems.length !== "number") return []
  var passive = passiveStatus === undefined ? 0 : passiveStatus
  var len = Math.min(rawItems.length, MAX_RAW_SCAN)
  var used = {}
  var out = []
  for (var i = 0; i < len && out.length < MAX_TRAY_ITEMS; i++) {
    var item = rawItems[i]
    if (!item || item.status === passive) continue
    if (ownedByOmarchy(item, layout)) continue
    var rawId = String(item.id || "")
    var keyed = trayKeyFor(rawId, used)
    out.push({
      item: item,
      key: keyed.key,
      rawId: rawId,
      dupIndex: keyed.dupIndex
    })
  }
  return out
}

// Checks whether a persisted ID list matches an entry (supports both the new
// stable key and legacy raw IDs from earlier configs).
function listHasKey(list, key, rawId) {
  var arr = asList(list)
  for (var i = 0; i < arr.length; i++) {
    var v = String(arr[i])
    if (v === key) return true
    if (rawId && v === rawId && key.indexOf("#") === -1) return true
  }
  return false
}

// Where a tray app lives. The star in the full tray cycles through these:
//   in-tray           full tray only (uncolored star)
//   in-tray-favorite  also in the favorites card (blue star), saved in `pinned`
//   on-tray           right on the bar next to the Pocket Tray icon (green
//                     star), saved in `onTray`
// Configs from before on-tray simply have no `onTray` list, so every app keeps
// the place it had. If a key somehow sits in both lists, on-tray wins.
var PLACE_TRAY = "in-tray"
var PLACE_FAVORITE = "in-tray-favorite"
var PLACE_BAR = "on-tray"
var PLACEMENT_CYCLE = [PLACE_TRAY, PLACE_FAVORITE, PLACE_BAR]

function placementOf(key, rawId, pinnedList, onTrayList) {
  if (listHasKey(onTrayList, key, rawId)) return PLACE_BAR
  if (listHasKey(pinnedList, key, rawId)) return PLACE_FAVORITE
  return PLACE_TRAY
}

function nextPlacement(placement) {
  var i = PLACEMENT_CYCLE.indexOf(placement)
  return PLACEMENT_CYCLE[((i < 0 ? 0 : i) + 1) % PLACEMENT_CYCLE.length]
}

function _withoutKey(list, key, rawId) {
  return asList(list).map(String).filter(function(v) { return v !== key && (!rawId || v !== rawId) })
}

// Settings patch that moves one app to `placement`. Drops any legacy raw-ID
// entry for it, and unhides it when it is put somewhere visible.
function placementPatch(key, rawId, placement, lists) {
  var l = asObject(lists)
  var pinned = _withoutKey(l.pinned, key, rawId)
  var onTray = _withoutKey(l.onTray, key, rawId)
  if (placement === PLACE_FAVORITE) pinned.push(key)
  else if (placement === PLACE_BAR) onTray.push(key)
  var patch = { pinned: pinned, onTray: onTray }
  if (placement !== PLACE_TRAY && listHasKey(l.hidden, key, rawId)) patch.hidden = _withoutKey(l.hidden, key, rawId)
  return patch
}

// Ayatana AppIndicator items ("indicator-*") expose a no-op Activate stub and
// leave onlyMenu=false, so left-clicking them does nothing unless routed to
// their menu. Users can also opt any tray key into menu-on-left-click.
function isAyatanaIndicator(item) {
  return !!(item && /^indicator[-_]/i.test(String(item.id || "")))
}

function opensMenuOnClick(item, key, menuOnClickList) {
  if (!item || !item.hasMenu) return false
  if (item.onlyMenu) return true
  if (isAyatanaIndicator(item)) return true
  return listHasKey(menuOnClickList, key, String(item.id || ""))
}

// Subsequence fuzzy match score (0 = no match) for filtering tray apps.
function filterScore(text, needle) {
  var haystack = String(text || "").toLowerCase()
  var query = String(needle || "").toLowerCase().trim()
  if (query === "") return 1
  var score = 0
  var at = 0
  var streak = 0
  for (var q = 0; q < query.length; q++) {
    var ch = query.charAt(q)
    if (ch === " ") { streak = 0; continue }
    var found = haystack.indexOf(ch, at)
    if (found === -1) return 0
    streak = found === at ? streak + 1 : 0
    score += 10 + streak * 4 + (found === 0 || haystack.charAt(found - 1) === " " ? 6 : 0)
    at = found + 1
  }
  return score
}

// 2D keyboard navigation across a flat grid of `count` items with `cols` columns.
function moveGridCursor(index, dx, dy, cols, count) {
  if (count <= 0) return -1
  var c = Math.max(1, Number(cols) || 1)
  var rows = Math.max(1, Math.ceil(count / c))
  var cur = index < 0 ? 0 : Math.min(index, count - 1)
  var row = Math.floor(cur / c)
  var col = cur % c
  if (dx !== 0) {
    var next = cur + dx
    if (next < 0) return count - 1
    if (next >= count) return 0
    return next
  }
  if (dy !== 0) {
    var targetRow = (row + dy + rows) % rows
    var candidate = targetRow * c + col
    if (candidate >= count) candidate = count - 1
    return Math.max(0, candidate)
  }
  return cur
}

// 2D keyboard navigation across visually grouped rows of `cols` columns each.
function moveGroupedCursor(groups, index, dx, dy, cols) {
  var c = Math.max(1, Math.floor(Number(cols)) || 1)
  var rows = []
  var total = 0
  var list = asList(groups)
  for (var g = 0; g < list.length; g++) {
    var group = list[g]
    var items = asList(group && group.items)
    if (items.length <= 0) continue
    for (var offset = 0; offset < items.length; offset += c) {
      var row = []
      var end = Math.min(items.length, offset + c)
      for (var k = offset; k < end; k++) {
        row.push(total++)
      }
      rows.push(row)
    }
  }
  if (total <= 0) return -1
  var cur = index < 0 ? 0 : Math.min(index, total - 1)
  if (dx !== 0) {
    return ((cur + dx) % total + total) % total
  }
  if (dy !== 0) {
    var rowIdx = 0
    var colIdx = 0
    var found = false
    for (var r = 0; r < rows.length && !found; r++) {
      var col = rows[r].indexOf(cur)
      if (col >= 0) {
        rowIdx = r
        colIdx = col
        found = true
      }
    }
    var targetRow = ((rowIdx + dy) % rows.length + rows.length) % rows.length
    var dest = rows[targetRow]
    return dest[Math.min(colIdx, dest.length - 1)]
  }
  return cur
}

// Assigns deterministic, parent-independent widget IDs for duplicate-safe
// hosting across grid, limbo, and barHost containers.
function assignWidgetIds(slots) {
  var list = asList(slots)
  var seen = {}
  var byMod = {}
  var mods = []
  for (var i = 0; i < list.length; i++) {
    var s = list[i]
    if (!s || typeof s !== "object") continue
    var wk = String(s.widgetKey || "")
    var modRaw = String(s.moduleName || wk || "")
    if (!wk || !modRaw) continue
    if (Object.prototype.hasOwnProperty.call(seen, wk)) continue
    var mod = modRaw.trim().slice(0, MAX_ID_CHARS)
    if (!mod) continue
    seen[wk] = true
    if (!Object.prototype.hasOwnProperty.call(byMod, mod)) {
      byMod[mod] = []
      mods.push(mod)
    }
    byMod[mod].push(wk)
  }
  var out = {}
  var usedIds = {}
  var serialRe = /#(\d+)$/
  for (var m = 0; m < mods.length; m++) {
    var modKey = mods[m]
    var keys = byMod[modKey]
    keys.sort(function(a, b) {
      var ma = serialRe.exec(a)
      var mb = serialRe.exec(b)
      if (ma && mb) {
        var diff = Number(ma[1]) - Number(mb[1])
        if (diff !== 0) return diff
      }
      return a < b ? -1 : (a > b ? 1 : 0)
    })
    for (var j = 0; j < keys.length; j++) {
      var candidate = modKey
      var dupIndex = 0
      if (j > 0 || Object.prototype.hasOwnProperty.call(usedIds, candidate)) {
        var n = j > 0 ? j + 1 : 2
        while (true) {
          var suffix = "#" + n
          candidate = modKey.slice(0, Math.max(1, MAX_ID_CHARS - suffix.length)) + suffix
          if (!Object.prototype.hasOwnProperty.call(usedIds, candidate)) break
          n++
        }
        dupIndex = n
      }
      usedIds[candidate] = true
      out[keys[j]] = { id: candidate, dupIndex: dupIndex }
    }
  }
  return out
}

// Infers a sensible default bucket when an app reports generic ApplicationStatus.
function inferCategory(rawCat, id, name) {
  var cat = typeof rawCat === "number" && rawCat >= 0 && rawCat <= 3 ? rawCat : CAT_APPS
  if (cat !== CAT_APPS) return cat
  var text = String(id || "") + " " + String(name || "")
  if (COMMS_RE.test(text)) return CAT_COMMS
  if (HARDWARE_RE.test(text)) return CAT_HARDWARE
  if (SYSTEM_RE.test(text)) return CAT_SYSTEM
  return CAT_APPS
}

// Sparse 2D grid helpers -------------------------------------------------

function _clampInt(value, minVal, maxVal) {
  var n = Number(value)
  if (!isFinite(n)) return minVal
  var i = Math.floor(n)
  if (i < minVal) return minVal
  if (i > maxVal) return maxVal
  return i
}

function _cmpCell(a, b) {
  if (a.row !== b.row) return a.row - b.row
  if (a.col !== b.col) return a.col - b.col
  return a.id < b.id ? -1 : (a.id > b.id ? 1 : 0)
}

function _spanOf(id, spansById, maxCols) {
  if (!spansById || typeof spansById !== "object") return 1
  var raw = Number(spansById[id])
  var s = isFinite(raw) && raw > 0 ? Math.floor(raw) : 1
  if (maxCols > 0) s = Math.min(s, maxCols)
  return Math.max(1, s)
}

function _spanFree(occ, row, col, span, maxCols, maxRows) {
  if (row < 0 || row >= maxRows) return false
  if (col < 0 || col + span > maxCols) return false
  for (var c = col; c < col + span; c++) {
    if (occ && occ[row + "," + c]) return false
  }
  return true
}

function _occSet(occ, row, col, span, val) {
  for (var c = col; c < col + span; c++) {
    var k = row + "," + c
    if (val) occ[k] = val
    else delete occ[k]
  }
}

function _buildOcc(cells, spansById, excludeId, maxCols) {
  var occ = {}
  var list = asList(cells)
  for (var i = 0; i < list.length; i++) {
    var cell = list[i]
    if (!cell || typeof cell !== "object") continue
    if (excludeId !== undefined && cell.id === excludeId) continue
    var sp = _spanOf(cell.id, spansById, maxCols)
    _occSet(occ, cell.row, cell.col, sp, cell.id || true)
  }
  return occ
}

function _denseCells(ids, cols) {
  var c = cols > 0 ? Math.floor(cols) : 4
  var list = asList(ids)
  var out = []
  for (var i = 0; i < list.length; i++) {
    out.push({ id: list[i], row: Math.floor(i / c), col: i % c })
  }
  return out
}

function _groupAllCells(group, legacyCols) {
  if (group && group.allCells && typeof group.allCells === "object" && typeof group.allCells.length === "number") {
    return asList(group.allCells).map(function(c) {
      return {
        id: String(c.id),
        row: Math.max(0, Math.floor(Number(c.row) || 0)),
        col: Math.max(0, Math.floor(Number(c.col) || 0))
      }
    })
  }
  return _denseCells(group && (group.allItems || group.items), legacyCols || 4)
}

function spanForWidth(steadyW, baseCellW, gap, padRight, maxCols) {
  if (!(steadyW > 0)) return 1
  var mc = maxCols > 0 ? Math.floor(maxCols) : MAX_WIDGET_COLS
  var g = gap || 0
  var p = padRight || 0
  var cw = Math.max(1, baseCellW)
  return Math.max(1, Math.min(mc, Math.ceil((steadyW + p + g) / (cw + g))))
}

function groupBounds(cells, spansById) {
  var list = asList(cells)
  if (!list.length) return { rows: 0, cols: 0 }
  var maxRow = -1
  var maxEndCol = -1
  for (var i = 0; i < list.length; i++) {
    var c = list[i]
    if (!c || typeof c !== "object") continue
    var r = Math.max(0, Math.floor(Number(c.row) || 0))
    var col = Math.max(0, Math.floor(Number(c.col) || 0))
    var span = _spanOf(c.id, spansById, 0)
    if (r > maxRow) maxRow = r
    var endCol = col + span - 1
    if (endCol > maxEndCol) maxEndCol = endCol
  }
  if (maxRow < 0) return { rows: 0, cols: 0 }
  return { rows: maxRow + 1, cols: maxEndCol + 1 }
}

function dragBounds(activeCols, activeRows, maxCols, maxRows) {
  var mc = maxCols > 0 ? Math.floor(maxCols) : MAX_WIDGET_COLS
  var mr = maxRows > 0 ? Math.floor(maxRows) : MAX_WIDGET_ROWS
  var ac = Math.max(0, Math.floor(Number(activeCols) || 0))
  var ar = Math.max(0, Math.floor(Number(activeRows) || 0))
  return {
    cols: Math.min(mc, Math.max(1, ac) + 1),
    rows: Math.min(mr, Math.max(1, ar) + 1),
    canExpandRight: ac < mc,
    canExpandBottom: ar < mr
  }
}

function nearestFreeCell(occ, startRow, startCol, span, maxCols, maxRows) {
  var mc = maxCols > 0 ? Math.floor(maxCols) : MAX_GRID_COLS
  var mr = maxRows > 0 ? Math.floor(maxRows) : MAX_GRID_ROWS
  var sp = span > 0 ? Math.floor(span) : 1
  if (sp > mc || mr <= 0 || mc <= 0) return null
  var sr = _clampInt(startRow, 0, mr - 1)
  var sc = _clampInt(startCol, 0, mc - sp)
  var map = occ && typeof occ === "object" ? occ : {}

  // 1) Same row: 0, +1, -1, +2, -2, ...
  if (_spanFree(map, sr, sc, sp, mc, mr)) return { row: sr, col: sc }
  for (var d = 1; d < mc; d++) {
    if (_spanFree(map, sr, sc + d, sp, mc, mr)) return { row: sr, col: sc + d }
    if (_spanFree(map, sr, sc - d, sp, mc, mr)) return { row: sr, col: sc - d }
  }

  // 2) Increasing Manhattan radius, down before up, rightward before leftward.
  var maxR = mr + mc
  for (var r = 1; r <= maxR; r++) {
    var topAbsDr = Math.min(r, mr)
    for (var absDr = 1; absDr <= topAbsDr; absDr++) {
      var absDc = r - absDr
      var drs = [absDr, -absDr]
      for (var i = 0; i < 2; i++) {
        var row = sr + drs[i]
        if (row < 0 || row >= mr) continue
        if (absDc === 0) {
          if (_spanFree(map, row, sc, sp, mc, mr)) return { row: row, col: sc }
        } else {
          if (_spanFree(map, row, sc + absDc, sp, mc, mr)) return { row: row, col: sc + absDc }
          if (_spanFree(map, row, sc - absDc, sp, mc, mr)) return { row: row, col: sc - absDc }
        }
      }
    }
  }
  return null
}

function firstFreeCell(cells, span, opts) {
  var o = asObject(opts)
  var legacyCols = o.legacyCols > 0 ? Math.floor(o.legacyCols) : 4
  var mc = o.maxCols > 0 ? Math.floor(o.maxCols) : MAX_GRID_COLS
  var mr = o.maxRows > 0 ? Math.floor(o.maxRows) : MAX_GRID_ROWS
  var sp = span > 0 ? Math.min(mc, Math.floor(span)) : 1
  var spans = o.spans && typeof o.spans === "object" ? o.spans : null
  var list = asList(cells)
  var occ = _buildOcc(list, spans, undefined, mc)
  var bounds = groupBounds(list, spans)
  var activeCols = o.activeCols > 0 ? Math.floor(o.activeCols) : bounds.cols
  var prefCols = Math.min(mc, Math.max(activeCols, legacyCols, sp))

  var scanRows = Math.min(mr, Math.max(bounds.rows, 1))
  for (var r = 0; r < scanRows; r++) {
    for (var c = 0; c <= prefCols - sp; c++) {
      if (_spanFree(occ, r, c, sp, mc, mr)) return { row: r, col: c }
    }
  }
  if (bounds.rows < mr) {
    for (var c2 = 0; c2 <= prefCols - sp; c2++) {
      if (_spanFree(occ, bounds.rows, c2, sp, mc, mr)) return { row: bounds.rows, col: c2 }
    }
  }
  for (var r3 = 0; r3 < mr; r3++) {
    for (var c3 = 0; c3 <= mc - sp; c3++) {
      if (_spanFree(occ, r3, c3, sp, mc, mr)) return { row: r3, col: c3 }
    }
  }
  return null
}

function resolveSpans(cells, spansById, maxCols, maxRows) {
  var mc = maxCols > 0 ? Math.floor(maxCols) : MAX_GRID_COLS
  var mr = maxRows > 0 ? Math.floor(maxRows) : MAX_GRID_ROWS
  var sorted = asList(cells).filter(function(c) {
    return c && typeof c === "object" && typeof c.id === "string" && c.id !== ""
  }).map(function(c) {
    return {
      id: c.id,
      row: _clampInt(c.row, 0, mr - 1),
      col: _clampInt(c.col, 0, mc - 1)
    }
  })
  sorted.sort(_cmpCell)

  var occ = {}
  var out = []
  var overflowRow = mr
  var overflowCol = 0
  for (var i = 0; i < sorted.length; i++) {
    var cell = sorted[i]
    var sp = _spanOf(cell.id, spansById, mc)
    var targetRow = _clampInt(cell.row, 0, mr - 1)
    var targetCol = _clampInt(cell.col, 0, Math.max(0, mc - sp))
    var placed = _spanFree(occ, targetRow, targetCol, sp, mc, mr)
      ? { row: targetRow, col: targetCol }
      : nearestFreeCell(occ, targetRow, targetCol, sp, mc, mr)
    if (!placed) {
      if (overflowCol > 0 && overflowCol + sp > mc) {
        overflowRow++
        overflowCol = 0
      }
      placed = { row: overflowRow, col: overflowCol }
      overflowCol += sp
      if (overflowCol >= mc) {
        overflowRow++
        overflowCol = 0
      }
      out.push({ id: cell.id, row: placed.row, col: placed.col, span: sp })
      continue
    }
    _occSet(occ, placed.row, placed.col, sp, cell.id)
    out.push({ id: cell.id, row: placed.row, col: placed.col, span: sp })
  }
  return out
}

function _crossAxisDist(a, b) {
  if (a.col <= b.endCol && b.col <= a.endCol) return 0
  return a.endCol < b.col ? (b.col - a.endCol) : (a.col - b.endCol)
}

function moveSparseCursor(groups, currentId, dx, dy, spansById) {
  var list = asList(groups)
  var items = []
  var rowBase = 0

  for (var g = 0; g < list.length; g++) {
    var group = list[g]
    if (!group || typeof group !== "object") continue
    if (group.shown === false) continue

    var hasCells = group.cells && typeof group.cells === "object" && typeof group.cells.length === "number"
    var hasItems = group.items && typeof group.items === "object" && typeof group.items.length === "number"
    var rawCells
    if (hasCells) {
      rawCells = asList(group.cells)
    } else if (group.allCells && typeof group.allCells === "object" && typeof group.allCells.length === "number") {
      var onlineMap = {}
      if (hasItems) {
        var gi = asList(group.items)
        for (var oi = 0; oi < gi.length; oi++) onlineMap[gi[oi]] = true
      }
      rawCells = asList(group.allCells).filter(function(c) {
        return c && (!hasItems || onlineMap[c.id])
      })
    } else {
      rawCells = _denseCells(group.items, 4)
    }

    var groupCells = []
    for (var i = 0; i < rawCells.length; i++) {
      var c = rawCells[i]
      if (!c || typeof c !== "object" || typeof c.id !== "string" || !c.id) continue
      groupCells.push({
        id: c.id,
        row: Math.max(0, Math.floor(Number(c.row) || 0)),
        col: Math.max(0, Math.floor(Number(c.col) || 0))
      })
    }
    if (!groupCells.length) continue
    groupCells.sort(_cmpCell)

    var maxRow = -1
    for (var j = 0; j < groupCells.length; j++) {
      var gc = groupCells[j]
      var sp = _spanOf(gc.id, spansById, MAX_GRID_COLS)
      if (gc.row > maxRow) maxRow = gc.row
      items.push({
        id: gc.id,
        globalRow: rowBase + gc.row,
        col: gc.col,
        span: sp,
        endCol: gc.col + sp - 1
      })
    }
    rowBase += maxRow + 1
  }

  if (!items.length) return ""
  var curIdx = -1
  for (var k = 0; k < items.length; k++) {
    if (items[k].id === currentId) { curIdx = k; break }
  }
  if (curIdx < 0) return items[0].id
  var cur = items[curIdx]

  if (dx > 0) {
    var rightBest = null
    for (var r1 = 0; r1 < items.length; r1++) {
      var cr = items[r1]
      if (cr.globalRow === cur.globalRow && cr.col > cur.col) {
        if (!rightBest || cr.col < rightBest.col) rightBest = cr
      }
    }
    return rightBest ? rightBest.id : items[(curIdx + 1) % items.length].id
  }
  if (dx < 0) {
    var leftBest = null
    for (var l1 = 0; l1 < items.length; l1++) {
      var cl = items[l1]
      if (cl.globalRow === cur.globalRow && cl.col < cur.col) {
        if (!leftBest || cl.col > leftBest.col) leftBest = cl
      }
    }
    return leftBest ? leftBest.id : items[(curIdx - 1 + items.length) % items.length].id
  }
  if (dy > 0 || dy < 0) {
    var dir = dy > 0 ? 1 : -1
    var best = null
    var bestScore = Infinity
    var bestDr = Infinity
    var bestColDiff = Infinity
    var minRow = items[0].globalRow
    var maxRowAll = items[items.length - 1].globalRow

    for (var m = 0; m < items.length; m++) {
      var cand = items[m]
      var dRow = (cand.globalRow - cur.globalRow) * dir
      if (dRow <= 0) continue
      var score = dRow * 1.0 + _crossAxisDist(cur, cand) * 2.5
      var colDiff = Math.abs(cand.col - cur.col)
      if (score < bestScore
        || (score === bestScore && dRow < bestDr)
        || (score === bestScore && dRow === bestDr && colDiff < bestColDiff)
        || (score === bestScore && dRow === bestDr && colDiff === bestColDiff && cand.col < best.col)) {
        best = cand
        bestScore = score
        bestDr = dRow
        bestColDiff = colDiff
      }
    }
    if (best) return best.id

    // Wrap to top (for dy > 0) or bottom (for dy < 0).
    var wrapRow = dir > 0 ? minRow : maxRowAll
    var wrapBest = null
    var wrapDist = Infinity
    for (var w = 0; w < items.length; w++) {
      var wc = items[w]
      if (wc.globalRow !== wrapRow) continue
      var wd = _crossAxisDist(cur, wc)
      if (wd < wrapDist || (wd === wrapDist && wc.col < wrapBest.col)) {
        wrapBest = wc
        wrapDist = wd
      }
    }
    return wrapBest ? wrapBest.id : cur.id
  }
  return cur.id
}

function effective(apps, stored, defaultNames, defaultOrder, opts) {
  var o = asObject(opts)
  var legacyCols = o.legacyCols > 0 ? Math.floor(o.legacyCols) : 4
  var maxCols = o.maxCols > 0 ? Math.floor(o.maxCols) : MAX_GRID_COLS
  var maxRows = o.maxRows > 0 ? Math.floor(o.maxRows) : MAX_GRID_ROWS
  var spans = o.spans && typeof o.spans === "object" ? o.spans : null

  var appList = asList(apps)
  var order = asList(defaultOrder)
  if (!order.length) order = DEFAULT_ORDER
  var byId = {}
  appList.forEach(function(app) { byId[app.id] = app })
  var offlineBudget = Math.max(0, MAX_LAYOUT_ITEMS - Object.keys(byId).length)

  var groups = []
  var placed = {}
  var source = asList(stored, MAX_LAYOUT_GROUPS)
  var customized = false

  source.forEach(function(entry) {
    if (!entry || typeof entry !== "object") return
    customized = true
    var group = {
      cat: typeof entry.cat === "number" ? entry.cat : -1,
      name: typeof entry.name === "string" ? entry.name : undefined,
      allCells: [],
      cells: [],
      allItems: [],
      items: []
    }
    var occ = {}
    var placeStored = function(rawId, rawRow, rawCol) {
      if (typeof rawId !== "string") return
      var id = rawId.trim()
      if (!id) return
      if (id.length > MAX_ID_CHARS) id = id.slice(0, MAX_ID_CHARS)
      if (Object.prototype.hasOwnProperty.call(placed, id)) return
      var isOnline = Object.prototype.hasOwnProperty.call(byId, id)
      if (!isOnline) {
        if (offlineBudget <= 0) return
        offlineBudget--
      }
      placed[id] = true
      var r = _clampInt(rawRow, 0, maxRows - 1)
      var c = _clampInt(rawCol, 0, maxCols - 1)
      var pos
      if (_spanFree(occ, r, c, 1, maxCols, maxRows)) {
        pos = { row: r, col: c }
      } else {
        pos = nearestFreeCell(occ, r, c, 1, maxCols, maxRows)
      }
      if (!pos) {
        var overflow = group.allCells.length
        pos = { row: Math.floor(overflow / maxCols), col: overflow % maxCols }
      } else {
        _occSet(occ, pos.row, pos.col, 1, id)
      }
      group.allCells.push({ id: id, row: pos.row, col: pos.col })
    }

    var rawCells = entry.cells
    if (rawCells && typeof rawCells === "object" && typeof rawCells.length === "number") {
      var cellLen = isFinite(rawCells.length) && rawCells.length > 0 ? Math.min(Math.floor(rawCells.length), MAX_RAW_SCAN) : 0
      for (var i = 0; i < cellLen; i++) {
        var cell = rawCells[i]
        if (!cell || typeof cell !== "object" || Array.isArray(cell)) continue
        placeStored(cell.id, cell.row, cell.col)
      }
    } else {
      var rawItems = entry.items
      if (rawItems && typeof rawItems === "object" && typeof rawItems.length === "number") {
        var itemLen = isFinite(rawItems.length) && rawItems.length > 0 ? Math.min(Math.floor(rawItems.length), MAX_RAW_SCAN) : 0
        var migRow = 0
        var migCol = 0
        for (var j = 0; j < itemLen; j++) {
          var rawMigId = rawItems[j]
          if (typeof rawMigId !== "string") continue
          var migId = rawMigId.trim()
          if (!migId) continue
          if (migId.length > MAX_ID_CHARS) migId = migId.slice(0, MAX_ID_CHARS)
          if (Object.prototype.hasOwnProperty.call(placed, migId)) continue
          var migOnline = Object.prototype.hasOwnProperty.call(byId, migId)
          if (!migOnline) {
            if (offlineBudget <= 0) continue
            offlineBudget--
          }
          placed[migId] = true
          var sp = _spanOf(migId, spans, maxCols)
          var wrapCols = Math.min(maxCols, Math.max(legacyCols, sp))
          if (migCol > 0 && migCol + sp > wrapCols) {
            migRow++
            migCol = 0
          }
          var mRow = _clampInt(migRow, 0, maxRows - 1)
          var mCol = _clampInt(migCol, 0, Math.max(0, maxCols - sp))
          var mPos = _spanFree(occ, mRow, mCol, sp, maxCols, maxRows)
            ? { row: mRow, col: mCol }
            : nearestFreeCell(occ, mRow, mCol, sp, maxCols, maxRows)
          if (!mPos) {
            var mOverflow = group.allCells.length
            mPos = { row: Math.floor(mOverflow / maxCols), col: mOverflow % maxCols }
          } else {
            _occSet(occ, mPos.row, mPos.col, sp, migId)
          }
          group.allCells.push({ id: migId, row: mPos.row, col: mPos.col })
          migRow = mPos.row
          migCol = mPos.col + sp
        }
      }
    }
    groups.push(group)
  })

  if (!groups.length) {
    order.forEach(function(cat) {
      groups.push({ cat: cat, name: undefined, allCells: [], cells: [], allItems: [], items: [] })
    })
  }

  var fresh = appList.filter(function(app) { return !placed[app.id] })
  if (order.length > 1) {
    fresh.sort(function(a, b) { return String(a.name).localeCompare(String(b.name)) })
  }
  fresh.forEach(function(app) {
    var cat = typeof app.cat === "number" && app.cat >= 0 && app.cat <= 3 ? app.cat : order[0]
    var group = null
    for (var i = 0; i < groups.length; i++) {
      if (groups[i].cat === cat) { group = groups[i]; break }
    }
    if (!group) {
      if (customized && groups.length > 0) {
        // Don't resurrect a default group the user explicitly removed; place
        // new apps into the last existing group instead.
        group = groups[groups.length - 1]
      } else {
        group = { cat: cat, name: undefined, allCells: [], cells: [], allItems: [], items: [] }
        groups.push(group)
      }
    }
    var sp = _spanOf(app.id, spans, maxCols)
    var pos = firstFreeCell(group.allCells, sp, { legacyCols: legacyCols, maxCols: maxCols, maxRows: maxRows, spans: spans })
    if (!pos) {
      var overflow = group.allCells.length
      pos = { row: Math.floor(overflow / maxCols), col: overflow % maxCols }
    }
    group.allCells.push({ id: app.id, row: pos.row, col: pos.col })
  })

  groups.forEach(function(group) {
    group.allCells.sort(_cmpCell)
    group.cells = group.allCells.filter(function(c) {
      return Object.prototype.hasOwnProperty.call(byId, c.id)
    })
    group.allItems = group.allCells.map(function(c) { return c.id })
    group.items = group.cells.map(function(c) { return c.id })
    group.label = group.name !== undefined ? group.name : String((defaultNames || {})[group.cat] || "")
    group.shown = group.items.length > 0 || group.cat === -1 || group.name !== undefined
  })
  return groups
}

function serialize(groups) {
  var remaining = MAX_LAYOUT_ITEMS
  return asList(groups, MAX_LAYOUT_GROUPS).map(function(group) {
    var allCells = _groupAllCells(group, 4)
    allCells.sort(_cmpCell)
    var cells = remaining > 0 ? allCells.slice(0, remaining) : []
    remaining -= cells.length
    var items = cells.map(function(c) { return c.id })
    var out = {
      cat: group.cat,
      items: items,
      cells: cells.map(function(c) { return { id: c.id, row: c.row, col: c.col } })
    }
    if (group.name !== undefined) out.name = group.name
    return out
  })
}

function copy(groups) {
  return asList(groups).map(function(group) {
    var allItems = asList(group.allItems || group.items)
    var items = asList(group.items)
    var allCells = _groupAllCells(group, 4)
    var onlineSet = {}
    for (var i = 0; i < items.length; i++) onlineSet[items[i]] = true
    var cells = (group.cells && typeof group.cells === "object" && typeof group.cells.length === "number")
      ? asList(group.cells).map(function(c) {
        return {
          id: String(c.id),
          row: Math.max(0, Math.floor(Number(c.row) || 0)),
          col: Math.max(0, Math.floor(Number(c.col) || 0))
        }
      })
      : allCells.filter(function(c) { return !!onlineSet[c.id] })
    return {
      cat: group.cat,
      name: group.name,
      allItems: allItems,
      items: items,
      allCells: allCells,
      cells: cells,
      shown: group.shown
    }
  })
}

// Moves an online app to `toIndex` (visible index before the move) in `toGroup`.
// Offline items stay in their relative positions inside `allItems`.
function moveItem(groups, id, toGroup, toIndex) {
  var next = copy(groups)
  if (toGroup < 0 || toGroup >= next.length) return serialize(next)

  var fromGroup = -1
  var fromVisible = -1
  var fromAll = -1
  for (var i = 0; i < next.length && fromGroup < 0; i++) {
    var vis = next[i].items.indexOf(id)
    if (vis >= 0) {
      fromGroup = i
      fromVisible = vis
      fromAll = next[i].allItems.indexOf(id)
    }
  }
  if (fromGroup < 0 || fromAll < 0) return serialize(next)

  var targetVisible = next[toGroup].items.slice()
  var insertVis = toIndex
  if (fromGroup === toGroup) {
    targetVisible.splice(fromVisible, 1)
    if (fromVisible < insertVis) insertVis--
  }
  insertVis = Math.max(0, Math.min(insertVis, targetVisible.length))
  var anchorId = insertVis < targetVisible.length ? targetVisible[insertVis] : null

  next[fromGroup].allItems.splice(fromAll, 1)
  if (fromGroup !== toGroup) {
    next[fromGroup].allCells = next[fromGroup].allCells.filter(function(c) { return c.id !== id })
  }

  var targetAll = next[toGroup].allItems
  var insertAll = anchorId !== null ? targetAll.indexOf(anchorId) : targetAll.length
  if (insertAll < 0) insertAll = targetAll.length
  targetAll.splice(insertAll, 0, id)
  next[toGroup].allCells = _denseCells(targetAll, 4)
  return serialize(next)
}

function moveItemToCell(groups, id, toGroup, toRow, toCol, opts) {
  var o = asObject(opts)
  var maxCols = o.maxCols > 0 ? Math.floor(o.maxCols) : MAX_GRID_COLS
  var maxRows = o.maxRows > 0 ? Math.floor(o.maxRows) : MAX_GRID_ROWS
  var spans = o.spans && typeof o.spans === "object" ? o.spans : null

  var next = copy(groups)
  if (toGroup < 0 || toGroup >= next.length) return serialize(next)

  var fromGroup = -1
  var fromCellIdx = -1
  for (var i = 0; i < next.length && fromGroup < 0; i++) {
    var cells = next[i].allCells
    for (var j = 0; j < cells.length; j++) {
      if (cells[j].id === id) {
        fromGroup = i
        fromCellIdx = j
        break
      }
    }
  }
  if (fromGroup < 0) return serialize(next)

  var fromCell = next[fromGroup].allCells[fromCellIdx]
  var dragSpan = _spanOf(id, spans, maxCols)
  var tRow = _clampInt(toRow, 0, maxRows - 1)
  var tCol = _clampInt(toCol, 0, Math.max(0, maxCols - dragSpan))

  // Self-vacate dragged item first.
  next[fromGroup].allCells.splice(fromCellIdx, 1)

  var toGroupObj = next[toGroup]
  var hasItemsList = toGroupObj.items && typeof toGroupObj.items === "object" && typeof toGroupObj.items.length === "number"
  var toOnlineSet = {}
  if (hasItemsList) {
    var ti = asList(toGroupObj.items)
    for (var oi = 0; oi < ti.length; oi++) toOnlineSet[ti[oi]] = true
  }

  var onlineHits = []
  var offlineHits = []
  var keptToCells = []
  for (var k = 0; k < toGroupObj.allCells.length; k++) {
    var c = toGroupObj.allCells[k]
    var cSpan = _spanOf(c.id, spans, maxCols)
    if (c.row === tRow && c.col < tCol + dragSpan && tCol < c.col + cSpan) {
      var isOnline = hasItemsList ? !!toOnlineSet[c.id] : true
      if (isOnline) onlineHits.push(c)
      else offlineHits.push(c)
    } else {
      keptToCells.push(c)
    }
  }

  var byCol = function(a, b) {
    if (a.col !== b.col) return a.col - b.col
    return a.id < b.id ? -1 : (a.id > b.id ? 1 : 0)
  }
  onlineHits.sort(byCol)
  offlineHits.sort(byCol)

  var toOcc = _buildOcc(keptToCells, spans, undefined, maxCols)
  var placeHits = function(list, occMap, outArr) {
    for (var h = 0; h < list.length; h++) {
      var hit = list[h]
      var sp = _spanOf(hit.id, spans, maxCols)
      var pos = nearestFreeCell(occMap, hit.row, hit.col, sp, maxCols, maxRows)
      if (!pos) return false
      _occSet(occMap, pos.row, pos.col, sp, hit.id)
      outArr.push({ id: hit.id, row: pos.row, col: pos.col })
    }
    return true
  }

  var swapped = false
  if (onlineHits.length === 1) {
    var other = onlineHits[0]
    var otherSpan = _spanOf(other.id, spans, maxCols)
    if (otherSpan <= dragSpan) {
      if (fromGroup === toGroup) {
        var trialOcc = _buildOcc(keptToCells, spans, undefined, maxCols)
        _occSet(trialOcc, tRow, tCol, dragSpan, id)
        if (_spanFree(trialOcc, fromCell.row, fromCell.col, otherSpan, maxCols, maxRows)) {
          _occSet(trialOcc, fromCell.row, fromCell.col, otherSpan, other.id)
          var outSame = keptToCells.slice()
          outSame.push({ id: id, row: tRow, col: tCol })
          outSame.push({ id: other.id, row: fromCell.row, col: fromCell.col })
          if (!placeHits(offlineHits, trialOcc, outSame)) return serialize(groups)
          toGroupObj.allCells = outSame
          swapped = true
        }
      } else {
        var fromOcc = _buildOcc(next[fromGroup].allCells, spans, undefined, maxCols)
        if (_spanFree(fromOcc, fromCell.row, fromCell.col, otherSpan, maxCols, maxRows)) {
          _occSet(toOcc, tRow, tCol, dragSpan, id)
          var outTo = keptToCells.slice()
          outTo.push({ id: id, row: tRow, col: tCol })
          if (!placeHits(offlineHits, toOcc, outTo)) return serialize(groups)
          toGroupObj.allCells = outTo
          next[fromGroup].allCells.push({ id: other.id, row: fromCell.row, col: fromCell.col })
          swapped = true
        }
      }
    }
  }

  if (!swapped) {
    _occSet(toOcc, tRow, tCol, dragSpan, id)
    var outFallback = keptToCells.slice()
    outFallback.push({ id: id, row: tRow, col: tCol })
    if (onlineHits.length > 0 && !placeHits(onlineHits, toOcc, outFallback)) return serialize(groups)
    if (offlineHits.length > 0 && !placeHits(offlineHits, toOcc, outFallback)) return serialize(groups)
    toGroupObj.allCells = outFallback
  }

  // Sync allItems from sorted allCells on affected groups.
  next[fromGroup].allCells.sort(_cmpCell)
  next[fromGroup].allItems = next[fromGroup].allCells.map(function(c) { return c.id })
  if (toGroup !== fromGroup) {
    toGroupObj.allCells.sort(_cmpCell)
    toGroupObj.allItems = toGroupObj.allCells.map(function(c) { return c.id })
  }
  return serialize(next)
}

function renameGroup(groups, index, name) {
  var next = copy(groups)
  if (index < 0 || index >= next.length) return serialize(next)
  next[index].name = String(name || "").replace(/[\x00-\x1f\x7f]/g, " ").trim().slice(0, 40)
  return serialize(next)
}

function addGroup(groups) {
  var next = copy(groups)
  if (next.length >= MAX_LAYOUT_GROUPS) return serialize(next)
  next.push({ cat: -1, name: "", allItems: [], items: [], allCells: [], cells: [], shown: true })
  return serialize(next)
}

// Moves a shown group up (-1) or down (+1) past the nearest shown neighbour.
function shiftGroup(groups, index, delta) {
  var next = copy(groups)
  if (index < 0 || index >= next.length || !delta) return null
  var step = delta < 0 ? -1 : 1
  var swapWith = -1
  for (var i = index + step; i >= 0 && i < next.length; i += step) {
    if (next[i].shown) { swapWith = i; break }
  }
  if (swapWith < 0) return null
  var tmp = next[index]
  next[index] = next[swapWith]
  next[swapWith] = tmp
  return serialize(next)
}

// Folds a group's apps into its nearest shown neighbour (previous first)
// and drops it. Returns null when it is the only shown group left.
function removeGroup(groups, index) {
  var next = copy(groups)
  if (index < 0 || index >= next.length) return null
  var target = -1
  for (var i = index - 1; i >= 0 && target < 0; i--) if (groups[i].shown) target = i
  for (var j = index + 1; j < next.length && target < 0; j++) if (groups[j].shown) target = j
  if (target < 0) return null
  var targetCells = next[target].allCells.slice()
  var folded = next[index].allCells.slice()
  folded.sort(_cmpCell)
  for (var k = 0; k < folded.length; k++) {
    var pos = firstFreeCell(targetCells, 1, { legacyCols: 4, maxCols: MAX_GRID_COLS, maxRows: MAX_GRID_ROWS })
    if (!pos) pos = { row: Math.floor(targetCells.length / MAX_GRID_COLS), col: targetCells.length % MAX_GRID_COLS }
    targetCells.push({ id: folded[k].id, row: pos.row, col: pos.col })
  }
  targetCells.sort(_cmpCell)
  next[target].allCells = targetCells
  next[target].allItems = targetCells.map(function(c) { return c.id })
  next.splice(index, 1)
  return serialize(next)
}

// Apps in layout order, for the compact favorites view and keyboard nav.
function flatten(groups) {
  var out = []
  asList(groups).forEach(function(group) { asList(group.items).forEach(function(id) { out.push(id) }) })
  return out
}

// Steady widths ---------------------------------------------------------
//
// Hosted widgets that show live numbers (CPU %, temperatures, fan speeds)
// change width on every refresh. Laying out by the live width moves every
// neighbour each time, so Pocket Tray lays out by a steady width instead and
// centres the widget inside it. Nothing here knows about any one widget: it
// only sees the width a widget reports, so it works for any widget.
//
// The rules, per widget:
//  - Widths are rounded up to `quantum`, so jitter inside a step never moves.
//  - Modest growth (up to `growRatio` times the kept width) is kept at once:
//    that is a readout getting longer (9% to 100%), and readouts flip back
//    and forth faster than any hold could confirm.
//  - Bigger growth shows at once (nothing overlaps) but is only kept once it
//    has held for `holdMs`; a one-frame spike shifts once and comes back.
//  - Shrinking within `shrinkRatio` of the kept width is ignored: that is a
//    readout getting shorter. A drop below it that lasts `shrinkMs` is a
//    change of mode (a player going idle), and the kept width follows it.
//  - `cap` bounds what is kept (not what is shown); `floor` is a width the
//    widget declared itself (its `steadyWidth`), never shrunk below.
//
// State: { kept, shown, growSince, growMin, lowSince, lowMax }, -1 = not
// timing. Times are milliseconds from any clock.

var STEADY_DEFAULTS = { quantum: 8, growRatio: 1.5, holdMs: 3000, shrinkRatio: 0.6, shrinkMs: 30000, cap: 0, floor: 0 }

function steadyQuantize(width, quantum) {
  if (!(quantum > 0)) return width
  // The small epsilon keeps 16.0000001 from rounding up a whole step.
  return Math.ceil(width / quantum - 1e-6) * quantum
}

function steadyOptions(opts) {
  var o = {}
  var src = asObject(opts)
  for (var k in STEADY_DEFAULTS) {
    var v = Number(src[k])
    o[k] = isFinite(v) && v >= 0 ? v : STEADY_DEFAULTS[k]
  }
  return o
}

function steadyPending(state) {
  return !!state && (state.growSince >= 0 || state.lowSince >= 0)
}

function steadyStep(prev, live, now, opts) {
  var o = steadyOptions(opts)
  var floor = steadyQuantize(o.floor, o.quantum)
  var limit = function(w) { return o.cap > 0 ? Math.min(w, Math.max(o.cap, floor)) : w }
  var w = Number(live)
  // Hidden, zero-sized or nonsense: remember what we had, stop any timing.
  if (!isFinite(w) || w <= 0) {
    if (!prev) return null
    return { kept: Math.max(prev.kept, floor), shown: Math.max(prev.kept, floor),
      growSince: -1, growMin: 0, lowSince: -1, lowMax: 0 }
  }
  var q = steadyQuantize(w, o.quantum)
  if (!prev) {
    var first = Math.max(limit(q), floor)
    return { kept: first, shown: Math.max(first, q), growSince: -1, growMin: 0, lowSince: -1, lowMax: 0 }
  }
  var kept = Math.max(prev.kept, floor)
  var next = { kept: kept, shown: 0, growSince: -1, growMin: 0, lowSince: -1, lowMax: 0 }
  if (q > kept && q <= kept * o.growRatio) {
    next.kept = Math.max(kept, limit(q))
  } else if (q > kept) {
    next.growSince = prev.growSince >= 0 ? prev.growSince : now
    next.growMin = prev.growSince >= 0 ? Math.min(prev.growMin, q) : q
    if (now - next.growSince >= o.holdMs) {
      next.kept = Math.max(kept, limit(next.growMin))
      // Still wider than what was kept (it dipped during the hold): start a
      // new hold from here, so a width it settles at is learned too.
      var room = limit(q) > next.kept
      next.growSince = room ? now : -1
      next.growMin = room ? q : 0
    }
  } else if (q < kept * o.shrinkRatio) {
    next.lowSince = prev.lowSince >= 0 ? prev.lowSince : now
    next.lowMax = prev.lowSince >= 0 ? Math.max(prev.lowMax, q) : q
    if (now - next.lowSince >= o.shrinkMs) {
      next.kept = Math.max(next.lowMax, floor)
      next.lowSince = -1
      next.lowMax = 0
    }
  }
  next.shown = Math.max(next.kept, q)
  return next
}

function steadySame(a, b) {
  if (!a || !b) return a === b
  return a.kept === b.kept && a.shown === b.shown && a.growSince === b.growSince
    && a.growMin === b.growMin && a.lowSince === b.lowSince && a.lowMax === b.lowMax
}

// Lays cells of the given widths end to end: where each starts, and the total.
function stackOffsets(widths) {
  var offsets = []
  var total = 0
  asList(widths).forEach(function(w) {
    offsets.push(total)
    var n = Number(w)
    total += isFinite(n) && n > 0 ? n : 0
  })
  return { offsets: offsets, total: total }
}

// Edge tabs --------------------------------------------------------------
//
// The Pocket suite's own apps don't sit among the other widgets: each is a tab
// on the card's side, and hovering one slides out a peek. Everything here is
// what that needs to know about them. Lengths are for Style.space(): the
// design's 38 / 50 / 62 on a 440 wide tray, on this tray's 336.

var SUITE_APPS = [
  { id: "lucievol.pocket-hifi", kind: "hifi", name: "Pocket HiFi", accent: "#FFD60A" },
  { id: "lucievol.pocket-tv", kind: "tv", name: "Pocket TV", accent: "#FF3B30" },
  { id: "lucievol.pocket-cam", kind: "cam", name: "Pocket Cam", accent: "#30D158" }
]
var SUITE_INK = "#1C1C1E"
var TAB_SHORT = 29
var TAB_MEDIUM = 38
var TAB_MAX = 47
var TAB_HEIGHT = 40
var TAB_GAP = 5
var TAB_TOP = 12
var PEEK_WIDTH = 237
var MAX_ART_URL = 2048

function suiteApp(id) {
  for (var i = 0; i < SUITE_APPS.length; i++) if (SUITE_APPS[i].id === id) return SUITE_APPS[i]
  return null
}

function isSuiteApp(id) {
  return suiteApp(id) !== null
}

// The tabs to show for the widget IDs in the tray section, top to bottom.
function suiteTabs(ids) {
  var list = asList(ids)
  return SUITE_APPS.map(function(app) { return app.id }).filter(function(id) { return list.indexOf(id) !== -1 })
}

function withoutSuite(ids) {
  return asList(ids).filter(function(id) { return !isSuiteApp(id) })
}

// The on-bar list with one ID put in or taken out. Favorites stay as they are,
// so an older Pocket Tray still finds its stars.
function toggledOnBar(list, id) {
  var current = asList(list).map(String)
  return current.indexOf(id) !== -1 ? current.filter(function(v) { return v !== id }) : current.concat([id])
}

// closed, open, paused, live; for Cam also hidden (an app gets the card or the
// hidden picture), inUse (it doesn't say what the app gets) and unknown.
// `snap` is { running, playing, hasMedia } for a player, { camState } for Cam.
function suiteState(kind, snap) {
  var s = asObject(snap)
  if (kind === "cam") {
    var states = { onAir: "live", covered: "hidden", inUse: "inUse", idle: "open", stopped: "closed" }
    return Object.prototype.hasOwnProperty.call(states, s.camState) ? states[s.camState] : "unknown"
  }
  if (!s.running) return "closed"
  if (s.playing) return "live"
  return s.hasMedia ? "paused" : "open"
}

function tabExtent(state) {
  return state === "live" ? TAB_MAX : (state === "closed" ? TAB_SHORT : TAB_MEDIUM)
}

function tabGlyph(kind, state) {
  if (kind === "cam") {
    if (state === "hidden") return "pocket-cam-hidden.svg"
    return state === "live" || state === "inUse" ? "pocket-cam-live.svg" : "pocket-cam-idle.svg"
  }
  return "pocket-" + kind + (state === "live" ? "-playing.svg" : "-idle.svg")
}

function tabY(index, top, height, gap) {
  return top + index * (height + gap)
}

// The least height a card needs for its tabs to stay beside it.
function tabsHeight(count, top, height, gap) {
  return count > 0 ? top * 2 + count * height + (count - 1) * gap : 0
}

// `need` is the longest tab, the peek and the screen margin together.
function edgeSide(cardX, cardW, screenW, need) {
  var left = cardX
  var right = screenW - cardX - cardW
  if (left >= need) return "left"
  if (right >= need) return "right"
  return left >= right ? "left" : "right"
}

// Where the peek stands, in screen coordinates.
function peekRect(g) {
  var width = g.width
  var x
  if (g.side === "right") {
    x = g.cardX + g.cardW + g.tabs
    width = Math.max(1, Math.min(width, g.screenW - g.margin - x))
  } else {
    var end = g.cardX - g.tabs
    width = Math.max(1, Math.min(width, end - g.margin))
    x = end - width
  }
  var y = Math.max(g.margin, Math.min(g.cardY + g.tabY, g.screenH - g.margin - g.height))
  return { x: x, y: y, width: width, height: g.height }
}

function hasPlayerControls(kind, state) {
  return kind !== "cam" && (state === "live" || state === "paused")
}

function peekControls(kind, state) {
  return hasPlayerControls(kind, state) ? ["previous", "playPause", "next"] : ["open"]
}

function peekIsLive(kind, duration, canSeek) {
  return kind === "tv" && !canSeek && !(duration > 0)
}

function formatTime(seconds) {
  var n = Number(seconds)
  if (!isFinite(n) || n < 0) return "0:00"
  var total = Math.floor(n)
  var h = Math.floor(total / 3600), m = Math.floor((total % 3600) / 60), s = total % 60
  var two = function(v) { return (v < 10 ? "0" : "") + v }
  return h > 0 ? h + ":" + two(m) + ":" + two(s) : m + ":" + two(s)
}

// Artwork addresses come from the player's metadata.
function safeArtUrl(url) {
  var s = String(url === undefined || url === null ? "" : url)
  if (!s || s.length > MAX_ART_URL) return ""
  if (/[\x00-\x20\x7f]/.test(s)) return ""
  if (s.indexOf("https://") === 0) {
    if (!/^https:\/\/[^/?#]+/.test(s)) return ""
    if (/^https:\/\/[^/?#]*@/.test(s)) return ""
    return s
  }
  if (s.indexOf("file:///") === 0) {
    if (/[?#]/.test(s)) return ""
    if (/(?:^|\/)\.\.(?:\/|$)/.test(s.slice(7))) return ""
    return s
  }
  return ""
}
