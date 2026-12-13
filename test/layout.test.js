// Run: node test/layout.test.js
const fs = require("fs")
const path = require("path")
const assert = require("assert")

const source = fs.readFileSync(path.join(__dirname, "..", "TrayLayout.js"), "utf8").replace(/^\.pragma library.*$/m, "")
const L = new Function(source + `; return {
  CAT_HARDWARE, CAT_SYSTEM, CAT_APPS, CAT_COMMS,
  MAX_TRAY_ITEMS, MAX_MENU_ITEMS, MAX_MENU_DEPTH, MAX_LABEL_CHARS, MAX_TOOLTIP_CHARS,
  asList, asObject, clampText, safeTooltip, safeAppIconSource,
  layoutHasWidget, ownedByOmarchy, normalizeRawId, trayKeyFor, buildTrayEntries,
  listHasKey, isAyatanaIndicator, opensMenuOnClick, filterScore, moveGridCursor,
  inferCategory, effective, serialize, moveItem, renameGroup, addGroup, shiftGroup, removeGroup, flatten,
  PLACE_TRAY, PLACE_FAVORITE, PLACE_BAR, placementOf, nextPlacement, placementPatch,
  steadyQuantize, steadyStep, steadyPending, steadySame, stackOffsets
}`)()

// Real Quickshell SystemTray.Category enum values:
// 0 = Hardware, 1 = SystemServices, 2 = ApplicationStatus, 3 = Communications
const names = { 0: "Hardware", 1: "System", 2: "Apps", 3: "Communication" }
const apps = [
  { id: "slack", name: "Slack", cat: L.CAT_COMMS },
  { id: "discord", name: "Discord", cat: L.CAT_COMMS },
  { id: "nm", name: "Network", cat: L.CAT_SYSTEM },
  { id: "steam", name: "Steam", cat: L.CAT_APPS },
  { id: "bt", name: "Bluetooth", cat: L.CAT_HARDWARE }
]
const ids = groups => groups.map(g => g.items.join(","))

// Category inference: specific categories win; generic ApplicationStatus uses heuristics.
assert.strictEqual(L.inferCategory(L.CAT_APPS, "vesktop", "Vesktop"), L.CAT_COMMS)
assert.strictEqual(L.inferCategory(L.CAT_APPS, "tailscale-systray", "Tailscale"), L.CAT_SYSTEM)
assert.strictEqual(L.inferCategory(L.CAT_APPS, "solaar", "Solaar"), L.CAT_HARDWARE)
assert.strictEqual(L.inferCategory(L.CAT_APPS, "steam", "Steam"), L.CAT_APPS)
assert.strictEqual(L.inferCategory(L.CAT_HARDWARE, "discord", "Discord"), L.CAT_HARDWARE)
assert.strictEqual(L.inferCategory(undefined, "foo", "Foo"), L.CAT_APPS)

// QML variant-list proxy support via asList().
const variantProxy = { 0: "a", 1: "b", length: 2 }
assert.deepStrictEqual(L.asList(variantProxy), ["a", "b"])
assert.deepStrictEqual(L.asList(null), [])

// Sanitization, bounds, and markup neutralization (Plugin UI Safety).
assert.strictEqual(L.clampText("hello\x00\x07world", 20, false), "hello world")
assert.strictEqual(L.clampText("abcdef", 4, false), "abcd\u2026")
assert.strictEqual(L.safeTooltip('<img src="https://example.invalid/x">Hi\nLine2'), 'img src="https://example.invalid/x"Hi\nLine2')
assert.strictEqual(L.safeAppIconSource("image://icon/steam"), "image://icon/steam")
assert.strictEqual(L.safeAppIconSource("image://qspixmap/42"), "image://qspixmap/42")
assert.strictEqual(L.safeAppIconSource("file:///etc/passwd"), "")
assert.strictEqual(L.safeAppIconSource("https://example.invalid/a.png"), "")

// Omarchy-owned item deduplication across all 6 bar sections.
const barLayout = { left: [], centerBegin: [], center: [], centerEnd: [], right: [{ id: "omarchy.dropbox" }], tray: ["superwhisper.panel"] }
assert.strictEqual(L.ownedByOmarchy({ id: "localsend_app", title: "LocalSend" }, {}), true)
assert.strictEqual(L.ownedByOmarchy({ id: "dropbox", title: "Dropbox" }, barLayout), true)
assert.strictEqual(L.ownedByOmarchy({ id: "dropbox", title: "Dropbox" }, { right: [] }), false)
assert.strictEqual(L.ownedByOmarchy({ id: "superwhisper", title: "Superwhisper" }, barLayout), true)
assert.strictEqual(L.ownedByOmarchy({ id: "steam", title: "Steam" }, barLayout), false)

