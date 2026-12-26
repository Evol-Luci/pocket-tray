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
  signal renamed(int group, string name)
  signal shifted(int group, int delta)
  signal removed(int group)

  readonly property alias sectionHost: host
  readonly property var grid: host.children.length && host.children[0].item instanceof GridLayout
    ? host.children[0].item : null
  // Slots in the tray section's grid. On-tray widgets' slots are lent to
  // barHost instead, so they draw on the bar beside the Pocket icon while
  // still belonging to the tray section: same widget instance, same
  // services, popouts and hotkeys. Cycling the star again hands them back.
  // The suite's own apps are neither: their slots are lent to holders in the
  // edge tabs (EdgeTabs.qml), or to barHost like any other widget on the bar.
  // `slots` leaves them out, and with it everything laid out from it.
  property var tabHolders: ({})
  function isSuite(s) { return TrayLayout.isSuiteApp(String(s.moduleName || "")) }
  readonly property var gridSlots: grid ? Array.from(grid.children).filter(item => "widgetKey" in item) : []
  readonly property var slots: gridSlots.filter(item => !isSuite(item))
  readonly property var tabSlots: {
    var out = []
    for (var id in tabHolders) out = out.concat(Array.from(tabHolders[id].children).filter(item => "widgetKey" in item))
    return out
  }
  // Wherever they are now, and only while the shell can load them.
  readonly property var suiteSlotById: {
    var map = {}
    var all = gridSlots.concat(barSlots, tabSlots, inLimbo.filter(item => !!item))
    for (var i = 0; i < all.length; i++) {
      var s = all[i]
      if (isSuite(s) && s.host && s.host.registryMetadata && s.removalPending !== true) map[String(s.moduleName)] = s
    }
    return map
  }
  readonly property var barSlots: barHost ? Array.from(barHost.children).filter(item => "widgetKey" in item) : []
  // While a widget is lent to the bar, a stand-in tile keeps its place in the
  // grid, so the full tray still shows it with its green star and it can be
  // cycled back (or dragged to another group) like any other widget.
  property var standIns: ({})
  readonly property var barSlotInfos: barSlots.filter(s => String(s.moduleName) !== "").map(s => {
    var meta = s.host ? s.host.registryMetadata : null
    return { id: String(s.moduleName), name: meta ? String(meta.displayName || s.moduleName) : String(s.moduleName) }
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
    var id = String(s.moduleName || "")
    var avail = !!s.host && (!!s.host.registryMetadata || !!s.host.customType)
    return id !== "" && avail && onTrayIds.includes(id)
  }

  // Where a slot belongs: the bar, its edge tab, or the grid.
  function targetFor(s) {
    if (wantsBar(s)) return barHost
    return isSuite(s) && tabHolders[String(s.moduleName)] ? tabHolders[String(s.moduleName)] : grid
  }

  function syncBarSlots(land) {
    if (!grid || !barHost) return
    if (!limbo) limbo = limboComponent.createObject(null)
    var spare = spareBarHost ? Array.from(spareBarHost.children).filter(item => "widgetKey" in item) : []
    var waiting = inLimbo.filter(item => !!item && item.parent === limbo)
    var all = gridSlots.filter(item => !item.isStandIn).concat(barSlots, spare, tabSlots)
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
      if (tracked[t] && !isSuite(tracked[t]) && wantsBar(tracked[t])) lent[String(tracked[t].moduleName)] = tracked[t]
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
    var stand = standIns[String(slot.moduleName)]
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
  Component.onDestruction: {
    for (var key in standIns) if (standIns[key]) standIns[key].destroy()
    if (limbo) limbo.destroy()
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
      readonly property string displayName: host && host.registryMetadata ? String(host.registryMetadata.displayName || moduleName) : moduleName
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
        text: standIn.displayName + "\n" + shelf.strings.t("onTheBarTip")
      }
    }
  }
  // Deferred so a star click never removes the cell that is handling it.
  onOnTrayIdsChanged: Qt.callLater(syncBarSlots)
  onBarHostChanged: Qt.callLater(syncBarSlots)
  onGridChanged: Qt.callLater(syncBarSlots)
  onGridSlotsChanged: Qt.callLater(syncBarSlots)
  onTabHoldersChanged: Qt.callLater(syncBarSlots)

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
    for (var i = 0; i < slots.length; i++) map[String(slots[i].moduleName)] = slots[i]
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
        id: String(s.moduleName),
        name: meta ? String(meta.displayName || s.moduleName) : String(s.moduleName),
        cat: 0
      })
    }
    return out
  }
  // By placement, not the pins list: a widget in both lists is on the bar
  // (on-tray wins), and its stand-in must not show in the favorites card.
  readonly property bool hasFavorites: slots.some(item => placementFor(String(item.moduleName)) === "in-tray-favorite" && item.widgetHeight > 0)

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
      if (item.visible && item.widgetHeight > 0 && w > 0) widths.push(w)
    }
    if (!widths.length) return Style.space(40) + padRight
    widths.sort((a, b) => a - b)
    var median = widths[Math.floor(widths.length / 2)]
    return Math.max(Style.space(28), median) + padRight
  }
  readonly property int columns: Math.max(1, Math.floor((viewportWidth + gap) / (baseCellWidth + gap)))
  readonly property real colWidth: columns > 0 ? Math.max(Style.space(28), (viewportWidth - (columns - 1) * gap) / columns) : viewportWidth

  readonly property int shownCount: groups.filter(g => g.shown).length
  readonly property int firstShown: groups.findIndex(g => g.shown)
  readonly property int lastShown: {
    for (var i = groups.length - 1; i >= 0; i--) if (groups[i].shown) return i
    return -1
  }
  property int editingGroup: -1

  function spanFor(slot) {
    var w = !slot ? 0 : (slot.isStandIn ? slot.widgetWidth : steadyWidthOf(slot))
    if (w <= 0) return 1
    return Math.max(1, Math.min(columns, Math.ceil((w + padRight + gap) / (colWidth + gap))))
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

  // Packs all shown groups into explicit GridLayout (row, col, span, topMargin)
  // coordinates and computes reactive header/empty-drop anchors.
  readonly property var packed: {
    var placements = {}
    var sectionMeta = {}
    var gridRow = 0
    var pendingEmpty = []
    var hadRows = false

    for (var gi = 0; gi < groups.length; gi++) {
      var g = groups[gi]
      if (!g || !g.shown) continue
      if (favoritesOnly && (!g.items || g.items.length === 0)) continue

      var hh = headerHeightFor(gi, g)
      var visibleIds = []
      var items = g.items || []
      for (var k = 0; k < items.length; k++) {
        var s = slotById[items[k]]
        if (s && s.widgetHeight > 0) visibleIds.push(items[k])
      }

      if (visibleIds.length === 0) {
        if (!favoritesOnly) {
          pendingEmpty.push({ index: gi, headerH: hh, blockH: hh + emptyDropH + sectionGap })
        }
        continue
      }

      // Compute extra top margin needed above this group's first row for any
      // empty groups sitting immediately above it, plus section spacing.
      var extraAbove = hadRows ? sectionGap : 0
      var emptyTotal = 0
      for (var e = 0; e < pendingEmpty.length; e++) emptyTotal += pendingEmpty[e].blockH
      var firstRowTop = extraAbove + emptyTotal + hh + padTop

      var firstId = visibleIds[0]
      sectionMeta[gi] = {
        empty: false,
        anchorId: firstId,
        headerOffset: padTop + hh,
        headerH: hh
      }

      // Anchor each pending empty group directly above this group's header.
      var cursorAbove = padTop + hh
      for (var pe = pendingEmpty.length - 1; pe >= 0; pe--) {
        cursorAbove += pendingEmpty[pe].blockH
        sectionMeta[pendingEmpty[pe].index] = {
          empty: true,
          trailing: false,
          anchorId: firstId,
          headerOffset: cursorAbove,
          headerH: pendingEmpty[pe].headerH
        }
      }
      pendingEmpty = []

      // Pack visibleIds into GridLayout rows.
      var col = 0
      var localRow = 0
      for (var m = 0; m < visibleIds.length; m++) {
        var id = visibleIds[m]
        var sp = spanFor(slotById[id])
        if (col > 0 && col + sp > columns) {
          localRow++
          col = 0
        }
        placements[id] = {
          row: gridRow + localRow,
          col: col,
          span: sp,
          topMargin: localRow === 0 ? firstRowTop : padTop
        }
        col += sp
      }
      gridRow += localRow + 1
      hadRows = true
    }

    // Trailing empty groups sit below host.height.
    var trailingOffset = hadRows ? (rowGap + sectionGap) : 0
    for (var te = 0; te < pendingEmpty.length; te++) {
      var item = pendingEmpty[te]
      sectionMeta[item.index] = {
        empty: true,
        trailing: true,
        trailingOffset: trailingOffset,
        headerH: item.headerH
      }
      trailingOffset += item.blockH
    }

    // Any slot not present in groups (e.g., while favoritesOnly hides it) still
    // needs a unique non-colliding row so GridLayout never warns about cell (0, 0).
    var hiddenRow = gridRow
    for (var si = 0; si < slots.length; si++) {
      var sid = String(slots[si].moduleName)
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
      trailingHeight: pendingEmpty.length > 0 ? trailingOffset : 0
    }
  }

  width: Math.max(viewportWidth, host.childrenRect.width)
  height: host.childrenRect.height + packed.trailingHeight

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
  property real dropBarX: 0
  property real dropBarY: 0
  property real dropBarH: Style.space(24)
  readonly property bool dragging: dragId !== ""
  readonly property Item dragSpace: ghostLayer || shelf

  onFavoritesOnlyChanged: if (favoritesOnly) { cancelDrag(); editingGroup = -1 }
  onDisplayedChanged: {
    if (!displayed) { cancelDrag(); editingGroup = -1 }
    else if (!favoritesOnly) refreshSnapshots()
  }

  function beginDrag(widgetId, label, point) {
    dragId = widgetId
    dragLabel = label
    updateDrag(point)
  }

  function updateDrag(point) {
    if (!dragging) return
    dragPoint = point
    var p = shelf.mapFromItem(dragSpace, point.x, point.y)

    // Pick the shown section under the pointer.
    var targetGroup = -1
    var bestSecY = -Infinity
    for (var si = 0; si < sectionRepeater.count; si++) {
      var sec = sectionRepeater.itemAt(si)
      if (!sec || !sec.visible) continue
      if (targetGroup < 0 || (p.y >= sec.y && sec.y >= bestSecY)) {
        targetGroup = si
        bestSecY = sec.y
      }
    }
    if (targetGroup < 0) { dropGroup = -1; return }

    var group = groups[targetGroup]
    var items = (group && group.items) ? group.items : []
    if (items.length === 0) {
      dropGroup = targetGroup
      dropIndex = 0
      return
    }

    // Find the closest visible widget inside targetGroup.
    var bestIdx = -1
    var bestDist = Infinity
    var bestSlot = null
    for (var i = 0; i < items.length; i++) {
      var slot = slotById[items[i]]
      if (!slot || !slot.visible || slot.widgetHeight <= 0) continue
      var cx = slot.x + slot.width / 2
      var cy = slot.y + slot.height / 2
      var dx = p.x - cx
      var dy = (p.y - cy) * 2.5
      var d = dx * dx + dy * dy
      if (d < bestDist) {
        bestDist = d
        bestIdx = i
        bestSlot = slot
      }
    }
    if (!bestSlot) {
      dropGroup = targetGroup
      dropIndex = 0
      return
    }
    var after = p.x >= (bestSlot.x + bestSlot.width / 2)
    var cellX = bestSlot.x - leadOf(bestSlot)
    dropGroup = targetGroup
    dropIndex = after ? bestIdx + 1 : bestIdx
    dropBarX = after ? (cellX + reservedOf(bestSlot) + Style.space(2)) : Math.max(0, cellX - Style.space(4))
    dropBarY = bestSlot.y + Style.space(2)
    dropBarH = Math.max(Style.space(16), bestSlot.height - Style.space(4))
  }

  function endDrag() {
    var id = dragId
    var g = dropGroup
    var idx = dropIndex
    cancelDrag()
    if (id !== "" && g >= 0) moved(id, g, idx)
  }

  function cancelDrag() {
    dragId = ""
    dragLabel = ""
    dropGroup = -1
    dropIndex = 0
  }

  // Small glyph button used in section headings (matches AppGrid.qml).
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
    width: shelf.displayed ? childrenRect.width : 0
    height: shelf.displayed ? childrenRect.height : 0

    // Ancestor DragHandler: child widgets receive Left/Right/Middle clicks
    // first, while drags (>= 6px on LeftButton) take over to reorder widgets.
    DragHandler {
      id: widgetDrag
      enabled: !shelf.favoritesOnly && shelf.displayed
      target: null
      acceptedButtons: Qt.LeftButton
      dragThreshold: Style.space(6)
      property var pressedSlot: null
      onActiveChanged: {
        if (active) {
          var press = centroid.pressPosition
          var slot = shelf.slotAt(press.x, press.y)
          if (!slot) return
          pressedSlot = slot
          var meta = slot.host ? slot.host.registryMetadata : null
          var label = meta ? String(meta.displayName || slot.moduleName) : String(slot.moduleName)
          var p = host.mapToItem(shelf.dragSpace, centroid.position.x, centroid.position.y)
          shelf.beginDrag(String(slot.moduleName), label, p)
        } else if (pressedSlot) {
          pressedSlot = null
          if (shelf.dragging) shelf.endDrag()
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
  Binding { target: shelf.grid; property: "columns"; value: shelf.columns; when: !!shelf.grid }
  Binding { target: shelf.grid; property: "rowSpacing"; value: shelf.rowGap; when: !!shelf.grid }
  Binding { target: shelf.grid; property: "columnSpacing"; value: shelf.gap; when: !!shelf.grid }

  // Section headings, divider lines, and empty-group drop zones.
  Repeater {
    id: sectionRepeater
    model: shelf.groups

    delegate: Item {
      id: section
      required property var modelData
      required property int index

      readonly property var meta: shelf.packed.sections[index] || null
      readonly property var anchorSlot: meta && meta.anchorId ? (shelf.slotById[meta.anchorId] || null) : null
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
      y: {
        if (!meta) return 0
        if (meta.empty && meta.trailing) return shelf.sectionHost.height + meta.trailingOffset
        if (anchorSlot) return Math.max(0, anchorSlot.y - meta.headerOffset)
        return 0
      }
      width: shelf.viewportWidth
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
      readonly property string widgetId: modelData.moduleName
      readonly property var metadata: modelData.host ? modelData.host.registryMetadata : null
      readonly property string displayName: metadata ? metadata.displayName : widgetId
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

      x: modelData.x - lead
      y: modelData.y - shelf.padTop
      width: modelData.width + slack + shelf.padRight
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
        x: cell.lead
        y: shelf.padTop
        width: cell.modelData.width
        height: cell.modelData.height
        color: shelf.foreground
        visible: false
        layer.enabled: shelf.displayed && shelf.needsRecolor
      }
      MultiEffect {
        x: cell.lead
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

      // Same corner star pill used on tray app icons in AppGrid.qml. Keep it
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
          text: cell.displayName + "\n" + cell.starTip
        }
      }
    }
  }

  // Drop insertion bar for non-empty target groups.
  Rectangle {
    visible: shelf.dragging && shelf.dropGroup >= 0
      && shelf.groups[shelf.dropGroup] && shelf.groups[shelf.dropGroup].items.length > 0
    z: 20
    width: 2
    height: shelf.dropBarH
    radius: 1
    color: Commons.Color.accent
    x: shelf.dropBarX
    y: shelf.dropBarY
    Behavior on x { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
    Behavior on y { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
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
