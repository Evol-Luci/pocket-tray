// Run: node test/layout.test.js
const fs = require("fs")
const path = require("path")
const assert = require("assert")

const source = fs.readFileSync(path.join(__dirname, "..", "TrayLayout.js"), "utf8").replace(/^\.pragma library.*$/m, "")
const L = new Function(source + `; return {
  CAT_HARDWARE, CAT_SYSTEM, CAT_APPS, CAT_COMMS,
  MAX_TRAY_ITEMS, MAX_RAW_SCAN, MAX_LAYOUT_GROUPS, MAX_LAYOUT_ITEMS,
  MAX_WIDGET_COLS, MAX_WIDGET_ROWS, MAX_GRID_COLS, MAX_GRID_ROWS,
  MAX_MENU_ITEMS, MAX_MENU_DEPTH, MAX_LABEL_CHARS, MAX_TOOLTIP_CHARS, MAX_ID_CHARS,
  asList, asObject, clampText, safeTooltip, safeAppIconSource,
  layoutHasWidget, ownedByOmarchy, normalizeRawId, trayKeyFor, buildTrayEntries,
  listHasKey, isAyatanaIndicator, opensMenuOnClick, filterScore, moveGridCursor,
  moveGroupedCursor, moveSparseCursor, assignWidgetIds,
  spanForWidth, groupBounds, dragBounds, nearestFreeCell, firstFreeCell, resolveSpans,
  inferCategory, effective, serialize, copy, moveItem, moveItemToCell, renameGroup, addGroup, shiftGroup, removeGroup, flatten,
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

// QML variant-list proxy support via asList() and bounded slicing.
const variantProxy = { 0: "a", 1: "b", length: 2 }
assert.deepStrictEqual(L.asList(variantProxy), ["a", "b"])
assert.deepStrictEqual(L.asList(null), [])
{
  const limitedProxy = new Proxy({ length: 1000 }, {
    get(target, prop) {
      if (prop === "length") return target.length
      const idx = Number(prop)
      if (Number.isInteger(idx)) {
        if (idx >= 3) throw new Error("asList read past limit at index " + idx)
        return "v" + idx
      }
      return target[prop]
    }
  })
  assert.deepStrictEqual(L.asList(limitedProxy, 3), ["v0", "v1", "v2"])
  assert.deepStrictEqual(L.asList(["a", "b", "c", "d"], 2), ["a", "b"])
  assert.deepStrictEqual(L.asList(["a", "b"], 0), ["a", "b"])
  assert.deepStrictEqual(L.asList(["a", "b"], -5), ["a", "b"])
  assert.deepStrictEqual(L.asList(["a", "b"], Infinity), ["a", "b"])
}

// Sanitization, bounds, and markup neutralization (Plugin UI Safety).
assert.strictEqual(L.clampText("hello\x00\x07world", 20, false), "hello world")
assert.strictEqual(L.clampText("abcdef", 4, false), "abcd\u2026")
assert.strictEqual(L.safeTooltip('<img src="https://example.invalid/x">Hi\nLine2'), 'img src="https://example.invalid/x"Hi\nLine2')
assert.strictEqual(L.safeAppIconSource("image://icon/steam"), "image://icon/steam")
assert.strictEqual(L.safeAppIconSource("image://qspixmap/42"), "image://qspixmap/42")
assert.strictEqual(L.safeAppIconSource("image://other/example"), "")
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
assert.strictEqual(L.normalizeRawId("a".repeat(200)).length, 128)
assert.strictEqual(L.normalizeRawId("wine-" + "x".repeat(200)).length, 128)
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
// buildTrayEntries iterates directly and stops at MAX_TRAY_ITEMS / MAX_RAW_SCAN.
{
  let passiveMaxIdx = -1
  const passiveProxy = new Proxy({ length: 100000 }, {
    get(target, prop) {
      if (prop === "length") return target.length
      const idx = Number(prop)
      if (Number.isInteger(idx)) {
        if (idx >= 600) throw new Error("buildTrayEntries scanned past cap at " + idx)
        if (idx > passiveMaxIdx) passiveMaxIdx = idx
        return { id: "p_" + idx, status: 0 }
      }
      return target[prop]
    }
  })
  assert.deepStrictEqual(L.buildTrayEntries(passiveProxy, {}, 0), [])
  assert.strictEqual(passiveMaxIdx, L.MAX_RAW_SCAN - 1)

  let activeMaxIdx = -1
  const activeProxy = new Proxy({ length: 100000 }, {
    get(target, prop) {
      if (prop === "length") return target.length
      const idx = Number(prop)
      if (Number.isInteger(idx)) {
        if (idx >= 600) throw new Error("buildTrayEntries scanned past cap at " + idx)
        if (idx > activeMaxIdx) activeMaxIdx = idx
        return { id: "a_" + idx, status: 1 }
      }
      return target[prop]
    }
  })
  assert.strictEqual(L.buildTrayEntries(activeProxy, {}, 0).length, L.MAX_TRAY_ITEMS)
  assert.strictEqual(activeMaxIdx, L.MAX_TRAY_ITEMS - 1)
  assert.deepStrictEqual(L.buildTrayEntries(null, {}, 0), [])
  assert.deepStrictEqual(L.buildTrayEntries("not-a-list", {}, 0), [])
  assert.deepStrictEqual(L.buildTrayEntries({}, {}, 0), [])
}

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

// Grouped 2D keyboard navigation respects visual rows inside each group.
{
  // Codex's case: 2 groups of 1 item, cols=5.
  const twoSingles = [{ items: ["a"] }, { items: ["b"] }]
  assert.strictEqual(L.moveGroupedCursor(twoSingles, 0, 0, 1, 5), 1)
  assert.strictEqual(L.moveGroupedCursor(twoSingles, 1, 0, 1, 5), 0)
  assert.strictEqual(L.moveGroupedCursor(twoSingles, 0, 0, -1, 5), 1)
  assert.strictEqual(L.moveGroupedCursor(twoSingles, 0, -1, 0, 5), 1)
  assert.strictEqual(L.moveGroupedCursor(twoSingles, 1, 1, 0, 5), 0)

  // Uneven multi-row groups with empty group skipped and short row column clamp.
  const uneven = [
    { items: [] },
    { items: ["a", "b", "c", "d", "e", "f"] }, // rows [0,1,2,3], [4,5]
    { items: [] },
    { items: ["g", "h", "i"] } // row [6,7,8]
  ]
  assert.strictEqual(L.moveGroupedCursor(uneven, 3, 0, 1, 4), 5) // col 3 clamps to col 1
  assert.strictEqual(L.moveGroupedCursor(uneven, 5, 0, 1, 4), 7) // col 1 -> row 2 col 1
  assert.strictEqual(L.moveGroupedCursor(uneven, 8, 0, 1, 4), 2) // col 2 wraps to row 0 col 2
  assert.strictEqual(L.moveGroupedCursor(uneven, 0, 0, -1, 4), 6) // wraps to last row col 0
  assert.strictEqual(L.moveGroupedCursor(uneven, 0, -1, 0, 4), 8) // left wraps to end
  assert.strictEqual(L.moveGroupedCursor(uneven, 8, 1, 0, 4), 0) // right wraps to start
  assert.strictEqual(L.moveGroupedCursor(uneven, 2, 0, 0, 4), 2)
  assert.strictEqual(L.moveGroupedCursor([{ items: [] }, null], 0, 0, 1, 4), -1)
  assert.strictEqual(L.moveGroupedCursor([], 0, 1, 0, 4), -1)
}

// Deterministic, parent-independent widget ID assignment.
{
  const single = L.assignWidgetIds([{ widgetKey: "omarchy.clock#5", moduleName: "omarchy.clock" }])
  assert.deepStrictEqual(single, { "omarchy.clock#5": { id: "omarchy.clock", dupIndex: 0 } })

  const forward = L.assignWidgetIds([
    { widgetKey: "omarchy.indicators#11", moduleName: "omarchy.indicators" },
    { widgetKey: "omarchy.indicators#12", moduleName: "omarchy.indicators" }
  ])
  const reversed = L.assignWidgetIds([
    { widgetKey: "omarchy.indicators#12", moduleName: "omarchy.indicators" },
    { widgetKey: "omarchy.indicators#11", moduleName: "omarchy.indicators" }
  ])
  const expectedInd = {
    "omarchy.indicators#11": { id: "omarchy.indicators", dupIndex: 0 },
    "omarchy.indicators#12": { id: "omarchy.indicators#2", dupIndex: 2 }
  }
  assert.deepStrictEqual(forward, expectedInd)
  assert.deepStrictEqual(reversed, expectedInd)

  // Numeric serial ordering (#2 before #10) and duplicate widgetKey dedup.
  const serials = L.assignWidgetIds([
    { widgetKey: "omarchy.cpu#10", moduleName: "omarchy.cpu" },
    { widgetKey: "omarchy.cpu#2", moduleName: "omarchy.cpu" },
    { widgetKey: "omarchy.cpu#2", moduleName: "omarchy.cpu" },
    null,
    undefined,
    { widgetKey: "", moduleName: "omarchy.empty" },
    { widgetKey: "", moduleName: "" }
  ])
  assert.deepStrictEqual(serials, {
    "omarchy.cpu#2": { id: "omarchy.cpu", dupIndex: 0 },
    "omarchy.cpu#10": { id: "omarchy.cpu#2", dupIndex: 2 }
  })
}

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

// Saved layout bounds: MAX_LAYOUT_GROUPS (32) and MAX_LAYOUT_ITEMS (256).
{
  const manyGroups = Array.from({ length: L.MAX_LAYOUT_GROUPS + 10 }, (_, i) => ({
    cat: -1,
    name: "G" + i,
    items: ["off_" + i]
  }))
  const effGroups = L.effective([], manyGroups, names)
  assert.strictEqual(effGroups.length, L.MAX_LAYOUT_GROUPS)
  assert.strictEqual(L.addGroup(effGroups).length, L.MAX_LAYOUT_GROUPS)
  assert.strictEqual(L.serialize(manyGroups).length, L.MAX_LAYOUT_GROUPS)

  // Earlier groups flooded with offline items must not evict online apps in a later group.
  const offlineFlood = Array.from({ length: L.MAX_LAYOUT_ITEMS + 50 }, (_, i) => "offline_" + i)
  const floodedStored = [
    { cat: -1, name: "Heavy", items: offlineFlood },
    { cat: -1, name: "Later", items: ["slack", "steam", "  bt  ", "", "x".repeat(200)] }
  ]
  const bounded = L.effective(apps, floodedStored, names)
  const totalAll = bounded.reduce((sum, g) => sum + g.allItems.length, 0)
  assert.strictEqual(totalAll, L.MAX_LAYOUT_ITEMS)
  // Every online app stays in its stored group (or fresh group if absent from stored).
  assert.ok(bounded[1].items.includes("slack"))
  assert.ok(bounded[1].items.includes("steam"))
  assert.ok(bounded[1].items.includes("bt"))
  assert.ok(bounded[0].allItems.includes("offline_0"))
  assert.ok(bounded.some(g => g.items.includes("discord")))
  assert.ok(bounded.some(g => g.items.includes("nm")))

  // Online apps exceeding MAX_LAYOUT_ITEMS are still all preserved.
  const manyOnline = Array.from({ length: L.MAX_LAYOUT_ITEMS + 5 }, (_, i) => ({
    id: "online_" + i,
    name: "Online " + i,
    cat: L.CAT_APPS
  }))
  const onlineStored = [
    { cat: -1, name: "Mix", items: ["drop_me_1", "drop_me_2"].concat(manyOnline.map(a => a.id)) }
  ]
  const onlineBounded = L.effective(manyOnline, onlineStored, names)
  assert.strictEqual(onlineBounded[0].items.length, manyOnline.length)
  assert.strictEqual(onlineBounded[0].allItems.includes("drop_me_1"), false)

  // serialize enforces MAX_LAYOUT_ITEMS globally across groups in tail order.
  const bigSerialized = L.serialize([
    { cat: 0, allItems: Array.from({ length: 200 }, (_, i) => "a" + i) },
    { cat: 1, allItems: Array.from({ length: 100 }, (_, i) => "b" + i) },
    { cat: 2, allItems: ["c0"] }
  ])
  assert.strictEqual(bigSerialized.length, 3)
  assert.strictEqual(bigSerialized[0].items.length, 200)
  assert.strictEqual(bigSerialized[1].items.length, 56)
  assert.strictEqual(bigSerialized[2].items.length, 0)
}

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

// Sparse 2D grid layout engine -------------------------------------------
{
  // Constants
  assert.strictEqual(L.MAX_WIDGET_COLS, 12)
  assert.strictEqual(L.MAX_WIDGET_ROWS, 12)
  assert.strictEqual(L.MAX_GRID_COLS, 16)
  assert.strictEqual(L.MAX_GRID_ROWS, 16)

  // spanForWidth
  assert.strictEqual(L.spanForWidth(0, 48, 8, 0, 12), 1)
  assert.strictEqual(L.spanForWidth(-5, 48, 8, 0, 12), 1)
  assert.strictEqual(L.spanForWidth(NaN, 48, 8, 0, 12), 1)
  assert.strictEqual(L.spanForWidth(48, 48, 8, 0, 12), 1)
  assert.strictEqual(L.spanForWidth(49, 48, 8, 0, 12), 2)
  assert.strictEqual(L.spanForWidth(104, 48, 8, 0, 12), 2)
  assert.strictEqual(L.spanForWidth(92, 48, 8, 12, 12), 2)
  assert.strictEqual(L.spanForWidth(100, 48, 8, 12, 12), 3)
  assert.strictEqual(L.spanForWidth(2000, 48, 8, 0, 6), 6)
  assert.strictEqual(L.spanForWidth(2000, 48, 8, 0, 0), L.MAX_WIDGET_COLS)

  // dragBounds (+1 expansion & ceilings)
  assert.deepStrictEqual(L.dragBounds(0, 0, 12, 12), { cols: 2, rows: 2, canExpandRight: true, canExpandBottom: true })
  assert.deepStrictEqual(L.dragBounds(4, 2, 12, 12), { cols: 5, rows: 3, canExpandRight: true, canExpandBottom: true })
  assert.deepStrictEqual(L.dragBounds(11, 12, 12, 12), { cols: 12, rows: 12, canExpandRight: true, canExpandBottom: false })
  assert.deepStrictEqual(L.dragBounds(12, 12, 12, 12), { cols: 12, rows: 12, canExpandRight: false, canExpandBottom: false })

  // groupBounds empty
  assert.deepStrictEqual(L.groupBounds([]), { rows: 0, cols: 0 })
  assert.deepStrictEqual(L.groupBounds([{ id: "w", row: 1, col: 3 }], { w: 2 }), { rows: 2, cols: 5 })

  // Legacy items -> sparse cells migration & corrupt coordinate clamping
  const legacy = [{ cat: -1, name: "L", items: ["a", "b", "c", "d", "e"] }]
  const legacyApps = ["a", "b", "c", "d", "e"].map(id => ({ id, name: id, cat: 0 }))
  const migrated = L.effective(legacyApps, legacy, { 0: "" }, [0], { legacyCols: 3 })
  assert.deepStrictEqual(migrated[0].cells, [
    { id: "a", row: 0, col: 0 },
    { id: "b", row: 0, col: 1 },
    { id: "c", row: 0, col: 2 },
    { id: "d", row: 1, col: 0 },
    { id: "e", row: 1, col: 1 }
  ])
  assert.deepStrictEqual(migrated[0].items, ["a", "b", "c", "d", "e"])

  const corruptStored = [{
    cat: -1,
    name: "Corrupt",
    cells: [
      { id: "a", row: -5, col: 99 },
      { id: "b", row: -1, col: 99 }, // collides with clamped "a" at (0, 11)
      { id: "c", row: "bad", col: NaN },
      { id: "d", row: 2.9, col: 1.7 },
      { id: "a", row: 5, col: 5 }, // duplicate id ignored
      null,
      { id: "", row: 0, col: 0 }
    ]
  }]
  const corruptApps = ["a", "b", "c", "d"].map(id => ({ id, name: id, cat: 0 }))
  const cleaned = L.effective(corruptApps, corruptStored, { 0: "" }, [0], { maxCols: 12, maxRows: 12 })
  const byIdCell = Object.fromEntries(cleaned[0].cells.map(c => [c.id, [c.row, c.col]]))
  assert.deepStrictEqual(byIdCell.a, [0, 11])
  assert.deepStrictEqual(byIdCell.b, [0, 10]) // nudged left on same row
  assert.deepStrictEqual(byIdCell.c, [0, 0])
  assert.deepStrictEqual(byIdCell.d, [2, 1])

  // Lonely icon at (2, 4) preserves leading/interior empty cells and auto-trims trailing empty space when moved to (1, 1)
  const lonelyStored = [{ cat: -1, name: "Sparse", cells: [{ id: "solo", row: 2, col: 4 }] }]
  let lonely = L.effective([{ id: "solo", name: "Solo", cat: 0 }], lonelyStored, { 0: "" }, [0], { maxCols: 12, maxRows: 12 })
  assert.deepStrictEqual(lonely[0].cells, [{ id: "solo", row: 2, col: 4 }])
  assert.deepStrictEqual(L.groupBounds(lonely[0].cells), { rows: 3, cols: 5 })
  const lonelyMoved = L.moveItemToCell(lonely, "solo", 0, 1, 1, { maxCols: 12, maxRows: 12 })
  lonely = L.effective([{ id: "solo", name: "Solo", cat: 0 }], lonelyMoved, { 0: "" }, [0], { maxCols: 12, maxRows: 12 })
  assert.deepStrictEqual(lonely[0].cells, [{ id: "solo", row: 1, col: 1 }])
  assert.deepStrictEqual(L.groupBounds(lonely[0].cells), { rows: 2, cols: 2 })

  // Offline item retains { row, col } in allCells without expanding online groupBounds and yields to live drop
  const offStored = [{
    cat: -1,
    name: "Mix",
    cells: [
      { id: "live", row: 0, col: 1 },
      { id: "ghost", row: 3, col: 6 }
    ]
  }]
  let mix = L.effective([{ id: "live", name: "Live", cat: 0 }], offStored, { 0: "" }, [0], { maxCols: 12, maxRows: 12 })
  assert.deepStrictEqual(L.groupBounds(mix[0].cells), { rows: 1, cols: 2 })
  assert.deepStrictEqual(L.groupBounds(mix[0].allCells), { rows: 4, cols: 7 })
  assert.deepStrictEqual(mix[0].allCells.find(c => c.id === "ghost"), { id: "ghost", row: 3, col: 6 })
  const droppedOnGhost = L.moveItemToCell(mix, "live", 0, 3, 6, { maxCols: 12, maxRows: 12 })
  mix = L.effective([{ id: "live", name: "Live", cat: 0 }], droppedOnGhost, { 0: "" }, [0], { maxCols: 12, maxRows: 12 })
  assert.deepStrictEqual(mix[0].cells.find(c => c.id === "live"), { id: "live", row: 3, col: 6 })
  assert.deepStrictEqual(mix[0].allCells.find(c => c.id === "ghost"), { id: "ghost", row: 3, col: 7 }) // nudged right

  // nearestFreeCell deterministic order: same row 0, +1, -1, ..., then Manhattan down before up, right before left
  assert.deepStrictEqual(L.nearestFreeCell({ "2,2": true }, 2, 2, 1, 5, 5), { row: 2, col: 3 })
  assert.deepStrictEqual(L.nearestFreeCell({ "2,2": true, "2,3": true }, 2, 2, 1, 5, 5), { row: 2, col: 1 })
  const fullRow2 = { "2,0": true, "2,1": true, "2,2": true, "2,3": true, "2,4": true }
  assert.deepStrictEqual(L.nearestFreeCell(fullRow2, 2, 2, 1, 5, 5), { row: 3, col: 2 }) // down before up
  const fullRow2AndVert = Object.assign({}, fullRow2, { "3,2": true, "1,2": true })
  assert.deepStrictEqual(L.nearestFreeCell(fullRow2AndVert, 2, 2, 1, 5, 5), { row: 3, col: 3 }) // down + right
  assert.strictEqual(L.nearestFreeCell({ "0,0": true, "0,1": true, "1,0": true, "1,1": true }, 0, 0, 1, 2, 2), null)

  // firstFreeCell fills inside [0 .. max(activeCols, legacyCols)-1] before starting new row
  assert.deepStrictEqual(L.firstFreeCell([{ id: "a", row: 0, col: 0 }, { id: "b", row: 0, col: 2 }], 1, { legacyCols: 4 }), { row: 0, col: 1 })
  assert.deepStrictEqual(L.firstFreeCell(
    [{ id: "a", row: 0, col: 0 }, { id: "b", row: 0, col: 1 }, { id: "c", row: 0, col: 2 }, { id: "d", row: 0, col: 3 }],
    1, { legacyCols: 4 }
  ), { row: 1, col: 0 })

  // moveItemToCell: 2-col self-vacate shift right by 1
  let selfG = L.effective([{ id: "wide", name: "Wide", cat: 0 }], [{ cat: -1, name: "W", cells: [{ id: "wide", row: 0, col: 0 }] }], { 0: "" }, [0])
  let selfS = L.moveItemToCell(selfG, "wide", 0, 0, 1, { spans: { wide: 2 }, maxCols: 12, maxRows: 12 })
  assert.deepStrictEqual(selfS[0].cells, [{ id: "wide", row: 0, col: 1 }])

  // moveItemToCell: right-edge clamp for 2-col widget
  selfS = L.moveItemToCell(selfG, "wide", 0, 0, 15, { spans: { wide: 2 }, maxCols: 12, maxRows: 12 })
  assert.deepStrictEqual(selfS[0].cells, [{ id: "wide", row: 0, col: 10 }])

  // moveItemToCell: 1-to-1 same-span swap (same-group)
  const swapApps = [{ id: "a", name: "A", cat: 0 }, { id: "b", name: "B", cat: 0 }]
  const swapG = L.effective(swapApps, [
    { cat: -1, name: "G0", cells: [{ id: "a", row: 0, col: 0 }, { id: "b", row: 0, col: 2 }] },
    { cat: -1, name: "G1", cells: [] }
  ], { 0: "" }, [0])
  const sameSwapped = L.moveItemToCell(swapG, "a", 0, 0, 2, { maxCols: 12, maxRows: 12 })
  assert.deepStrictEqual(sameSwapped[0].cells, [{ id: "b", row: 0, col: 0 }, { id: "a", row: 0, col: 2 }])

  // moveItemToCell: 1-to-1 same-span swap (cross-group)
  const crossG = L.effective(swapApps, [
    { cat: -1, name: "G0", cells: [{ id: "a", row: 0, col: 1 }] },
    { cat: -1, name: "G1", cells: [{ id: "b", row: 2, col: 3 }] }
  ], { 0: "" }, [0])
  const crossSwapped = L.moveItemToCell(crossG, "a", 1, 2, 3, { maxCols: 12, maxRows: 12 })
  assert.deepStrictEqual(crossSwapped[0].cells, [{ id: "b", row: 0, col: 1 }])
  assert.deepStrictEqual(crossSwapped[1].cells, [{ id: "a", row: 2, col: 3 }])

  // moveItemToCell: 2-col displacing two 1-col items via BFS nudge
  const dispApps = ["wide", "a", "b"].map(id => ({ id, name: id, cat: 0 }))
  const dispG = L.effective(dispApps, [{
    cat: -1,
    name: "D",
    cells: [
      { id: "a", row: 0, col: 1 },
      { id: "b", row: 0, col: 2 },
      { id: "wide", row: 1, col: 0 }
    ]
  }], { 0: "" }, [0])
  const dispS = L.moveItemToCell(dispG, "wide", 0, 0, 1, { spans: { wide: 2, a: 1, b: 1 }, maxCols: 12, maxRows: 12 })
  const dispMap = Object.fromEntries(dispS[0].cells.map(c => [c.id, [c.row, c.col]]))
  assert.deepStrictEqual(dispMap.wide, [0, 1])
  assert.deepStrictEqual(dispMap.a, [0, 0])
  assert.deepStrictEqual(dispMap.b, [0, 3])

  // moveItemToCell: saturated grid returns unchanged pre-move state
  const satApps = ["x", "y", "z", "w", "extra"].map(id => ({ id, name: id, cat: 0 }))
  const satG = L.effective(satApps, [
    { cat: -1, name: "Full", cells: [{ id: "x", row: 0, col: 0 }, { id: "y", row: 0, col: 1 }, { id: "z", row: 1, col: 0 }, { id: "w", row: 1, col: 1 }] },
    { cat: -1, name: "Src", cells: [{ id: "extra", row: 0, col: 0 }] }
  ], { 0: "" }, [0], { maxCols: 2, maxRows: 2 })
  const satAfter = L.moveItemToCell(satG, "extra", 0, 0, 0, { spans: { extra: 1, x: 2 }, maxCols: 2, maxRows: 2 })
  assert.deepStrictEqual(satAfter, L.serialize(satG))

  // moveItemToCell: invalid id or out-of-bounds group returns unchanged
  assert.deepStrictEqual(L.moveItemToCell(swapG, "missing", 0, 0, 0, { maxCols: 12, maxRows: 12 }), L.serialize(swapG))
  assert.deepStrictEqual(L.moveItemToCell(swapG, "a", 99, 0, 0, { maxCols: 12, maxRows: 12 }), L.serialize(swapG))

  // resolveSpans: non-destructive nudge on temporary span 1 -> 2
  const savedCells = [{ id: "a", row: 0, col: 0 }, { id: "b", row: 0, col: 1 }]
  const snapshot = JSON.stringify(savedCells)
  const widened = L.resolveSpans(savedCells, { a: 2, b: 1 }, 12, 12)
  assert.deepStrictEqual(widened, [
    { id: "a", row: 0, col: 0, span: 2 },
    { id: "b", row: 0, col: 2, span: 1 }
  ])
  assert.strictEqual(JSON.stringify(savedCells), snapshot) // never mutates input
  const restored = L.resolveSpans(savedCells, { a: 1, b: 1 }, 12, 12)
  assert.deepStrictEqual(restored, [
    { id: "a", row: 0, col: 0, span: 1 },
    { id: "b", row: 0, col: 1, span: 1 }
  ])

  // moveSparseCursor: jumping over holes, span overlap priority, wrap-around
  const navGroups = [{
    shown: true,
    cells: [
      { id: "wide", row: 0, col: 0 }, // spans [0, 1]
      { id: "topR", row: 0, col: 4 },
      { id: "botL", row: 2, col: 1 },
      { id: "botR", row: 2, col: 4 }
    ]
  }]
  const navSpans = { wide: 2 }
  assert.strictEqual(L.moveSparseCursor([], "", 1, 0, navSpans), "")
  assert.strictEqual(L.moveSparseCursor(navGroups, "", 1, 0, navSpans), "wide")
  assert.strictEqual(L.moveSparseCursor(navGroups, "wide", 1, 0, navSpans), "topR") // jumps hole
  assert.strictEqual(L.moveSparseCursor(navGroups, "topR", -1, 0, navSpans), "wide")
  assert.strictEqual(L.moveSparseCursor(navGroups, "topR", 1, 0, navSpans), "botL") // wraps to next in reading order
  assert.strictEqual(L.moveSparseCursor(navGroups, "wide", -1, 0, navSpans), "botR") // wraps to prev in reading order
  assert.strictEqual(L.moveSparseCursor(navGroups, "botL", 0, -1, navSpans), "wide") // span overlap priority
  assert.strictEqual(L.moveSparseCursor(navGroups, "wide", 0, 1, navSpans), "botL") // span overlap priority
  assert.strictEqual(L.moveSparseCursor(navGroups, "topR", 0, 1, navSpans), "botR")
  assert.strictEqual(L.moveSparseCursor(navGroups, "botR", 0, 1, navSpans), "topR") // wraps to top
  assert.strictEqual(L.moveSparseCursor(navGroups, "topR", 0, -1, navSpans), "botR") // wraps to bottom
  assert.strictEqual(L.moveSparseCursor(navGroups, "wide", 0, -1, navSpans), "botL") // wraps to bottom closest span

  // removeGroup folds items via firstFreeCell filling sparse holes
  const foldApps = ["a", "c", "d"].map(id => ({ id, name: id, cat: 0 }))
  const foldG = L.effective(foldApps, [
    { cat: -1, name: "G0", cells: [{ id: "a", row: 0, col: 0 }, { id: "c", row: 0, col: 2 }] },
    { cat: -1, name: "G1", cells: [{ id: "d", row: 0, col: 0 }] }
  ], { 0: "" }, [0])
  const folded = L.removeGroup(foldG, 1)
  assert.deepStrictEqual(folded[0].cells, [
    { id: "a", row: 0, col: 0 },
    { id: "d", row: 0, col: 1 },
    { id: "c", row: 0, col: 2 }
  ])

  // Span-aware legacy migration prevents wide widgets from colliding with neighbors.
  const migApps = ["wide", "a", "b", "c", "d"].map(id => ({ id, name: id, cat: 0 }))
  const migG = L.effective(migApps, [
    { cat: -1, name: "System", items: ["wide", "a", "b", "c", "d"] }
  ], { 0: "" }, [0], { legacyCols: 6, maxCols: 12, maxRows: 12, spans: { wide: 3 } })
  assert.deepStrictEqual(migG[0].cells, [
    { id: "wide", row: 0, col: 0 },
    { id: "a", row: 0, col: 3 },
    { id: "b", row: 0, col: 4 },
    { id: "c", row: 0, col: 5 },
    { id: "d", row: 1, col: 0 }
  ])
}

// Independent Favorites sparse widget layout & app rail order
{
  const opts = { legacyCols: 6, maxCols: L.MAX_WIDGET_COLS, maxRows: L.MAX_WIDGET_ROWS, spans: { wA: 2, wB: 1, wC: 1 } }
  const fullWidgets = L.effective(
    [{ id: "wA", name: "Alpha", cat: 0 }, { id: "wB", name: "Beta", cat: 0 }, { id: "wC", name: "Gamma", cat: 0 }],
    [{ cat: 0, cells: [{ id: "wC", row: 0, col: 0 }, { id: "wA", row: 1, col: 1 }, { id: "wB", row: 1, col: 4 }] }],
    { 0: "" }, [0], opts
  )
  const fullBefore = JSON.stringify(L.serialize(fullWidgets))

  // Initial uncustomized Favorites widget layout preserves Full Tray order (wC, wA, wB)
  const favSeeded = L.effective(
    L.flatten(fullWidgets).map(id => ({ id, name: id, cat: 0 })),
    undefined, { 0: "" }, [0], opts
  )
  assert.deepStrictEqual(favSeeded[0].items, ["wC", "wA", "wB"])
  assert.deepStrictEqual(favSeeded[0].cells, [
    { id: "wC", row: 0, col: 0 },
    { id: "wA", row: 0, col: 1 },
    { id: "wB", row: 0, col: 3 }
  ])

  // Moving a favorite widget to a sparse cell (row 2, col 4) never mutates Full Tray
  const savedFavWidgets = L.moveItemToCell(favSeeded, "wB", 0, 2, 4, opts)
  assert.strictEqual(JSON.stringify(L.serialize(fullWidgets)), fullBefore)
  const favReloaded = L.effective(
    L.flatten(fullWidgets).map(id => ({ id, name: id, cat: 0 })),
    savedFavWidgets, { 0: "" }, [0], opts
  )
  assert.deepStrictEqual(
    favReloaded[0].cells.find(c => c.id === "wB"),
    { id: "wB", row: 2, col: 4 }
  )

  // Unstarring wB and re-starring it remembers its sparse cell
  const withoutB = L.effective(
    [{ id: "wC", name: "wC", cat: 0 }, { id: "wA", name: "wA", cat: 0 }],
    savedFavWidgets, { 0: "" }, [0], opts
  )
  assert.deepStrictEqual(withoutB[0].items, ["wC", "wA"])
  assert.deepStrictEqual(withoutB[0].allCells.find(c => c.id === "wB"), { id: "wB", row: 2, col: 4 })

  const restoredB = L.effective(
    [{ id: "wC", name: "wC", cat: 0 }, { id: "wA", name: "wA", cat: 0 }, { id: "wB", name: "wB", cat: 0 }],
    L.serialize(withoutB), { 0: "" }, [0], opts
  )
  assert.deepStrictEqual(restoredB[0].cells.find(c => c.id === "wB"), { id: "wB", row: 2, col: 4 })

  // Dropping another favorite (wC) onto unstarred/offline wB's saved cell nudges wB cleanly
  const nudgedSaved = L.moveItemToCell(withoutB, "wC", 0, 2, 4, opts)
  assert.deepStrictEqual(nudgedSaved[0].cells.find(c => c.id === "wC"), { id: "wC", row: 2, col: 4 })
  const nudgedB = nudgedSaved[0].cells.find(c => c.id === "wB")
  assert.ok(nudgedB, "offline favorite cell is preserved")
  assert.ok(!(nudgedB.row === 2 && nudgedB.col === 4), "offline favorite cell is nudged off target cell")

  // Independent Favorites app rail order + offline favorite memory
  const fullApps = L.effective(
    [{ id: "app1", name: "One", cat: 2 }, { id: "app2", name: "Two", cat: 2 }, { id: "app3", name: "Three", cat: 2 }],
    [{ cat: 2, items: ["app2", "app1", "app3"] }],
    { 2: "" }, [2]
  )
  const favAppsSeeded = L.effective(
    L.flatten(fullApps).map(id => ({ id, name: id, cat: 0 })),
    undefined, { 0: "" }, [0]
  )
  assert.deepStrictEqual(favAppsSeeded[0].items, ["app2", "app1", "app3"])

  const savedFavApps = L.moveItem(favAppsSeeded, "app3", 0, 0)
  assert.deepStrictEqual(savedFavApps[0].items, ["app3", "app2", "app1"])
  assert.deepStrictEqual(fullApps[0].items, ["app2", "app1", "app3"]) // Full Tray untouched

  const favAppsOffline = L.effective(
    [{ id: "app3", name: "app3", cat: 0 }, { id: "app1", name: "app1", cat: 0 }],
    savedFavApps, { 0: "" }, [0]
  )
  assert.deepStrictEqual(favAppsOffline[0].items, ["app3", "app1"])
  assert.deepStrictEqual(favAppsOffline[0].allItems, ["app3", "app2", "app1"])

  const favAppsRestored = L.effective(
    [{ id: "app3", name: "app3", cat: 0 }, { id: "app2", name: "app2", cat: 0 }, { id: "app1", name: "app1", cat: 0 }],
    L.serialize(favAppsOffline), { 0: "" }, [0]
  )
  assert.deepStrictEqual(favAppsRestored[0].items, ["app3", "app2", "app1"])
}

// Regression: bounded malformed array-like inputs, sparse overflow, long duplicate IDs, bidi stripping
{
  assert.strictEqual(L.asList({ length: 1e9 }).length, 1024, "huge finite length is capped at MAX_LIST_SCAN")
  assert.strictEqual(L.asList({ length: 1e9 }, 16).length, 16, "explicit limit caps array-like length")
  assert.deepStrictEqual(L.asList({ length: Infinity }), [])
  assert.deepStrictEqual(L.asList({ length: -5 }), [])
  assert.deepStrictEqual(L.asList({ length: NaN }), [])

  const hugeObj = { length: 1e9, 0: { id: "stored", row: 0, col: 0 } }
  const boundedEff = L.effective([{ id: "live", name: "Live", cat: 0 }], [{ cat: 0, cells: hugeObj }], { 0: "" }, [0])
  assert.ok(boundedEff[0].items.includes("live"), "online entry preserved with huge malformed cells")
  assert.ok(boundedEff[0].allCells.some(c => c.id === "stored"), "valid leading stored cell kept")

  const hugeItemsObj = { length: 1e9, 0: "stored-item" }
  const boundedItemsEff = L.effective([{ id: "live", name: "Live", cat: 0 }], [{ cat: 0, items: hugeItemsObj }], { 0: "" }, [0])
  assert.ok(boundedItemsEff[0].items.includes("live"), "online entry preserved with huge malformed items")

  const manyCells = []
  const fullSpans = {}
  for (let i = 0; i < 13; i++) {
    const id = "w" + i
    manyCells.push({ id, row: i % 12, col: 0 })
    fullSpans[id] = 12
  }
  const resolvedOverflow = L.resolveSpans(manyCells, fullSpans, 12, 12)
  assert.strictEqual(resolvedOverflow.length, 13, "all 13 full-width widgets remain placed")
  assert.strictEqual(resolvedOverflow[12].row, 12, "13th full-width widget overflows to row 12")
  assert.strictEqual(resolvedOverflow[12].col, 0)

  const longId = "a".repeat(128)
  const dupEntries = L.buildTrayEntries([{ id: longId, status: 1 }, { id: longId, status: 1 }], [], 0)
  assert.strictEqual(dupEntries.length, 2)
  assert.ok(dupEntries[1].key.length <= L.MAX_ID_CHARS, "duplicate tray key stays within MAX_ID_CHARS")
  assert.ok(dupEntries[1].key.endsWith("#2"), "duplicate tray key preserves #2 suffix")
  assert.notStrictEqual(dupEntries[0].key, dupEntries[1].key)

  const dupRoundTrip = L.effective(
    dupEntries.map(e => ({ id: e.key, name: e.key, cat: 2 })),
    [{ cat: 2, cells: [{ id: dupEntries[0].key, row: 0, col: 0 }, { id: dupEntries[1].key, row: 0, col: 1 }] }],
    { 2: "" }, [2]
  )
  assert.strictEqual(dupRoundTrip[0].items.length, 2, "long duplicate IDs survive effective() round-trip")

  const longMod = "w".repeat(128)
  const widgetIds = L.assignWidgetIds([
    { widgetKey: "k#1", moduleName: longMod },
    { widgetKey: "k#2", moduleName: longMod }
  ])
  assert.ok(widgetIds["k#2"].id.length <= L.MAX_ID_CHARS, "duplicate widget ID stays within MAX_ID_CHARS")
  assert.ok(widgetIds["k#2"].id.endsWith("#2"), "duplicate widget ID preserves #2 suffix")

  assert.strictEqual(L.clampText("Safe\u061c\u202eEvil\u2066Name\u200f", 64, false), "SafeEvilName")

  const prefixModA = "p".repeat(126) + "AA"
  const prefixModB = "p".repeat(126) + "BB"
  const crossDup = L.assignWidgetIds([
    { widgetKey: "a#1", moduleName: prefixModA },
    { widgetKey: "a#2", moduleName: prefixModA },
    { widgetKey: "b#1", moduleName: prefixModB },
    { widgetKey: "b#2", moduleName: prefixModB }
  ])
  const crossIds = Object.values(crossDup).map(v => v.id)
  assert.strictEqual(new Set(crossIds).size, 4, "distinct long module names produce unique widget IDs")
  assert.ok(crossIds.every(id => id.length <= L.MAX_ID_CHARS), "all assigned widget IDs stay within MAX_ID_CHARS")
}

console.log("ok")