// Stable SNI key normalization & duplicate-ID disambiguation.
assert.strictEqual(L.normalizeRawId("chrome_status_icon_1"), "chrome_status_icon")
assert.strictEqual(L.normalizeRawId("chrome_status_icon_2"), "chrome_status_icon")
assert.strictEqual(L.normalizeRawId("wine-12345"), "wine-12345")
assert.strictEqual(L.normalizeRawId("12345"), "12345")
const liveEntries = L.buildTrayEntries([
  { id: "chrome_status_icon_1", title: "Chrome", status: 1 },
  { id: "chrome_status_icon_2", title: "Superhuman", status: 1 },
  { id: "chrome_status_icon_3", title: "YouTube", status: 1 },
  { id: "passive_app", title: "Hidden", status: 0 },
  { id: "localsend", title: "LocalSend", status: 1 }
], barLayout, 0)
assert.deepStrictEqual(liveEntries.map(e => e.key), ["chrome_status_icon", "chrome_status_icon#2", "chrome_status_icon#3"])
assert.deepStrictEqual(liveEntries.map(e => e.dupIndex), [0, 2, 3])
assert.strictEqual(L.listHasKey(["chrome_status_icon_1"], "chrome_status_icon", "chrome_status_icon_1"), true)
assert.strictEqual(L.listHasKey(["chrome_status_icon_1"], "chrome_status_icon#2", "chrome_status_icon_2"), false)

// 64-item cap on reporting tray items.
const flooded = Array.from({ length: 100 }, (_, i) => ({ id: "app_" + i + "_x", status: 1 }))
assert.strictEqual(L.buildTrayEntries(flooded, {}, 0).length, L.MAX_TRAY_ITEMS)

// Ayatana AppIndicator & menuOnClick overrides.
assert.strictEqual(L.isAyatanaIndicator({ id: "indicator-solaar" }), true)
assert.strictEqual(L.opensMenuOnClick({ id: "indicator-solaar", hasMenu: true, onlyMenu: false }, "indicator-solaar", []), true)
assert.strictEqual(L.opensMenuOnClick({ id: "steam", hasMenu: true, onlyMenu: false }, "steam", []), false)
assert.strictEqual(L.opensMenuOnClick({ id: "steam", hasMenu: true, onlyMenu: false }, "steam", ["steam"]), true)
assert.strictEqual(L.opensMenuOnClick({ id: "indicator-nomenu", hasMenu: false, onlyMenu: false }, "indicator-nomenu", []), false)

// Fuzzy filter & 2D grid cursor navigation.
assert.ok(L.filterScore("Tailscale VPN", "tsv") > 0)
assert.strictEqual(L.filterScore("Steam", "xyz"), 0)
assert.strictEqual(L.moveGridCursor(0, 1, 0, 4, 6), 1)
assert.strictEqual(L.moveGridCursor(0, -1, 0, 4, 6), 5)
assert.strictEqual(L.moveGridCursor(1, 0, 1, 4, 6), 5)
assert.strictEqual(L.moveGridCursor(3, 0, 1, 4, 6), 5) // clamped to last item on short bottom row

// Defaults: grouped in Apps, Communication, System, Hardware order; apps sorted by name.
let groups = L.effective(apps, [], names)
assert.deepStrictEqual(groups.filter(g => g.shown).map(g => g.label), ["Apps", "Communication", "System", "Hardware"])
assert.deepStrictEqual(ids(groups), ["steam", "discord,slack", "nm", "bt"])

// Hidden when empty.
groups = L.effective([apps[0]], [], names)
assert.deepStrictEqual(groups.filter(g => g.shown).map(g => g.label), ["Communication"])

// Move between groups, with an insertion index.
groups = L.effective(apps, [], names)
let stored = L.moveItem(groups, "steam", 1, 1)
groups = L.effective(apps, stored, names)
assert.deepStrictEqual(ids(groups), ["", "discord,steam,slack", "nm", "bt"])

