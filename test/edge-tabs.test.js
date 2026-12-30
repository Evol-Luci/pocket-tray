// Run: node test/edge-tabs.test.js
const fs = require("fs")
const path = require("path")
const assert = require("assert")

const source = fs.readFileSync(path.join(__dirname, "..", "TrayLayout.js"), "utf8").replace(/^\.pragma library.*$/m, "")
const L = new Function(source + `; return {
  effective, moveItem, serialize, flatten,
  SUITE_APPS, isSuiteApp, suiteTabs, withoutSuite, toggledOnBar, suiteState, tabExtent, TAB_MAX, TAB_HEIGHT, TAB_GAP,
  tabGlyph, tabY, tabsHeight, edgeSide, peekRect, peekControls, peekIsLive, formatTime, safeArtUrl
}`)()
const HIFI = "lucievol.pocket-hifi", TV = "lucievol.pocket-tv", CAM = "lucievol.pocket-cam"

// Which widgets are suite apps, and the tab order: HiFi, TV, Cam, whatever order they come in.
assert.ok(L.isSuiteApp(HIFI) && L.isSuiteApp(TV) && L.isSuiteApp(CAM))
for (const id of ["lucievol.pocket-tray", "omarchy.audio", "", null, undefined, "pocket-hifi"]) assert.strictEqual(L.isSuiteApp(id), false)
assert.deepStrictEqual(L.suiteTabs([CAM, "omarchy.audio", HIFI, TV]), [HIFI, TV, CAM])
assert.deepStrictEqual(L.suiteTabs([CAM]), [CAM])
assert.deepStrictEqual(L.suiteTabs({ 0: TV, length: 1 }), [TV])
assert.deepStrictEqual(L.suiteTabs(null), [])
assert.deepStrictEqual(L.withoutSuite(["omarchy.audio", HIFI, "x.y", CAM]), ["omarchy.audio", "x.y"])

// A saved layout keeps the suite apps' places while they are not drawn there, also after an edit.
const saved = [{ cat: -1, name: "Fun", items: ["a", HIFI, TV, "b", CAM] }, { cat: 0, items: ["c"] }]
const infos = ["a", "b", "c"].map(id => ({ id, name: id, cat: 0 }))
const groups = L.effective(infos, saved, { 0: "" }, [0])
assert.deepStrictEqual(groups[0].items, ["a", "b"])
assert.deepStrictEqual(L.serialize(groups), [
  {
    cat: -1,
    name: "Fun",
    items: ["a", HIFI, TV, "b", CAM],
    cells: [
      { id: "a", row: 0, col: 0 },
      { id: HIFI, row: 0, col: 1 },
      { id: TV, row: 0, col: 2 },
      { id: "b", row: 0, col: 3 },
      { id: CAM, row: 1, col: 0 }
    ]
  },
  {
    cat: 0,
    items: ["c"],
    cells: [{ id: "c", row: 0, col: 0 }]
  }
])
const moved = L.moveItem(groups, "c", 0, 1)
for (const id of [HIFI, TV, CAM]) assert.ok(moved[0].items.includes(id))

// Bar placement flips one ID and nothing else.
assert.deepStrictEqual(L.toggledOnBar(["x"], TV), ["x", TV])
assert.deepStrictEqual(L.toggledOnBar(["x", TV], TV), ["x"])
assert.deepStrictEqual(L.toggledOnBar(undefined, TV), [TV])

// States.
assert.strictEqual(L.suiteState("hifi", null), "closed")
assert.strictEqual(L.suiteState("hifi", { running: false, playing: true }), "closed")
assert.strictEqual(L.suiteState("hifi", { running: true }), "open")
assert.strictEqual(L.suiteState("tv", { running: true, hasMedia: true }), "paused")
assert.strictEqual(L.suiteState("tv", { running: true, hasMedia: true, playing: true }), "live")
assert.strictEqual(L.suiteState("cam", { camState: "onAir" }), "live")
assert.strictEqual(L.suiteState("cam", { camState: "covered" }), "hidden")
assert.strictEqual(L.suiteState("cam", { camState: "inUse" }), "inUse")
assert.strictEqual(L.suiteState("cam", { camState: "idle" }), "open")
assert.strictEqual(L.suiteState("cam", { camState: "stopped" }), "closed")
for (const s of [null, {}, { camState: "unknown" }, { camState: "nonsense" }, { playing: true, running: true }])
  assert.strictEqual(L.suiteState("cam", s), "unknown", "never on air unless it says so")

// How far each sticks out: closed < open = paused < live, and only live gets the full length.
assert.ok(L.tabExtent("closed") < L.tabExtent("open"))
assert.strictEqual(L.tabExtent("open"), L.tabExtent("paused"))
assert.ok(L.tabExtent("paused") < L.tabExtent("live"))
assert.strictEqual(L.tabExtent("live"), L.TAB_MAX)
for (const s of ["hidden", "inUse", "unknown"]) assert.ok(L.tabExtent(s) < L.TAB_MAX)
// The mockup's 38 : 50 : 62 on a 440 wide tray, on this 336 wide one.
for (const [state, px] of [["closed", 38], ["open", 50], ["live", 62]])
  assert.strictEqual(L.tabExtent(state), Math.round(px * 336 / 440))

