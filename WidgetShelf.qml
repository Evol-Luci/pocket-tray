import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "TrayLayout.js" as TrayLayout

// Keep the shell's widget instances, input handlers and panel anchors intact.
// The built-in bar loads its tray section as a GridLayout inside sectionHost;
// this lays that grid out into customizable groups with headings or blank
// divider lines, corner star pills, and drag-and-drop reordering within and
// between groups—all using GridLayout's own row/column/margin properties so
// widgets are never reparented and their live popups keep working.
Item {
  id: shelf
  required property bool favoritesOnly
  required property bool displayed
  required property var pins
  required property var strings
  required property real viewportWidth
  property var groups: []
  property color foreground: Commons.Color.popups.text
  // Favorite stars carry Pocket Tray's light blue, on-bar stars green. On a
  // light popup a colored glyph is too faint, so there the color becomes the
  // pill's fill with dark ink.
  property color favoriteAccent: "#5AC8FA"
  property color barAccent: "#30D158"
  readonly property color pinnedAccent: favoriteAccent
  readonly property color pinnedInk: "#1C1C1E"
  // "in-tray", "in-tray-favorite" or "on-tray" for a widget ID (TrayLayout.js).
  property var placementFor: function(id) { return shelf.pins.includes(id) ? "in-tray-favorite" : "in-tray" }
  // Widgets placed on the bar, and the item on the bar that holds them.
  property var onTrayIds: []
  property Item barHost: null
  // The bar's other-orientation holder; slots left there move to barHost.
  property Item spareBarHost: null
  // Learned widths are per orientation: on a vertical bar every widget
  // reports the bar's thickness as its width.
  property bool vertical: false
  readonly property bool pinnedOnFill: {
    var b = Commons.Color.popups.background
    return 0.2126 * b.r + 0.7152 * b.g + 0.0722 * b.b > 0.6
  }
  property color barForeground: Commons.Color.foreground
  property color surfaceBackground: Commons.Color.popups.background
  property Item ghostLayer: null
  property Flickable flickable: null

  function luminance(c) {
    return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
  }
  // Hosted widgets paint in the bar's own foreground color; when a transparent
  // bar adapts to a bright/dark wallpaper that clashes with the popup card
  // background, re-ink their tiles through an alpha mask so they stay legible.
  readonly property bool needsRecolor:
    Math.abs(luminance(barForeground) - luminance(surfaceBackground)) < 0.35
      && Math.abs(luminance(foreground) - luminance(surfaceBackground)) >= 0.35

  signal togglePin(string widgetId)
  signal moved(string widgetId, int group, int index)
  signal movedToCell(string widgetId, int group, int row, int col)
  signal renamed(int group, string name)
  signal shifted(int group, int delta)
  signal removed(int group)

  readonly property alias sectionHost: host
  readonly property var grid: {
    for (var i = 0; i < host.children.length; i++) {
      var c = host.children[i]
      if (c instanceof GridLayout) return c
      if (c && ("item" in c) && c.item instanceof GridLayout) return c.item
    }
    return null
  }
  // Slots in the tray section's grid. On-tray widgets' slots are lent to
  // barHost instead, so they draw on the bar beside the Pocket icon while
  // still belonging to the tray section: same widget instance, same
  // services, popouts and hotkeys. Cycling the star again hands them back.
  // The suite's own apps are neither: their slots are lent to holders in the
  // edge tabs (EdgeTabs.qml), or to barHost like any other widget on the bar.
  // `slots` leaves them out, and with it everything laid out from it.
  property var tabHolders: ({})
  function isSuite(s) { return TrayLayout.isSuiteApp(String(s && s.moduleName || "")) }
  function hasSuiteInterface(s) {
    var app = TrayLayout.suiteApp(String(s && s.moduleName || ""))
    if (!app) return false
    var w = s.activeItem
    if (!w) return true
    if (app.kind === "cam") return "camState" in w
    if (app.kind === "hifi") return "isRunning" in w
    return "hasPlayer" in w
  }
  function isEdgeTabSlot(s) { return isSuite(s) && hasSuiteInterface(s) }
  readonly property var gridSlots: grid ? Array.from(grid.children).filter(item => "widgetKey" in item) : []
  readonly property var barSlots: barHost ? Array.from(barHost.children).filter(item => "widgetKey" in item) : []
  readonly property var spareBarSlots: spareBarHost ? Array.from(spareBarHost.children).filter(item => "widgetKey" in item) : []
  readonly property var tabSlots: {
    var out = []
    for (var id in tabHolders) out = out.concat(Array.from(tabHolders[id].children).filter(item => "widgetKey" in item))
    return out
  }
  readonly property var widgetIdMap: {
    var real = gridSlots.concat(barSlots, spareBarSlots, tabSlots, inLimbo)
      .filter(item => !!item && !item.isStandIn && !isEdgeTabSlot(item))
    return TrayLayout.assignWidgetIds(real)
  }
  function widgetIdOf(slot) {
    if (!slot) return ""
    var k = String(slot.widgetKey || "")
    var entry = k !== "" ? widgetIdMap[k] : null
    if (entry && entry.id) return entry.id
    return String(slot.moduleName || k)
  }
  function widgetDupIndexOf(slot) {
    if (!slot) return 0
    var k = String(slot.widgetKey || "")
    var entry = k !== "" ? widgetIdMap[k] : null
    return entry && entry.dupIndex ? entry.dupIndex : 0
  }
  function slotStandInKey(slot) {
    return slot ? String(slot.widgetKey || widgetIdOf(slot)) : ""
  }
  function labelForSlot(slot) {
    if (!slot) return ""
    var meta = slot.host ? slot.host.registryMetadata : null
    var base = meta ? String(meta.displayName || slot.moduleName) : String(slot.moduleName || widgetIdOf(slot))
    var dup = widgetDupIndexOf(slot)
    return dup >= 2 ? (base + " (" + dup + ")") : base
  }
  readonly property var slots: gridSlots.filter(item => !isEdgeTabSlot(item))
  // Wherever they are now, and only while the shell can load them.
  readonly property var suiteSlotById: {
    var map = {}
    var all = gridSlots.concat(barSlots, tabSlots, inLimbo.filter(item => !!item))
    for (var i = 0; i < all.length; i++) {
      var s = all[i]
      if (isEdgeTabSlot(s) && s.host && s.host.registryMetadata && s.removalPending !== true) map[String(s.moduleName)] = s
    }
    return map
  }
  // While a widget is lent to the bar, a stand-in tile keeps its place in the
  // grid, so the full tray still shows it with its green star and it can be
  // cycled back (or dragged to another group) like any other widget.
  property var standIns: ({})
  readonly property var barSlotInfos: barSlots.filter(s => widgetIdOf(s) !== "").map(s => {
    return { id: widgetIdOf(s), name: labelForSlot(s) }
  })

  // A slot moving between the drawer's window and the bar's window first
  // waits a beat in `limbo`, an item in no window at all. That lets it drop
  // its old window's render resources (re-inked icons are textures there) and
  // build fresh ones in the new window; moved straight across, a widget could
  // draw blank until the tray was closed and opened again.
  property Item limbo: null
  property var inLimbo: []
  Component { id: limboComponent; Item { visible: false } }
  Timer {
    id: limboTimer
    interval: 32
    onTriggered: shelf.syncBarSlots(true)
  }

  function wantsBar(s) {
    var id = isEdgeTabSlot(s) ? String(s.moduleName || "") : widgetIdOf(s)
    var avail = !!s.host && (!!s.host.registryMetadata || !!s.host.customType)
    return id !== "" && avail && onTrayIds.includes(id)
  }

  // Where a slot belongs: the bar, its edge tab, or the grid.
  function targetFor(s) {
    if (wantsBar(s)) return barHost
    return isEdgeTabSlot(s) && tabHolders[String(s.moduleName)] ? tabHolders[String(s.moduleName)] : grid
  }

  function syncBarSlots(land) {
    if (!grid || !barHost) return
    if (!limbo) limbo = limboComponent.createObject(null)
    var waiting = inLimbo.filter(item => !!item && item.parent === limbo)
    var all = gridSlots.filter(item => !item.isStandIn).concat(barSlots, spareBarSlots, tabSlots)
    var stillWaiting = []
    var lent = {}
    var landed = []

    // Land whatever waited a beat (only from the timer, so it really waits).
    for (var w = 0; w < waiting.length; w++) {
      var ws = waiting[w]
      if (!land) { stillWaiting.push(ws); continue }
      ws.parent = targetFor(ws)
      if (ws.parent === barHost) landed.push(ws)
    }
    // Start moves for slots on the wrong side.
    for (var i = 0; i < all.length; i++) {
      var s = all[i]
      if (s.parent !== targetFor(s)) {
        s.parent = limbo
        stillWaiting.push(s)
      }
    }
    var tracked = all.concat(waiting)
    for (var t = 0; t < tracked.length; t++) {
      // A suite app keeps its tab while it is on the bar, so it needs no stand-in.
      if (tracked[t] && !isEdgeTabSlot(tracked[t]) && wantsBar(tracked[t])) lent[slotStandInKey(tracked[t])] = tracked[t]
    }
    inLimbo = stillWaiting
    if (stillWaiting.length && (land || !limboTimer.running)) limboTimer.restart()

    var next = {}
    for (var key in standIns) {
      var stand = standIns[key]
      if (!stand) continue
      if (lent[key] && stand.source === lent[key] && stand.parent === grid) next[key] = stand
      else stand.destroy()
    }
    for (var lid in lent) {
      if (next[lid]) continue
      var made = standInComponent.createObject(grid, { source: lent[lid] })
      if (made) next[lid] = made
    }
    standIns = next
    // Picture each widget that just reached the bar for its stand-in tile.
    for (var l = 0; l < landed.length; l++) snapshotLater(landed[l])
  }

  // The stand-in shows a still of the widget as it looks on the bar, taken
  // once it has drawn there, and again whenever the full tray opens.
  function snapshotLater(slot) {
    Qt.callLater(function() { snapshotTimer.queue.push(slot); snapshotTimer.restart() })
  }
  function snapshot(slot) {
    if (!slot || slot.parent !== barHost || slot.width <= 0 || slot.height <= 0) return
    var stand = standIns[slotStandInKey(slot)]
    if (!stand) return
    slot.grabToImage(function(result) {
      try { if (stand && stand.source === slot) stand.snapshot = result } catch (e) {}
    })
  }
  function refreshSnapshots() {
    for (var i = 0; i < barSlots.length; i++) snapshotLater(barSlots[i])
  }
  Timer {
    id: snapshotTimer
    property var queue: []
    interval: 120
    onTriggered: {
      var q = queue
      queue = []
      for (var i = 0; i < q.length; i++) shelf.snapshot(q[i])
    }
  }
  Component.onCompleted: Qt.callLater(syncTrackHolders)
  Component.onDestruction: {
    destroyTrackHolders()
    for (var key in standIns) if (standIns[key]) standIns[key].destroy()
    if (limbo) limbo.destroy()
  }

  // Phantom track-holders keep empty sparse columns/rows open at exact
  // colWidth / rowContentHeight without reparenting any ModuleSlot. They
  // deliberately have NO widgetKey property so gridSlots/slots ignore them.
  property var colTrackHolders: []
  property var rowTrackHolders: []
  property var trackHoldersGrid: null

  Component {
    id: colTrackComponent
    Item {
      property int trackCol: 0
      readonly property bool isTrackHolder: true
      visible: true
      opacity: 0
      enabled: false
      implicitWidth: shelf.colWidth
      implicitHeight: 0
      Layout.row: shelf.packed.totalGridRows
      Layout.column: trackCol
      Layout.preferredWidth: shelf.colWidth
      Layout.preferredHeight: 0
      Layout.maximumHeight: 0
      Layout.topMargin: shelf.packed.totalGridRows > 0 ? -shelf.rowGap : 0
    }
  }
  Component {
    id: rowTrackComponent
    Item {
      property int trackRow: 0
      property real rowTopMargin: 0
      readonly property bool isTrackHolder: true
      visible: true
      opacity: 0
      enabled: false
      implicitWidth: 0
      implicitHeight: shelf.rowContentHeight
      Layout.row: trackRow
      Layout.column: shelf.displayCols
      Layout.preferredWidth: 0
      Layout.maximumWidth: 0
      Layout.preferredHeight: shelf.rowContentHeight
      Layout.leftMargin: -shelf.gap
      Layout.topMargin: rowTopMargin
    }
  }

  function destroyTrackHolders() {
    for (var ci = 0; ci < colTrackHolders.length; ci++) {
      if (colTrackHolders[ci]) colTrackHolders[ci].destroy()
    }
    for (var ri = 0; ri < rowTrackHolders.length; ri++) {
      if (rowTrackHolders[ri]) rowTrackHolders[ri].destroy()
    }
    colTrackHolders = []
    rowTrackHolders = []
    trackHoldersGrid = null
  }

  function syncTrackHolders() {
    if (!grid) {
      destroyTrackHolders()
      return
    }
    if (trackHoldersGrid !== grid) {
      destroyTrackHolders()
      trackHoldersGrid = grid
    }

    var neededCols = Math.max(1, shelf.displayCols)
    var nextCols = colTrackHolders.slice()
    var colsChanged = false
    while (nextCols.length > neededCols) {
      var oldC = nextCols.pop()
      if (oldC) oldC.destroy()
      colsChanged = true
    }
    for (var c = 0; c < neededCols; c++) {
      if (!nextCols[c]) {
        var ch = colTrackComponent.createObject(grid, { trackCol: c })
        if (ch) nextCols[c] = ch
        colsChanged = true
      } else if (nextCols[c].trackCol !== c) {
        nextCols[c].trackCol = c
      }
    }
    if (colsChanged) colTrackHolders = nextCols

    var metaRows = shelf.packed.rowMeta || []
    var nextRows = rowTrackHolders.slice()
    var rowsChanged = false
    while (nextRows.length > metaRows.length) {
      var oldR = nextRows.pop()
      if (oldR) oldR.destroy()
      rowsChanged = true
    }
    for (var r = 0; r < metaRows.length; r++) {
      var rm = metaRows[r]
      if (!nextRows[r]) {
        var rh = rowTrackComponent.createObject(grid, { trackRow: rm.row, rowTopMargin: rm.topMargin })
        if (rh) nextRows[r] = rh
        rowsChanged = true
      } else {
        if (nextRows[r].trackRow !== rm.row) nextRows[r].trackRow = rm.row
        if (nextRows[r].rowTopMargin !== rm.topMargin) nextRows[r].rowTopMargin = rm.topMargin
      }
    }
    if (rowsChanged) rowTrackHolders = nextRows
  }

  // Pin any foreign child added to grid (such as Omarchy's DragSpacer) below
  // the phantom col-track row so it never occupies cell (0, 0) or expands rows.
  readonly property var foreignGridChildren: grid
    ? Array.from(grid.children).filter(c => !!c && !("widgetKey" in c) && !c.isTrackHolder)
    : []
  Repeater {
    model: shelf.foreignGridChildren
    Item {
      id: foreignGuard
      required property var modelData
      Binding { target: foreignGuard.modelData; property: "Layout.row"; value: shelf.packed.totalGridRows + 1 }
      Binding { target: foreignGuard.modelData; property: "Layout.column"; value: 0 }
    }
  }

  Component {
    id: standInComponent
    Item {
      id: standIn
      property var source: null
      // ItemGrabResult kept alive so its url stays valid.
      property var snapshot: null
      readonly property bool isStandIn: true
      readonly property string widgetKey: source ? String(source.widgetKey || "") : ""
      readonly property var host: source ? source.host : null
      readonly property string moduleName: source ? String(source.moduleName || "") : ""
      readonly property string displayName: source ? shelf.labelForSlot(source) : ""
      readonly property real widgetWidth: source ? Math.max(shelf.steadyWidthOf(source), Style.space(28)) : 0
      readonly property real widgetHeight: source ? Math.max(source.widgetHeight, Style.space(24)) : 0
      implicitWidth: widgetWidth
      implicitHeight: widgetHeight
      Layout.preferredWidth: implicitWidth
      Layout.preferredHeight: implicitHeight
      Layout.alignment: Qt.AlignLeft | Qt.AlignTop

      HoverHandler { id: standInHover }
      Rectangle {
        anchors.fill: parent
        radius: Math.max(Style.space(4), Style.cornerRadius)
        color: standInHover.hovered ? Style.hoverFillFor(shelf.foreground, shelf.foreground) : "transparent"
        border.width: 1
        border.color: Qt.rgba(shelf.barAccent.r, shelf.barAccent.g, shelf.barAccent.b, 0.45)
      }
      Image {
        id: standInPicture
        anchors.centerIn: parent
        width: standIn.source ? standIn.source.width : 0
        height: standIn.source ? standIn.source.height : 0
        source: standIn.snapshot ? standIn.snapshot.url : ""
        fillMode: Image.PreserveAspectFit
        smooth: true
        visible: status === Image.Ready
      }
      Text {
        visible: !standInPicture.visible
        anchors.fill: parent
        anchors.margins: Style.space(3)
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        textFormat: Text.PlainText
        text: standIn.displayName
        elide: Text.ElideRight
        font.family: Style.font.family
        font.pixelSize: Math.max(9, Style.font.caption - 2)
        color: shelf.foreground
        opacity: 0.6
      }
      PanelToolTip {
        visible: standInHover.hovered && !shelf.dragging
        text: TrayLayout.safeTooltip(standIn.displayName + "\n" + shelf.strings.t("onTheBarTip"))
      }
    }
  }
  // Deferred so a star click never removes the cell that is handling it.
  onOnTrayIdsChanged: Qt.callLater(syncBarSlots)
  onBarHostChanged: Qt.callLater(syncBarSlots)
  onGridChanged: {
    destroyTrackHolders()
    Qt.callLater(syncTrackHolders)
    Qt.callLater(syncBarSlots)
  }
  onPackedChanged: Qt.callLater(syncTrackHolders)
  onGridSlotsChanged: Qt.callLater(syncBarSlots)
  onTabHoldersChanged: Qt.callLater(syncBarSlots)
  onSuiteSlotByIdChanged: Qt.callLater(syncBarSlots)

  // Steady widths (TrayLayout.steadyStep). Widgets with live readouts change
  // width on every refresh; everything here and on the bar is laid out by a
  // steady width per widget instead, with the widget centred inside it, so a
  // changing number never moves its neighbours. Learned from what each real
  // slot reports (never from stand-ins), for any widget, and kept for the
  // session. A widget may declare its widest normal width as `steadyWidth`.
  property var steady: ({})
  readonly property real steadyQuantum: Style.space(8)
  readonly property var steadyOpts: ({ quantum: steadyQuantum, growRatio: 1.5, holdMs: 3000, shrinkRatio: 0.6,
    shrinkMs: 30000, cap: Style.space(240) })
  readonly property var learnSlots: slots.filter(item => !item.isStandIn).concat(barSlots)
  // The width to lay a widget out by: never less than it is right now, so it
  // never overlaps a neighbour even before it has been learned.
  function steadyWidthOf(slot) {
    if (!slot) return 0
    var live = slot.widgetWidth > 0 ? slot.widgetWidth : 0
    if (live <= 0) return 0
    var st = steady[steadyKey(slot)]
    return st ? Math.max(st.shown, live) : live
  }
  // Each bar entry has its own key, so two instances of one widget learn apart.
  function steadyKey(slot) {
    return slot ? String(slot.widgetKey || slot.moduleName || "") : ""
  }
  // A slot's whole cell in the grid, and how far in from its edge the widget sits.
  function reservedOf(slot) {
    return slot.isStandIn ? slot.width : Math.max(slot.width, steadyWidthOf(slot))
  }
  function leadOf(slot) {
    return Math.floor(Math.max(0, reservedOf(slot) - slot.width) / 2)
  }
  function declaredWidth(slot) {
    var item = slot && slot.host ? slot.host.activeItem : null
    var w = item ? Number(item.steadyWidth) : 0
    return isFinite(w) && w > 0 ? w : 0
  }
  function learn(slot, now) {
    if (!slot || slot.isStandIn) return
    var id = steadyKey(slot)
    if (id === "") return
    var opts = Object.assign({ floor: declaredWidth(slot) }, steadyOpts)
    var next = TrayLayout.steadyStep(steady[id] || null, slot.widgetWidth, now === undefined ? Date.now() : now, opts)
    if (TrayLayout.steadySame(next, steady[id] || null)) return
    var map = Object.assign({}, steady)
    if (next) map[id] = next
    else delete map[id]
    steady = map
  }
  function learnAll() {
    var now = Date.now()
    for (var i = 0; i < learnSlots.length; i++) learn(learnSlots[i], now)
  }
  function relearn() {
    steady = ({})
    Qt.callLater(learnAll)
  }
  // A new font or scale makes every learned width stale.
  readonly property string steadyMetrics: [Style.font.resolvedFamily || Style.font.family, Style.font.caption, Style.bar.iconFont,
    Style.space(100)].join("|")
  onSteadyMetricsChanged: relearn()
  onVerticalChanged: relearn()
  // Growth and mode changes need time to pass with no width change to see.
  Timer {
    interval: 1000
    repeat: true
    running: shelf.learnSlots.some(s => TrayLayout.steadyPending(shelf.steady[shelf.steadyKey(s)]))
    onTriggered: shelf.learnAll()
  }
  Repeater {
    model: shelf.learnSlots
    Item {
      required property var modelData
      Connections {
        target: modelData
        function onWidgetWidthChanged() { shelf.learn(modelData) }
        function onVisibleChanged() { shelf.learn(modelData) }
      }
      Component.onCompleted: shelf.learn(modelData)
    }
  }
  // Where each widget lent to the bar starts along it, and the room they take.
  // A hidden, empty or leaving slot takes none.
  readonly property var barLayout: TrayLayout.stackOffsets(barSlots.map(s =>
    s.visible && s.widgetHeight > 0 && s.removalPending !== true ? steadyWidthOf(s) : 0))

  // A widget lent to the bar must not start the bar's own reorder drag: that
  // would treat it as a tray-section widget sitting in the wrong place.
  Repeater {
    model: shelf.barSlots
    Item {
      id: lent
      required property var modelData
      readonly property var barDragArea: {
        var kids = modelData.children
        for (var i = 0; i < kids.length; i++) if ("canReorder" in kids[i]) return kids[i]
        return null
      }
      Binding { target: lent.barDragArea; property: "enabled"; value: false; when: !!lent.barDragArea }
    }
  }
  readonly property var slotById: {
    var map = {}
    for (var i = 0; i < slots.length; i++) map[widgetIdOf(slots[i])] = slots[i]
    return map
  }
  readonly property var widgetInfos: {
    var out = []
    for (var i = 0; i < slots.length; i++) {
      var s = slots[i]
      var meta = s.host ? s.host.registryMetadata : null
      var avail = !!meta || !!(s.host && s.host.customType)
      if (!avail || s.widgetHeight <= 0) continue
      out.push({
        id: widgetIdOf(s),
        name: labelForSlot(s),
        cat: 0
      })
    }
    return out
  }
  // By placement, not the pins list: a widget in both lists is on the bar
  // (on-tray wins), and its stand-in must not show in the favorites card.
  readonly property bool hasFavorites: slots.some(item => placementFor(widgetIdOf(item)) === "in-tray-favorite" && item.widgetHeight > 0)

  readonly property real gap: Style.space(8)
  readonly property real rowGap: Style.space(6)
  readonly property real sectionGap: Style.space(4)
  readonly property real emptyDropH: Style.space(32)
  // Small overhang room for the corner star badge so it never clips at edges.
  readonly property real padRight: favoritesOnly ? 0 : Style.space(6)
  readonly property real padTop: favoritesOnly ? 0 : Style.space(4)

  readonly property real baseCellWidth: {
    var widths = []
    for (var i = 0; i < slots.length; i++) {
      var item = slots[i]
      var w = item.isStandIn ? item.widgetWidth : steadyWidthOf(item)
      var avail = !!item.host && (!!item.host.registryMetadata || !!item.host.customType)
      if (avail && item.widgetHeight > 0 && w > 0) widths.push(w)
    }
    if (!widths.length) return Style.space(40) + padRight
    widths.sort((a, b) => a - b)
    var median = widths[Math.floor(widths.length / 2)]
    return Math.max(Style.space(28), median) + padRight
  }
  readonly property real colWidth: baseCellWidth
  readonly property real rowHeight: {
    var h = Style.space(32)
    for (var i = 0; i < slots.length; i++) {
      var s = slots[i]
      var avail = !!s && !!s.host && (!!s.host.registryMetadata || !!s.host.customType)
      if (avail && s.widgetHeight > 0 && s.widgetHeight + padTop > h) h = s.widgetHeight + padTop
    }
    return h
  }
  readonly property real rowContentHeight: Math.max(0, rowHeight - padTop)
  readonly property int columns: displayCols
  readonly property int displayCols: packed.displayCols
  readonly property real desiredWidth: packed.desiredWidth
  readonly property real desiredHeight: packed.desiredHeight

  readonly property int shownCount: groups.filter(g => g.shown).length
  readonly property int firstShown: groups.findIndex(g => g.shown)
  readonly property int lastShown: {
    for (var i = groups.length - 1; i >= 0; i--) if (groups[i].shown) return i
    return -1
  }
  property int editingGroup: -1

  function spanFor(slot) {
    var w = !slot ? 0 : (slot.isStandIn ? slot.widgetWidth : steadyWidthOf(slot))
    return TrayLayout.spanForWidth(w, baseCellWidth, gap, padRight, TrayLayout.MAX_WIDGET_COLS)
  }
  readonly property var spansById: {
    var map = {}
    for (var i = 0; i < slots.length; i++) {
      map[widgetIdOf(slots[i])] = spanFor(slots[i])
    }
    return map
  }

  // Width of `span` columns starting at `col`, between whole-pixel boundaries.
  function spanPixels(col, span) {
    var pitch = colWidth + gap
    return Math.floor((col + span) * pitch) - Math.floor(col * pitch) - gap
  }

  function headerHeightFor(groupIndex, group) {
    if (favoritesOnly || !group) return 0
    var blank = group.label === ""
    if (editingGroup === groupIndex || !blank) return Style.space(24)
    if (groupIndex === firstShown) return shownCount > 1 ? Style.space(16) : Style.space(12)
    return Style.space(18)
  }

  // Packs all shown groups into sparse GridLayout (row, col, span, topMargin)
  // coordinates and computes viewport-independent desired dimensions, track
  // holder metadata, and exact header/empty-drop anchors.
  readonly property var packed: {
    var groupEntries = []
    var maxActiveCols = 0

    // First pass: resolve spans and compute bounds per shown group.
    for (var gi = 0; gi < groups.length; gi++) {
      var g = groups[gi]
      if (!g || !g.shown) {
        groupEntries.push(null)
        continue
      }
      if (favoritesOnly && (!g.items || g.items.length === 0) && (!g.cells || g.cells.length === 0)) {
        groupEntries.push(null)
        continue
      }

      var rawCells = []
      if (g.cells && g.cells.length > 0) {
        rawCells = g.cells
      } else {
        var fallbackItems = g.items || []
        var fbCols = Math.max(1, Math.min(4, fallbackItems.length))
        for (var fi = 0; fi < fallbackItems.length; fi++) {
          rawCells.push({ id: fallbackItems[fi], row: Math.floor(fi / fbCols), col: fi % fbCols })
        }
      }

      var visCells = []
      for (var k = 0; k < rawCells.length; k++) {
        var rc = rawCells[k]
        if (!rc) continue
        var s = slotById[rc.id]
        if (s && s.widgetHeight > 0) visCells.push({ id: rc.id, row: rc.row, col: rc.col })
      }

      var hh = headerHeightFor(gi, g)
      if (visCells.length === 0) {
        if (!favoritesOnly) {
          groupEntries.push({ index: gi, empty: true, headerH: hh, blockH: hh + emptyDropH + sectionGap })
        } else {
          groupEntries.push(null)
        }
        continue
      }

      var resolved = TrayLayout.resolveSpans(visCells, spansById, TrayLayout.MAX_WIDGET_COLS, TrayLayout.MAX_WIDGET_ROWS)
      var gb = TrayLayout.groupBounds(resolved, spansById)

      if (gb.cols > maxActiveCols) maxActiveCols = gb.cols
      groupEntries.push({
        index: gi,
        empty: false,
        headerH: hh,
        resolved: resolved,
        bounds: gb
      })
    }

    maxActiveCols = Math.max(1, maxActiveCols)
    var cols = dragging
      ? TrayLayout.dragBounds(maxActiveCols, 1, TrayLayout.MAX_WIDGET_COLS, TrayLayout.MAX_WIDGET_ROWS).cols
      : maxActiveCols

    // Second pass: compute placements, rowMeta, sectionMeta, and exact Y positions.
    var placements = {}
    var sectionMeta = {}
    var rowMeta = []
    var cursorY = 0
    var gridRow = 0
    var hadRows = false
    var pendingEmpty = []

    for (var ei = 0; ei < groupEntries.length; ei++) {
      var entry = groupEntries[ei]
      if (!entry) continue
      if (entry.empty) {
        pendingEmpty.push(entry)
        continue
      }

      var rowGapBefore = hadRows ? rowGap : 0
      var extraAbove = hadRows ? sectionGap : 0
      var emptyTotal = 0
      var emptyCursor = cursorY + rowGapBefore + extraAbove
      for (var pe = 0; pe < pendingEmpty.length; pe++) {
        var emp = pendingEmpty[pe]
        sectionMeta[emp.index] = {
          empty: true,
          trailing: false,
          groupTopY: emptyCursor,
          headerH: emp.headerH,
          displayRows: 0,
          activeRows: 0
        }
        emptyCursor += emp.blockH
        emptyTotal += emp.blockH
      }
      pendingEmpty = []

      var groupTopY = emptyCursor
      var gridTopY = groupTopY + entry.headerH
      var firstRowTop = extraAbove + emptyTotal + entry.headerH + padTop
      var groupDisplayRows = dragging
        ? Math.max(entry.bounds.rows, Math.min(TrayLayout.MAX_WIDGET_ROWS, entry.bounds.rows + 1))
        : Math.max(1, entry.bounds.rows)
      var startRow = gridRow

      for (var lr = 0; lr < groupDisplayRows; lr++) {
        rowMeta.push({
          row: startRow + lr,
          topMargin: lr === 0 ? firstRowTop : padTop
        })
      }

      for (var m = 0; m < entry.resolved.length; m++) {
        var item = entry.resolved[m]
        placements[item.id] = {
          row: startRow + item.row,
          col: item.col,
          span: item.span,
          topMargin: item.row === 0 ? firstRowTop : padTop,
          groupIndex: entry.index,
          localRow: item.row
        }
      }

      sectionMeta[entry.index] = {
        empty: false,
        groupTopY: groupTopY,
        gridTopY: gridTopY,
        headerH: entry.headerH,
        activeRows: entry.bounds.rows,
        displayRows: groupDisplayRows,
        startGridRow: startRow
      }

      gridRow += groupDisplayRows
      cursorY = gridTopY + groupDisplayRows * rowHeight + (groupDisplayRows - 1) * rowGap
      hadRows = true
    }

    // Flush trailing empty groups with exact groupTopY positions.
    var trailingCursor = cursorY + (hadRows ? (rowGap + sectionGap) : 0)
    for (var te = 0; te < pendingEmpty.length; te++) {
      var tItem = pendingEmpty[te]
      sectionMeta[tItem.index] = {
        empty: true,
        trailing: true,
        groupTopY: trailingCursor,
        headerH: tItem.headerH,
        displayRows: 0,
        activeRows: 0
      }
      trailingCursor += tItem.blockH
    }
    if (pendingEmpty.length > 0) cursorY = trailingCursor

    // Place hidden/unplaced slots starting after the phantom col-track row
    // (gridRow) and Omarchy DragSpacer guard row (gridRow + 1).
    var hiddenRow = gridRow + 2
    for (var si = 0; si < slots.length; si++) {
      var sid = widgetIdOf(slots[si])
      if (!placements[sid]) {
        placements[sid] = {
          row: hiddenRow++,
          col: 0,
          span: 1,
          topMargin: 0
        }
      }
    }

    return {
      placements: placements,
      sections: sectionMeta,
      rowMeta: rowMeta,
      totalGridRows: gridRow,
      displayCols: cols,
      activeCols: maxActiveCols,
      desiredWidth: cols * colWidth + Math.max(0, cols - 1) * gap,
      desiredHeight: cursorY
    }
  }

  width: Math.max(viewportWidth, desiredWidth)
  height: desiredHeight

  function editGroup(index) {
    var sec = sectionRepeater.itemAt(index)
    if (!sec) return
    var f = flickable
    if (f) {
      var bottom = sec.mapToItem(f.contentItem, 0, sec.height).y
      if (bottom > f.contentY + f.height) {
        f.contentY = Math.min(bottom - f.height, Math.max(0, f.contentHeight - f.height))
      }
    }
    sec.startEdit()
  }

  // ------------------------------------------------------- in-drawer reorder
  property string dragId: ""
  property string dragLabel: ""
  property point dragPoint: Qt.point(0, 0)
  property int dropGroup: -1
  property int dropIndex: 0
  property int dropRow: 0
  property int dropCol: 0
  property int dragSpan: 1
  property real dropCellX: 0
  property real dropCellY: 0
  property real dropCellW: 0
  property real dropCellH: 0
  readonly property bool dragging: dragId !== ""
  readonly property Item dragSpace: ghostLayer || shelf

  onFavoritesOnlyChanged: { cancelDrag(); editingGroup = -1 }
  onDisplayedChanged: {
    if (!displayed) { cancelDrag(); editingGroup = -1 }
    else if (!favoritesOnly) refreshSnapshots()
  }

  function beginDrag(widgetId, label, point) {
    dragId = widgetId
    dragLabel = label
    dragSpan = spansById[widgetId] || 1
    updateDrag(point)
  }

  function updateDrag(point) {
    if (!dragging) return
    dragPoint = point
    var p = shelf.mapFromItem(dragSpace, point.x, point.y)

    // Pick the shown section under the pointer from packed section bounds
    // (section headers are hidden in favoritesOnly).
    var targetGroup = -1
    var bestSecY = -Infinity
    var sections = packed.sections || {}
    for (var si = 0; si < groups.length; si++) {
      var sm = sections[si]
      if (!sm) continue
      if (targetGroup < 0 || (p.y >= sm.groupTopY && sm.groupTopY >= bestSecY)) {
        targetGroup = si
        bestSecY = sm.groupTopY
      }
    }
    if (targetGroup < 0) { dropGroup = -1; return }

    var meta = packed.sections[targetGroup] || null
    if (!meta || meta.empty) {
      dropGroup = targetGroup
      dropRow = 0
      dropCol = 0
      dropIndex = 0
      return
    }

    var pitchX = colWidth + gap
    var pitchY = rowHeight + rowGap
    var lx = LayoutMirroring.enabled ? (shelf.desiredWidth - p.x) : p.x
    var localY = Math.max(0, p.y - meta.gridTopY)
    dropGroup = targetGroup
    dropCol = Math.max(0, Math.min(Math.max(0, shelf.displayCols - dragSpan), Math.floor(lx / pitchX)))
    dropRow = Math.max(0, Math.min(Math.max(0, meta.displayRows - 1), Math.floor(localY / pitchY)))
    dropCellW = spanPixels(dropCol, dragSpan)
    dropCellH = rowHeight
    var cellStartX = Math.floor(dropCol * pitchX)
    dropCellX = LayoutMirroring.enabled ? (shelf.desiredWidth - cellStartX - dropCellW) : cellStartX
    dropCellY = meta.gridTopY + dropRow * pitchY
  }

  function endDrag() {
    var id = dragId
    var g = dropGroup
    var r = dropRow
    var c = dropCol
    cancelDrag()
    if (id !== "" && g >= 0) movedToCell(id, g, r, c)
  }

  function cancelDrag() {
    dragId = ""
    dragLabel = ""
    dropGroup = -1
    dropIndex = 0
    dropRow = 0
    dropCol = 0
    dragSpan = 1
  }

  // Small glyph button used in section headings (matches AppRail.qml).
  component GlyphButton: MouseArea {
    id: glyph
    property string glyphText: ""
    property string tip: ""
    width: Style.space(20)
    height: Style.space(20)
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    Accessible.role: Accessible.Button
    Accessible.name: tip
    Rectangle {
      anchors.fill: parent
      radius: Style.cornerRadius
      color: glyph.containsMouse ? Style.hoverFillFor(shelf.foreground, shelf.foreground) : "transparent"
    }
    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: glyph.glyphText
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      color: shelf.foreground
      opacity: glyph.containsMouse ? 1 : 0.65
    }
    PanelToolTip { visible: glyph.containsMouse && glyph.tip !== ""; text: glyph.tip }
  }

  function slotAt(x, y) {
    for (var i = 0; i < slots.length; i++) {
      var s = slots[i]
      if (!s || !s.visible || s.width <= 0 || s.height <= 0) continue
      var lp = host.mapToItem(s, x, y)
      var lead = leadOf(s)
      if (lp.x >= -lead && lp.y >= 0 && lp.x <= reservedOf(s) - lead && lp.y <= s.height) return s
    }
    return null
  }

  Item {
    id: host
    width: shelf.displayed ? shelf.desiredWidth : 0
    height: shelf.displayed ? shelf.desiredHeight : 0

    // Ancestor DragHandler: child widgets receive Left/Right/Middle clicks
    // first, while drags (>= 6px on LeftButton) take over to reorder widgets.
    DragHandler {
      id: widgetDrag
      enabled: shelf.displayed
      target: null
      acceptedButtons: Qt.LeftButton
      dragThreshold: Style.space(6)
      property var pressedSlot: null
      property bool grabCanceled: false
      onGrabChanged: function(transition, point) {
        if (transition === PointerDevice.CancelGrabExclusive || transition === PointerDevice.CancelGrabPassive) {
          grabCanceled = true
          if (shelf.dragging) shelf.cancelDrag()
        }
      }
      onActiveChanged: {
        if (active) {
          grabCanceled = false
          var press = centroid.pressPosition
          var slot = shelf.slotAt(press.x, press.y)
          if (!slot) return
          pressedSlot = slot
          var p = host.mapToItem(shelf.dragSpace, centroid.position.x, centroid.position.y)
          shelf.beginDrag(shelf.widgetIdOf(slot), shelf.labelForSlot(slot), p)
        } else if (pressedSlot) {
          var canceled = grabCanceled
          grabCanceled = false
          pressedSlot = null
          if (shelf.dragging) {
            if (canceled || !enabled) shelf.cancelDrag()
            else shelf.endDrag()
          }
        }
      }
      onCentroidChanged: {
        if (active && pressedSlot && shelf.dragging) {
          var p = host.mapToItem(shelf.dragSpace, centroid.position.x, centroid.position.y)
          shelf.updateDrag(p)
        }
      }
    }
  }

  Binding { target: shelf.grid; property: "flow"; value: GridLayout.LeftToRight; when: !!shelf.grid }
  Binding { target: shelf.grid; property: "columns"; value: TrayLayout.MAX_WIDGET_COLS + 1; when: !!shelf.grid }
  Binding { target: shelf.grid; property: "rowSpacing"; value: shelf.rowGap; when: !!shelf.grid }
  Binding { target: shelf.grid; property: "columnSpacing"; value: shelf.gap; when: !!shelf.grid }

  // Subtle rounded grid guides and dashed +1 expansion ring shown while dragging.
  Canvas {
    id: sparseGridOverlay
    anchors.fill: parent
    visible: shelf.dragging
    z: 5
    enabled: false

    onVisibleChanged: if (visible) requestPaint()
    onWidthChanged: if (visible) requestPaint()
    onHeightChanged: if (visible) requestPaint()

    Connections {
      target: shelf
      function onPackedChanged() { if (sparseGridOverlay.visible) sparseGridOverlay.requestPaint() }
    }

    onPaint: {
      var ctx = getContext("2d")
      ctx.clearRect(0, 0, width, height)
      if (!shelf.dragging) return

      var fg = shelf.foreground
      var accent = Commons.Color.accent
      var pitchX = shelf.colWidth + shelf.gap
      var pitchY = shelf.rowHeight + shelf.rowGap
      var radius = Style.space(4)
      var activeCols = shelf.packed.activeCols
      var cols = shelf.displayCols
      var sections = shelf.packed.sections
      var rtl = LayoutMirroring.enabled

      function drawRoundedRect(rx, ry, rw, rh, rad) {
        var r = Math.min(rad, rw / 2, rh / 2)
        ctx.beginPath()
        ctx.moveTo(rx + r, ry)
        ctx.lineTo(rx + rw - r, ry)
        ctx.quadraticCurveTo(rx + rw, ry, rx + rw, ry + r)
        ctx.lineTo(rx + rw, ry + rh - r)
        ctx.quadraticCurveTo(rx + rw, ry + rh, rx + rw - r, ry + rh)
        ctx.lineTo(rx + r, ry + rh)
        ctx.quadraticCurveTo(rx, ry + rh, rx, ry + rh - r)
        ctx.lineTo(rx, ry + r)
        ctx.quadraticCurveTo(rx, ry, rx + r, ry)
        ctx.closePath()
      }

      ctx.lineWidth = 1
      for (var gi in sections) {
        var meta = sections[gi]
        if (!meta || meta.empty) continue
        for (var r = 0; r < meta.displayRows; r++) {
          var cy = meta.gridTopY + r * pitchY
          var isExpandRow = (r === meta.activeRows)
          for (var c = 0; c < cols; c++) {
            var cw = shelf.spanPixels(c, 1)
            var startX = Math.floor(c * pitchX)
            var cx = rtl ? (shelf.desiredWidth - startX - cw) : startX
            var isExpandCol = (c === activeCols)
            var isExpand = isExpandCol || isExpandRow

            drawRoundedRect(cx + 0.5, cy + 0.5, Math.max(0, cw - 1), Math.max(0, shelf.rowHeight - 1), radius)
            if (isExpand) {
              ctx.setLineDash([3, 3])
              ctx.strokeStyle = Qt.rgba(accent.r, accent.g, accent.b, 0.35)
            } else {
              ctx.setLineDash([])
              ctx.strokeStyle = Qt.rgba(fg.r, fg.g, fg.b, 0.09)
            }
            ctx.stroke()
          }
        }
      }
      ctx.setLineDash([])
    }
  }

  // Section headings, divider lines, and empty-group drop zones.
  Repeater {
    id: sectionRepeater
    model: shelf.groups

    delegate: Item {
      id: section
      required property var modelData
      required property int index

      readonly property var meta: shelf.packed.sections[index] || null
      readonly property bool first: index === shelf.firstShown
      readonly property bool last: index === shelf.lastShown
      readonly property bool blank: modelData.label === ""
      readonly property bool empty: meta ? meta.empty === true : true
      readonly property real sectionHeaderH: meta ? meta.headerH : 0
      property bool editing: shelf.editingGroup === index

      function startEdit() {
        nameField.text = modelData.label
        shelf.editingGroup = index
        Qt.callLater(function() {
          nameField.forceActiveFocus()
          nameField.selectAll()
        })
      }
      function commit() {
        if (shelf.editingGroup !== index) return
        shelf.editingGroup = -1
        if (nameField.text.trim() !== modelData.label) shelf.renamed(index, nameField.text)
      }

      visible: !shelf.favoritesOnly && !!meta && modelData.shown
      x: 0
      y: meta ? meta.groupTopY : 0
      width: shelf.width
      height: sectionHeaderH + (empty ? shelf.emptyDropH : 0)

      Item {
        id: header
        width: parent.width
        height: section.sectionHeaderH
        readonly property bool hot: headerHover.hovered || section.editing
        readonly property real controlsWidth: controls.visible ? controls.implicitWidth + Style.space(6) : 0

        HoverHandler { id: headerHover }

        MouseArea {
          anchors.fill: parent
          enabled: !section.editing
          cursorShape: Qt.PointingHandCursor
          onClicked: section.startEdit()
        }

        Text {
          id: label
          visible: !section.editing && !section.blank
          anchors.left: parent.left
          anchors.leftMargin: Style.space(2)
          anchors.verticalCenter: parent.verticalCenter
          width: Math.min(implicitWidth, Math.max(0, parent.width - header.controlsWidth - Style.space(16)))
          textFormat: Text.PlainText
          text: section.modelData.label
          elide: Text.ElideRight
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 0.4
          color: shelf.foreground
          opacity: 0.72
        }

        Text {
          id: addHeadingLabel
          visible: !section.editing && section.blank && header.hot
          anchors.left: parent.left
          anchors.leftMargin: Style.space(2)
          anchors.verticalCenter: parent.verticalCenter
          width: Math.min(implicitWidth, Math.max(0, parent.width - header.controlsWidth - Style.space(16)))
          textFormat: Text.PlainText
          text: shelf.strings.t("addHeading")
          elide: Text.ElideRight
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.italic: true
          color: shelf.foreground
          opacity: 0.48
        }

        Rectangle {
          id: rule
          visible: !section.editing && (!section.blank || !section.first || header.hot)
          anchors.left: parent.left
          anchors.leftMargin: {
            if (!section.blank) return label.width + Style.space(10)
            if (header.hot) return addHeadingLabel.width + Style.space(10)
            return 0
          }
          anchors.right: parent.right
          anchors.rightMargin: header.hot ? header.controlsWidth : 0
          anchors.verticalCenter: parent.verticalCenter
          height: 1
          color: shelf.foreground
          opacity: section.blank && !header.hot ? 0.22 : 0.16
        }

        TextField {
          id: nameField
          visible: section.editing
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          foreground: shelf.foreground
          font.pixelSize: Style.font.caption
          horizontalPadding: Style.space(6)
          verticalPadding: Style.space(2)
          maximumLength: 40
          placeholderText: shelf.strings.t("groupName")
          onAccepted: section.commit()
          onActiveFocusChanged: if (!activeFocus) section.commit()
          Keys.onEscapePressed: function(event) {
            shelf.editingGroup = -1
            event.accepted = true
          }
        }

        Row {
          id: controls
          visible: headerHover.hovered && !section.editing
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(1)
          GlyphButton {
            glyphText: "\u{F0143}"
            tip: shelf.strings.t("moveUp")
            visible: !section.first
            onClicked: shelf.shifted(section.index, -1)
          }
          GlyphButton {
            glyphText: "\u{F0140}"
            tip: shelf.strings.t("moveDown")
            visible: !section.last
            onClicked: shelf.shifted(section.index, 1)
          }
          GlyphButton {
            glyphText: "\u{F03EB}"
            tip: shelf.strings.t("rename")
            onClicked: section.startEdit()
          }
          GlyphButton {
            glyphText: "\u{F0156}"
            tip: shelf.strings.t("removeGroup")
            visible: shelf.shownCount > 1
            onClicked: shelf.removed(section.index)
          }
        }
      }

      // Empty widget group drop target.
      Rectangle {
        visible: section.empty && !shelf.favoritesOnly
        y: section.sectionHeaderH
        width: parent.width
        height: shelf.emptyDropH
        radius: Math.max(Style.space(4), Style.cornerRadius)
        color: shelf.dragging && shelf.dropGroup === section.index
          ? Style.hoverFillFor(shelf.foreground, shelf.foreground)
          : "transparent"
        border.width: 1
        border.color: shelf.dragging && shelf.dropGroup === section.index
          ? Commons.Color.accent
          : Qt.rgba(shelf.foreground.r, shelf.foreground.g, shelf.foreground.b, 0.16)
        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: shelf.strings.t("dropWidgetsHere")
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          color: shelf.foreground
          opacity: shelf.dragging && shelf.dropGroup === section.index ? 0.85 : 0.45
        }
      }
    }
  }

  // Per-widget overlays: Layout bindings and corner star pill.
  Repeater {
    id: cellRepeater
    model: shelf.slots
    Item {
      id: cell
      required property var modelData
      readonly property string widgetId: shelf.widgetIdOf(modelData)
      readonly property var metadata: modelData.host ? modelData.host.registryMetadata : null
      readonly property string displayName: shelf.labelForSlot(modelData)
      readonly property bool pinned: placement === "in-tray-favorite"
      readonly property string placement: shelf.placementFor(widgetId)
      readonly property bool starred: placement !== "in-tray"
      readonly property color starAccent: placement === "on-tray" ? shelf.barAccent : shelf.pinnedAccent
      readonly property string starTip: shelf.strings.t(placement === "on-tray" ? "placeOnBarNext"
        : (placement === "in-tray-favorite" ? "placeFavoriteNext" : "star"))
      readonly property bool showStar: starred || hover.hovered || starArea.containsMouse
      readonly property bool available: !!metadata || !!(modelData.host && modelData.host.customType)
      readonly property var place: shelf.packed.placements[widgetId] || null
      // Room the widget's steady width leaves around it, split either side so
      // the widget sits centred and the cell (and its star) never moves.
      readonly property real slack: Math.max(0, shelf.steadyWidthOf(modelData) - Math.max(0, modelData.widgetWidth))
      readonly property real lead: Math.floor(slack / 2)
      // Every cell fills exactly the columns it spans, so each grid column is
      // colWidth wide whatever its widgets hold. Otherwise GridLayout sizes
      // columns from content, and one readout growing into another column
      // resizes every column, moving widgets in every group.
      // Measured between whole-pixel column boundaries, so a row of cells
      // never adds up to a pixel more than the viewport.
      readonly property real spanWidth: place ? shelf.spanPixels(place.col, place.span) : 0
      readonly property real trailing: Math.max(shelf.padRight + slack - lead,
        spanWidth - lead - Math.max(0, modelData.widgetWidth))
      // Locate Bar.qml's modulePointer MouseArea so we can disable its bar-strip
      // drag handler while the widget is hosted inside this drawer.
      readonly property var barDragArea: {
        var kids = modelData.children
        for (var i = 0; i < kids.length; i++) {
          if ("canReorder" in kids[i]) return kids[i]
        }
        return null
      }

      x: modelData.x - (LayoutMirroring.enabled ? cell.trailing : cell.lead)
      y: modelData.y - shelf.padTop
      width: LayoutMirroring.enabled ? (cell.lead + modelData.width + cell.trailing) : (modelData.width + slack + shelf.padRight)
      height: modelData.height + shelf.padTop
      visible: available && modelData.visible && modelData.height > 0

      Binding {
        target: cell.barDragArea
        property: "enabled"
        value: false
        when: !!cell.barDragArea && shelf.displayed
      }
      Binding {
        target: cell.modelData
        property: "opacity"
        value: shelf.dragId === cell.widgetId ? 0.3 : 1
        when: shelf.displayed
      }
      Binding {
        target: cell.modelData
        property: "layer.enabled"
        value: true
        when: shelf.displayed && shelf.needsRecolor
      }
      Binding {
        target: cell.modelData
        property: "visible"
        value: cell.available && (!shelf.favoritesOnly || (cell.pinned && !!cell.place))
      }
      Binding {
        target: cell.modelData
        property: "Layout.row"
        value: cell.place ? cell.place.row : 0
        when: !!cell.place
      }
      Binding {
        target: cell.modelData
        property: "Layout.column"
        value: cell.place ? cell.place.col : 0
        when: !!cell.place
      }
      Binding {
        target: cell.modelData
        property: "Layout.columnSpan"
        value: cell.place ? cell.place.span : 1
        when: !!cell.place
      }
      Binding {
        target: cell.modelData
        property: "Layout.topMargin"
        value: cell.place ? cell.place.topMargin : shelf.padTop
        when: !!cell.place
      }
      Binding {
        target: cell.modelData
        property: "Layout.leftMargin"
        value: cell.lead
      }
      Binding {
        target: cell.modelData
        property: "Layout.rightMargin"
        value: cell.trailing
      }

      HoverHandler { id: hover }

      // Contrast re-ink overlay when barForeground vanishes on the popup card.
      // Non-interactive paint only; clicks still go straight to the hosted widget.
      Rectangle {
        id: recolorFill
        x: LayoutMirroring.enabled ? cell.trailing : cell.lead
        y: shelf.padTop
        width: cell.modelData.width
        height: cell.modelData.height
        color: shelf.foreground
        visible: false
        layer.enabled: shelf.displayed && shelf.needsRecolor
      }
      MultiEffect {
        x: LayoutMirroring.enabled ? cell.trailing : cell.lead
        y: shelf.padTop
        width: cell.modelData.width
        height: cell.modelData.height
        visible: shelf.displayed && shelf.needsRecolor && cell.modelData.width > 0 && cell.modelData.height > 0
        enabled: false
        source: recolorFill
        maskEnabled: true
        maskSource: cell.modelData
        maskThresholdMin: 0.5
        maskSpreadAtMin: 0.5
      }

      // Same corner star pill used on tray app icons in AppRail.qml. Keep it
      // always mounted (opacity-driven) so hovering never toggles a child
      // MouseArea's visibility mid-delivery and triggers a hovered binding loop.
      Rectangle {
        id: starSlot
        visible: !shelf.favoritesOnly && !shelf.dragging
        opacity: cell.showStar ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Style.duration(100); easing.type: Easing.OutCubic } }
        anchors.top: parent.top
        anchors.right: parent.right
        width: Style.space(14)
        height: width
        radius: width / 2
        color: starArea.containsMouse
          ? Style.hoverFillFor(shelf.foreground, Commons.Color.accent)
          : (cell.starred && shelf.pinnedOnFill
            ? cell.starAccent
            : Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g, Commons.Color.popups.background.b, 0.85))
        border.width: cell.starred || starArea.containsMouse ? 1 : 0
        border.color: cell.starred
          ? Qt.rgba(cell.starAccent.r, cell.starAccent.g, cell.starAccent.b, 0.45)
          : Qt.rgba(shelf.foreground.r, shelf.foreground.g, shelf.foreground.b, 0.25)

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: cell.starred ? "★" : "☆"
          font.family: Style.font.family
          font.pixelSize: Math.max(9, Style.font.caption - 2)
          color: cell.starred ? (shelf.pinnedOnFill && !starArea.containsMouse ? shelf.pinnedInk : cell.starAccent) : shelf.foreground
          opacity: cell.starred || starArea.containsMouse ? 1 : 0.7
        }
        MouseArea {
          id: starArea
          anchors.fill: parent
          enabled: starSlot.visible && cell.showStar
          acceptedButtons: Qt.LeftButton
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          Accessible.name: cell.displayName + " — " + cell.starTip
          onClicked: shelf.togglePin(cell.widgetId)
        }
        PanelToolTip {
          visible: starArea.containsMouse && starSlot.visible && cell.showStar
          text: TrayLayout.safeTooltip(cell.displayName + "\n" + cell.starTip)
        }
      }
    }
  }

  // Drop cell highlight for non-empty target groups.
  Rectangle {
    visible: shelf.dragging && shelf.dropGroup >= 0
      && shelf.packed.sections[shelf.dropGroup] && !shelf.packed.sections[shelf.dropGroup].empty
    z: 20
    radius: Style.space(4)
    border.width: 1.5
    border.color: Commons.Color.accent
    color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.14)
    x: shelf.dropCellX
    y: shelf.dropCellY
    width: shelf.dropCellW
    height: shelf.dropCellH
    Behavior on x { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
    Behavior on y { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
    Behavior on width { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
  }

  // Floating drag pill following the cursor in ghostLayer.
  Rectangle {
    parent: shelf.dragSpace
    visible: shelf.dragging
    z: 100
    enabled: false
    x: shelf.dragPoint.x - width / 2
    y: shelf.dragPoint.y - height / 2
    width: ghostLabel.implicitWidth + Style.space(16)
    height: Style.space(26)
    radius: Math.max(Style.space(4), Style.cornerRadius)
    color: Commons.Color.popups.background
    border.width: 1
    border.color: Commons.Color.accent
    opacity: 0.94

    Text {
      id: ghostLabel
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: shelf.dragLabel
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      color: shelf.foreground
    }
  }
}