// Move within a group: dropping on or right after itself is a no-op.
stored = L.moveItem(groups, "discord", 1, 0)
assert.deepStrictEqual(ids(L.effective(apps, stored, names)), ["", "discord,steam,slack", "nm", "bt"])
stored = L.moveItem(groups, "discord", 1, 1)
assert.deepStrictEqual(ids(L.effective(apps, stored, names)), ["", "discord,steam,slack", "nm", "bt"])
// ...and to the end of the same group.
stored = L.moveItem(groups, "discord", 1, 3)
assert.deepStrictEqual(ids(L.effective(apps, stored, names)), ["", "steam,slack,discord", "nm", "bt"])

// Out-of-range targets are clamped, unknown ids ignored.
stored = L.moveItem(groups, "bt", 0, 99)
assert.deepStrictEqual(ids(L.effective(apps, stored, names)), ["bt", "discord,steam,slack", "nm", ""])
assert.deepStrictEqual(L.moveItem(groups, "nope", 0, 0), L.serialize(groups))

// Rename: blank name keeps the group, as a divider.
groups = L.effective(apps, stored, names)
stored = L.renameGroup(groups, 1, "  ")
groups = L.effective(apps, stored, names)
assert.strictEqual(groups[1].label, "")
assert.strictEqual(groups[1].shown, true)
stored = L.renameGroup(groups, 1, "x".repeat(100))
assert.strictEqual(L.effective(apps, stored, names)[1].label.length, 40)

// New group is a blank, shown, custom group at the end.
stored = L.addGroup(groups)
groups = L.effective(apps, stored, names)
assert.strictEqual(groups.length, 5)
assert.strictEqual(groups[4].cat, -1)
assert.strictEqual(groups[4].shown, true)

// Shift group up/down skips hidden groups.
groups = L.effective(apps, stored, names)
assert.strictEqual(groups[3].shown, false) // Hardware is empty/hidden
stored = L.shiftGroup(groups, 4, -1) // custom group jumps past hidden index 3 to swap with System (2)
groups = L.effective(apps, stored, names)
assert.strictEqual(groups[2].cat, -1)
assert.strictEqual(groups[4].cat, L.CAT_SYSTEM)
assert.strictEqual(L.shiftGroup(groups, 0, -1), null)

// Offline apps keep their EXACT slot when the layout is saved and they return.
groups = L.effective(apps, [], names)
stored = L.moveItem(groups, "slack", 0, 0) // Apps now: [slack, steam]
const withoutSlack = apps.filter(a => a.id !== "slack")
groups = L.effective(withoutSlack, stored, names)
assert.deepStrictEqual(groups[0].items, ["steam"])
assert.deepStrictEqual(groups[0].allItems, ["slack", "steam"])
stored = L.renameGroup(groups, 0, "Mine")
groups = L.effective(apps, stored, names)
assert.deepStrictEqual(groups[0].items, ["slack", "steam"])

// Removing a group folds its apps into the previous shown group; the last
// one cannot be removed.
groups = L.effective(apps, [], names)
stored = L.removeGroup(groups, 2)
assert.deepStrictEqual(ids(L.effective(apps, stored, names)), ["steam", "discord,slack,nm", "bt"])
assert.strictEqual(L.removeGroup(L.effective([apps[0]], [], names), 1), null)
stored = L.removeGroup(L.effective(apps, [], names), 0)
assert.deepStrictEqual(ids(L.effective(apps, stored, names)), ["discord,slack,steam", "nm", "bt"])

// A removed default group does NOT resurrect when a new app of that category launches.
groups = L.effective(apps, [], names)
stored = L.removeGroup(groups, 3) // remove Hardware
const withNewHw = apps.concat([{ id: "solaar", name: "Solaar", cat: L.CAT_HARDWARE }])
groups = L.effective(withNewHw, stored, names)
assert.strictEqual(groups.length, 3)
assert.ok(groups[2].items.includes("solaar"))

// Garbage in settings is tolerated.
groups = L.effective(apps, [null, 5, { items: "x" }, { cat: "a", items: [1, "steam", "steam"] }], names)
assert.ok(groups.some(g => g.items.includes("steam")))

assert.deepStrictEqual(L.flatten(L.effective(apps, [], names)), ["steam", "discord", "slack", "nm", "bt"])