// Glyphs: solid while live, and Cam's hidden picture has its own.
assert.strictEqual(L.tabGlyph("hifi", "live"), "pocket-hifi-playing.svg")
assert.strictEqual(L.tabGlyph("hifi", "paused"), "pocket-hifi-idle.svg")
assert.strictEqual(L.tabGlyph("tv", "closed"), "pocket-tv-idle.svg")
assert.strictEqual(L.tabGlyph("cam", "live"), "pocket-cam-live.svg")
assert.strictEqual(L.tabGlyph("cam", "inUse"), "pocket-cam-live.svg")
assert.strictEqual(L.tabGlyph("cam", "hidden"), "pocket-cam-hidden.svg")
assert.strictEqual(L.tabGlyph("cam", "unknown"), "pocket-cam-idle.svg")
for (const app of L.SUITE_APPS) for (const s of ["closed", "open", "paused", "live", "hidden", "inUse", "unknown"])
  assert.ok(fs.existsSync(path.join(__dirname, "..", "icons", L.tabGlyph(app.kind, s))), app.kind + " " + s)

// Stacking.
assert.strictEqual(L.tabY(0, 12, 40, 5), 12)
assert.strictEqual(L.tabY(2, 12, 40, 5), 102)
assert.strictEqual(L.tabsHeight(3, 12, 40, 5), 154)
assert.strictEqual(L.tabsHeight(0, 12, 40, 5), 0)

// Side: left when it fits, else right when that fits, else where there is more room.
assert.strictEqual(L.edgeSide(900, 336, 1536, 290), "left")
assert.strictEqual(L.edgeSide(290, 336, 1536, 290), "left")
assert.strictEqual(L.edgeSide(289, 336, 1536, 290), "right")
assert.strictEqual(L.edgeSide(10, 336, 1536, 290), "right")
assert.strictEqual(L.edgeSide(200, 336, 700, 290), "left")
assert.strictEqual(L.edgeSide(100, 336, 700, 290), "right")

// The peek joins the tab's outer edge, lines up with its top, and stays on screen.
const g = { side: "left", cardX: 900, cardY: 40, cardW: 336, tabs: 47, tabY: 12, width: 237, height: 120, screenW: 1536, screenH: 864, margin: 5 }
assert.deepStrictEqual(L.peekRect(g), { x: 900 - 47 - 237, y: 52, width: 237, height: 120 })
assert.deepStrictEqual(L.peekRect({ ...g, side: "right" }), { x: 900 + 336 + 47, y: 52, width: 237, height: 120 })
assert.strictEqual(L.peekRect({ ...g, cardY: 800 }).y, 864 - 120 - 5)
const tight = L.peekRect({ ...g, cardX: 200 })
assert.strictEqual(tight.x, 5)
assert.strictEqual(tight.x + tight.width, 200 - 47)
const tightRight = L.peekRect({ ...g, side: "right", screenW: 1400 })
assert.ok(tightRight.x + tightRight.width <= 1395 && tightRight.x === 1283)

// What the peek offers, in keyboard order.
assert.deepStrictEqual(L.peekControls("hifi", "live"), ["previous", "playPause", "next"])
assert.deepStrictEqual(L.peekControls("tv", "paused"), ["previous", "playPause", "next"])
for (const s of ["open", "closed"]) assert.deepStrictEqual(L.peekControls("tv", s), ["open"])
for (const s of ["live", "hidden", "closed", "unknown"]) assert.deepStrictEqual(L.peekControls("cam", s), ["open"])

// LIVE follows Pocket TV's own panel: no length and no seeking. HiFi has none.
assert.strictEqual(L.peekIsLive("tv", 0, false), true)
assert.strictEqual(L.peekIsLive("tv", 0, true), false)
assert.strictEqual(L.peekIsLive("tv", 90, false), false)
assert.strictEqual(L.peekIsLive("hifi", 0, false), false)

assert.strictEqual(L.formatTime(65.9), "1:05")
assert.strictEqual(L.formatTime(3723), "1:02:03")
for (const v of [-1, NaN, Infinity, undefined, "x"]) assert.strictEqual(L.formatTime(v), "0:00")

// Artwork addresses come from the player: only web and local pictures.
assert.strictEqual(L.safeArtUrl("https://i.ytimg.com/vi/x/hq.jpg"), "https://i.ytimg.com/vi/x/hq.jpg")
assert.strictEqual(L.safeArtUrl("file:///tmp/a.png"), "file:///tmp/a.png")
for (const v of [
  "http://x/a.png",
  "qrc:/a",
  "image://icon/x",
  "javascript:1",
  "data:image/svg+xml,<svg/>",
  "",
  null,
  "https://x/" + "a".repeat(3000),
  "https://user:pass@example.com/a.png",
  "file:///tmp/../etc/passwd",
  "file:///tmp/a.png?x=1",
  "file:///tmp/a.png#frag",
  "https://example.com/a b.png",
  "https:///nohost"
])
  assert.strictEqual(L.safeArtUrl(v), "", "should reject " + String(v))
console.log("edge tabs: all pass")
