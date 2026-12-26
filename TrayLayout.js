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
//     items: [app key, ...] }
//
// Effective form (what the UI draws) resolves default labels, keeps the full
// ordered key list in `allItems` (so offline apps keep their exact slot), and
// exposes only currently running apps in `items`.

var CAT_HARDWARE = 0
var CAT_SYSTEM = 1
var CAT_APPS = 2
var CAT_COMMS = 3
var DEFAULT_ORDER = [CAT_APPS, CAT_COMMS, CAT_SYSTEM, CAT_HARDWARE]

var MAX_TRAY_ITEMS = 64
var MAX_MENU_ITEMS = 200
var MAX_MENU_DEPTH = 8
var MAX_LABEL_CHARS = 256
var MAX_TOOLTIP_CHARS = 512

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
function asList(value) {
  if (Array.isArray(value)) return value.slice()
  if (value && typeof value === "object" && typeof value.length === "number") {
    var out = []
    for (var i = 0; i < value.length; i++) out.push(value[i])
    return out
  }
  return []
}

function asObject(value) {
  return value && typeof value === "object" && !Array.isArray(value) ? value : {}
}

// Strips ASCII control characters (keeping newlines only when requested) and
// truncates long D-Bus strings cleanly with an ellipsis.
function clampText(value, maxChars, allowNewlines) {
  var str = String(value === undefined || value === null ? "" : value)
  str = allowNewlines
    ? str.replace(/[\x00-\x09\x0b-\x1f\x7f]+/g, "")
    : str.replace(/[\x00-\x1f\x7f]+/g, " ")
  var lim = maxChars > 0 ? maxChars : MAX_LABEL_CHARS
  return str.length > lim ? str.substring(0, lim) + "\u2026" : str
}

// Neutralizes markup-shaped input for shared Omarchy tooltip sinks whose
// internal Text uses Text.AutoText.
function safeTooltip(value) {
  return clampText(String(value === undefined || value === null ? "" : value).replace(/[<>]/g, ""), MAX_TOOLTIP_CHARS, true)
}

// App-supplied icon sources (D-Bus tray & menu icons) are accepted only from
// Quickshell's own in-process image providers (image://icon, image://qspixmap).
function safeAppIconSource(src) {
  var s = String(src === undefined || src === null ? "" : src)
  return s.indexOf("image://") === 0 ? s : ""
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
  if (raw.indexOf("wine-") === 0) return raw
  var stripped = raw.replace(/[_-]?\d+$/, "")
  return stripped !== "" ? stripped : raw
}

function trayKeyFor(rawId, used) {
  var base = normalizeRawId(rawId) || "unknown"
  var key = base
  var n = 2
  while (used[key]) {
    key = base + "#" + n
    n++
  }
  used[key] = true
  return { key: key, dupIndex: n > 2 ? n - 1 : 0 }
}

// Builds the single canonical, capped list of reporting tray items with stable
// deduplicated keys. `passiveStatus` is Status.Passive (typically 0).
function buildTrayEntries(rawItems, layout, passiveStatus) {
  var list = asList(rawItems)
  var passive = passiveStatus === undefined ? 0 : passiveStatus
  var used = {}
  var out = []
  for (var i = 0; i < list.length && out.length < MAX_TRAY_ITEMS; i++) {
    var item = list[i]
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

function effective(apps, stored, defaultNames, defaultOrder) {
  var appList = asList(apps)
  var order = asList(defaultOrder)
  if (!order.length) order = DEFAULT_ORDER
  var byId = {}
  appList.forEach(function(app) { byId[app.id] = app })

  var groups = []
  var placed = {}
  var source = asList(stored)
  var customized = false

  source.forEach(function(entry) {
    if (!entry || typeof entry !== "object") return
    customized = true
    var group = {
      cat: typeof entry.cat === "number" ? entry.cat : -1,
      name: typeof entry.name === "string" ? entry.name : undefined,
      allItems: [],
      items: []
    }
    asList(entry.items).forEach(function(id) {
      if (typeof id !== "string" || placed[id]) return
      placed[id] = true
      group.allItems.push(id)
      if (byId[id]) group.items.push(id)
    })
    groups.push(group)
  })

  if (!groups.length) {
    order.forEach(function(cat) {
      groups.push({ cat: cat, name: undefined, allItems: [], items: [] })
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
        group = { cat: cat, name: undefined, allItems: [], items: [] }
        groups.push(group)
      }
    }
    group.allItems.push(app.id)
    group.items.push(app.id)
  })

  groups.forEach(function(group) {
    group.label = group.name !== undefined ? group.name : String((defaultNames || {})[group.cat] || "")
    group.shown = group.items.length > 0 || group.cat === -1 || group.name !== undefined
  })
  return groups
}

function serialize(groups) {
  return asList(groups).map(function(group) {
    var out = { cat: group.cat, items: asList(group.allItems || group.items) }
    if (group.name !== undefined) out.name = group.name
    return out
  })
}

function copy(groups) {
  return asList(groups).map(function(group) {
    return {
      cat: group.cat,
      name: group.name,
      allItems: asList(group.allItems || group.items),
      items: asList(group.items),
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

  var targetAll = next[toGroup].allItems
  var insertAll = anchorId !== null ? targetAll.indexOf(anchorId) : targetAll.length
  if (insertAll < 0) insertAll = targetAll.length
  targetAll.splice(insertAll, 0, id)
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
  next.push({ cat: -1, name: "", allItems: [], items: [], shown: true })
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
  next[target].allItems = next[target].allItems.concat(next[index].allItems)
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
  return s.length <= MAX_ART_URL && /^(https:\/\/|file:\/\/\/)/.test(s) ? s : ""
}