// Single-bucket mode (used for widgets): preserves input order, starts with blank heading.
const widgets = [
  { id: "w1", name: "Clock", cat: 0 },
  { id: "w2", name: "Stats", cat: 0 },
  { id: "w3", name: "Audio", cat: 0 }
]
let wGroups = L.effective(widgets, [], { 0: "" }, [0])
assert.strictEqual(wGroups.length, 1)
assert.strictEqual(wGroups[0].label, "")
assert.deepStrictEqual(wGroups[0].items, ["w1", "w2", "w3"])
let wStored = L.addGroup(wGroups)
wGroups = L.effective(widgets, wStored, { 0: "" }, [0])
wStored = L.moveItem(wGroups, "w3", 1, 0)
wGroups = L.effective(widgets, wStored, { 0: "" }, [0])
assert.deepStrictEqual(wGroups[0].items, ["w1", "w2"])
assert.deepStrictEqual(wGroups[1].items, ["w3"])


// Three placements: in-tray -> in-tray-favorite -> on-tray -> in-tray.
assert.strictEqual(L.nextPlacement(L.PLACE_TRAY), L.PLACE_FAVORITE)
assert.strictEqual(L.nextPlacement(L.PLACE_FAVORITE), L.PLACE_BAR)
assert.strictEqual(L.nextPlacement(L.PLACE_BAR), L.PLACE_TRAY)
assert.strictEqual(L.nextPlacement("bogus"), L.PLACE_FAVORITE)
// Old configs (no onTray list) keep their places.
assert.strictEqual(L.placementOf("slack", "slack", ["slack"], undefined), L.PLACE_FAVORITE)
assert.strictEqual(L.placementOf("steam", "steam", ["slack"], undefined), L.PLACE_TRAY)
// Legacy raw IDs still count; on-tray wins over a stale favorite.
assert.strictEqual(L.placementOf("chrome_status_icon", "chrome_status_icon_1", ["chrome_status_icon_1"], []), L.PLACE_FAVORITE)
assert.strictEqual(L.placementOf("slack", "slack", ["slack"], ["slack"]), L.PLACE_BAR)
// Patches keep the two lists exclusive and unhide visible placements.
assert.deepStrictEqual(
  L.placementPatch("slack", "slack", L.PLACE_BAR, { pinned: ["slack", "nm"], onTray: [], hidden: [] }),
  { pinned: ["nm"], onTray: ["slack"] })
assert.deepStrictEqual(
  L.placementPatch("slack", "slack", L.PLACE_TRAY, { pinned: [], onTray: ["slack"], hidden: [] }),
  { pinned: [], onTray: [] })
assert.deepStrictEqual(
  L.placementPatch("steam", "steam_3", L.PLACE_FAVORITE, { pinned: [], onTray: undefined, hidden: ["steam_3", "bt"] }),
  { pinned: ["steam"], onTray: [], hidden: ["bt"] })
assert.deepStrictEqual(
  L.placementPatch("x", "x", L.PLACE_FAVORITE, { pinned: { 0: "y", length: 1 }, onTray: null }),
  { pinned: ["y", "x"], onTray: [] })

// Steady widths: rounding, spike-proof growth, mode-change shrink, floor, cap.
{
  // growRatio 1 makes every growth wait for the hold, to test the hold itself.
  const o = { quantum: 8, growRatio: 1, holdMs: 3000, shrinkRatio: 0.6, shrinkMs: 30000 }
  const live = { quantum: 8, holdMs: 3000, shrinkRatio: 0.6, shrinkMs: 30000 }
  assert.strictEqual(L.steadyQuantize(16.0000001, 8), 16)
  assert.strictEqual(L.steadyQuantize(17, 8), 24)
  // First sight is kept at once.
  let s = L.steadyStep(null, 41, 0, o)
  assert.deepStrictEqual([s.kept, s.shown], [48, 48])
  // A shorter readout keeps the width; jitter in the step changes nothing.
  s = L.steadyStep(s, 35, 100, o)
  assert.deepStrictEqual([s.kept, s.shown, L.steadyPending(s)], [48, 48, false])
  // A readout getting a little longer is kept at once (they flip faster than any hold).
  {
    let r = L.steadyStep(null, 100, 0, live)
    r = L.steadyStep(r, 118, 10, live)
    assert.deepStrictEqual([r.kept, r.shown, L.steadyPending(r)], [120, 120, false])
    r = L.steadyStep(r, 101, 20, live)
    assert.deepStrictEqual([r.kept, r.shown], [120, 120])
    // Far more than the ratio still waits for the hold.
    r = L.steadyStep(r, 300, 30, live)
    assert.deepStrictEqual([r.kept, r.shown, L.steadyPending(r)], [120, 304, true])
    r = L.steadyStep(r, 101, 40, live)
    assert.deepStrictEqual([r.kept, r.shown, L.steadyPending(r)], [120, 120, false])
  }
  // A one-frame spike shows (no overlap) but is not kept.
  s = L.steadyStep(s, 90, 200, o)
  assert.deepStrictEqual([s.kept, s.shown, L.steadyPending(s)], [48, 96, true])
  s = L.steadyStep(s, 44, 300, o)
  assert.deepStrictEqual([s.kept, s.shown, L.steadyPending(s)], [48, 48, false])
  // Growth that holds is kept, at the smallest width seen while holding.
  s = L.steadyStep(s, 60, 1000, o)
  s = L.steadyStep(s, 55, 2000, o)
  assert.strictEqual(s.kept, 48)
  s = L.steadyStep(s, 60, 4000, o)
  assert.deepStrictEqual([s.kept, s.shown, L.steadyPending(s)], [56, 64, true])
  s = L.steadyStep(s, 60, 7000, o)
  assert.deepStrictEqual([s.kept, s.shown, L.steadyPending(s)], [64, 64, false])
  // A dip during the hold is kept first, then the width it settles at.
  {
    let d = L.steadyStep(null, 48, 0, o)
    d = L.steadyStep(d, 64, 0, o)
    d = L.steadyStep(d, 56, 1000, o)
    d = L.steadyStep(d, 64, 3000, o)
    assert.deepStrictEqual([d.kept, L.steadyPending(d)], [56, true])
    d = L.steadyStep(d, 64, 6000, o)
    assert.deepStrictEqual([d.kept, L.steadyPending(d)], [64, false])
  }
  // A drop within the ratio is a readout, not a mode change.
  s = L.steadyStep(s, 40, 8000, o)
  assert.deepStrictEqual([s.kept, s.shown, L.steadyPending(s)], [64, 64, false])
  // A big drop shrinks only once it lasts, to the widest width seen meanwhile.
  s = L.steadyStep(s, 20, 10000, o)
  assert.deepStrictEqual([s.kept, L.steadyPending(s)], [64, true])
  s = L.steadyStep(s, 30, 20000, o)
  s = L.steadyStep(s, 22, 40000, o)
  assert.deepStrictEqual([s.kept, s.shown, L.steadyPending(s)], [32, 32, false])
  // Coming back up before the shrink lands cancels it.
  let t = L.steadyStep({ kept: 96, shown: 96, growSince: -1, growMin: 0, lowSince: -1, lowMax: 0 }, 20, 0, o)
  t = L.steadyStep(t, 90, 1000, o)
  t = L.steadyStep(t, 20, 2000, o)
  t = L.steadyStep(t, 20, 31000, o)
  assert.strictEqual(t.kept, 96)
  // Hidden keeps the width and stops timing; unseen and hidden stays unseen.
  assert.strictEqual(L.steadyStep(null, 0, 0, o), null)
  const hid = L.steadyStep(t, 0, 99999, o)
  assert.deepStrictEqual([hid.kept, L.steadyPending(hid)], [96, false])
  assert.strictEqual(L.steadyStep(t, NaN, 0, o).kept, 96)
  // A declared width is a floor, never shrunk below; a cap bounds what is kept.
  const f = L.steadyStep(null, 20, 0, Object.assign({ floor: 60 }, o))
  assert.deepStrictEqual([f.kept, f.shown], [64, 64])
  let c = L.steadyStep(null, 500, 0, Object.assign({ cap: 200 }, o))
  assert.deepStrictEqual([c.kept, c.shown], [200, 504])
  c = L.steadyStep(c, 50, 1, Object.assign({ cap: 200 }, o))
  assert.deepStrictEqual([c.kept, c.shown], [200, 200])
  // No quantum means exact widths.
  assert.strictEqual(L.steadyStep(null, 41.5, 0, { quantum: 0 }).kept, 41.5)
  assert.ok(L.steadySame(s, Object.assign({}, s)))
  assert.ok(!L.steadySame(s, t))
}
assert.deepStrictEqual(L.stackOffsets([48, 0, 32, NaN, 16]), { offsets: [0, 48, 48, 80, 80], total: 96 })
assert.deepStrictEqual(L.stackOffsets([]), { offsets: [], total: 0 })

console.log("ok")
