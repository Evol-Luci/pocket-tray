import QtQuick
import QtQuick.Controls as Controls
import Quickshell.Services.SystemTray
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "TrayLayout.js" as TrayLayout

// Recessed vertical app rail nested beside optional edge tabs.
//
// Displays tray app icons in a single 48px vertical column with outset corner
// badges (urgent dot, neutral muted running pip, opacity-driven star badge)
// and vertical drag-to-reorder across populated groups when `editable`.
Item {
  id: root

  required property var groups
  required property var appMap
  required property var pins
  required property var strings

  property var placementFor: function(key) { return root.pins.includes(key) ? "in-tray-favorite" : "in-tray" }
  property var nameFor: function(app, key) { return String(app.title || app.id) }
  property var iconFor: function(app, key) { return app ? app.icon : "" }
  property var iconAllowsFile: function(key) { return false }
  property var opensMenuFor: function(app, key) { return !!(app && app.onlyMenu) }
  property color foreground: Commons.Color.popups.text
  property color favoriteAccent: "#5AC8FA"
  property color barAccent: "#30D158"
  property bool editable: false
  property bool showStars: true
  property bool monochromeIcons: false
  property bool onLeft: true
  property string focusedId: ""
  property bool keyboardActive: false
  property Item ghostLayer: null

  readonly property real railWidth: Style.space(48)
  readonly property real tileSize: Style.space(30)
  readonly property real iconSize: Style.space(18)
  readonly property real tileGap: Style.space(4)
  readonly property real badgePad: Style.space(2)
  readonly property real topPad: Style.space(10)
  readonly property real bottomPad: Style.space(9)
  readonly property real dividerSlotH: Style.space(9)
  readonly property bool lightSurface: {
    var b = Commons.Color.popups.background
    return 0.2126 * b.r + 0.7152 * b.g + 0.0722 * b.b > 0.6
  }
  readonly property bool pinnedOnFill: lightSurface
  readonly property color pinnedInk: "#1C1C1E"
  readonly property color railFill: lightSurface ? Qt.rgba(0, 0, 0, 0.04) : Qt.rgba(1, 1, 1, 0.035)
  readonly property color railBorder: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.14)
  readonly property color railCutout: {
    var b = Commons.Color.popups.background
    var f = railFill
    var a = f.a
    return Qt.rgba(
      b.r * (1 - a) + f.r * a,
      b.g * (1 - a) + f.g * a,
      b.b * (1 - a) + f.b * a,
      1
    )
  }
  readonly property bool dragging: dragId !== ""

  readonly property int firstNonEmptyGroup: {
    if (!groups) return -1
    for (var i = 0; i < groups.length; i++) {
      var g = groups[i]
      if (g && g.shown && g.items && g.items.some(id => !!appMap[id])) return i
    }
    return -1
  }

  readonly property real desiredHeight: {
    var h = topPad + bottomPad
    var bodyH = 0
    var seenGroups = 0
    if (groups) {
      for (var i = 0; i < groups.length; i++) {
        var g = groups[i]
        if (!g || !g.shown || !g.items) continue
        var c = 0
        for (var j = 0; j < g.items.length; j++) if (appMap[g.items[j]]) c++
        if (c === 0) continue
        if (seenGroups > 0) bodyH += dividerSlotH
        bodyH += c * tileSize + Math.max(0, c - 1) * tileGap
        seenGroups++
      }
    }
    h += bodyH + badgePad * 2
    return Math.ceil(h)
  }

  signal menuRequested(var app, Item anchor, var mouse)
  signal togglePin(string id)
  signal moved(string id, int group, int index)

  implicitWidth: railWidth
  width: railWidth
  implicitHeight: desiredHeight

  onEditableChanged: if (!editable) cancelDrag()
  onShowStarsChanged: cancelDrag()
  onVisibleChanged: if (!visible) cancelDrag()

  // ---------------------------------------------------------------- dragging
  property string dragId: ""
  property point dragPoint: Qt.point(0, 0)
  property int dropGroup: -1
  property int dropIndex: 0
  property real dropLineY: 0
  readonly property var dragApp: dragging ? (appMap[dragId] ?? null) : null
  readonly property Item dragSpace: ghostLayer || root

  function beginDrag(id) {
    dropGroup = -1
    dragId = id
  }

  function updateDrag(point) {
    dragPoint = point
    computeDrop()
  }

  function endDrag() {
    var id = dragId
    var group = dropGroup
    var index = dropIndex
    dragId = ""
    dropGroup = -1
    if (id !== "" && group >= 0) moved(id, group, index)
  }

  function cancelDrag() {
    dragId = ""
    dropGroup = -1
  }

  function computeDrop() {
    if (!dragging) return
    var p = groupCol.mapFromItem(dragSpace, dragPoint.x, dragPoint.y)
    var target = -1
    for (var i = 0; i < sections.count; i++) {
      var candidate = sections.itemAt(i)
      if (!candidate || !candidate.visible) continue
      if (target < 0 || p.y >= candidate.y) target = i
    }
    if (target < 0) return
    var section = sections.itemAt(target)
    var items = section.items
    var idx = items.length
    var baseY = section.y + section.tilesTop
    var lineY = baseY + section.tilesHeight
    var lastBottom = baseY
    var placed = false
    for (var j = 0; j < items.length; j++) {
      var tile = section.tileAt(j)
      if (!tile || !tile.visible) continue
      var top = baseY + tile.y
      var mid = top + tile.height / 2
      if (p.y < mid) {
        idx = j
        lineY = (j === 0 || tile.y === 0) ? (top - root.tileGap / 2) : ((lastBottom + top) / 2)
        placed = true
        break
      }
      lastBottom = top + tile.height
    }
    if (!placed && items.length > 0) lineY = lastBottom + root.tileGap / 2
    dropGroup = target
    dropIndex = idx
    dropLineY = lineY
  }

  function findTile(id) {
    if (!id) return null
    for (var i = 0; i < sections.count; i++) {
      var sec = sections.itemAt(i)
      if (!sec || !sec.visible) continue
      var t = sec.tileFor(id)
      if (t) return t
    }
    return null
  }

  function revealTile(id) {
    var tile = findTile(id)
    if (!tile) return
    var top = tile.mapToItem(railFlick.contentItem, 0, 0).y - badgePad
    var bottom = top + tile.height + badgePad * 2
    if (top < railFlick.contentY) railFlick.contentY = Math.max(0, top - Style.space(4))
    else if (bottom > railFlick.contentY + railFlick.height)
      railFlick.contentY = Math.min(Math.max(0, railFlick.contentHeight - railFlick.height), bottom - railFlick.height + Style.space(4))
  }

  function activateTile(id, forceMenu) {
    var app = appMap[id] ?? null
    if (!app) return false
    var tile = findTile(id)
    if (forceMenu || opensMenuFor(app, id)) {
      menuRequested(app, tile || root, { x: tile ? tile.width / 2 : 0, y: tile ? tile.height / 2 : 0 })
      return true
    }
    app.activate()
    return true
  }

  Timer {
    running: root.dragging && railFlick.interactive
    interval: 30
    repeat: true
    onTriggered: {
      var y = railFlick.mapFromItem(root.dragSpace, root.dragPoint.x, root.dragPoint.y).y
      var edge = Style.space(26)
      var step = Style.space(10)
      var next = railFlick.contentY
      if (y < edge) next -= step * Math.min(1, (edge - y) / edge)
      else if (y > railFlick.height - edge) next += step * Math.min(1, (y - (railFlick.height - edge)) / edge)
      next = Math.max(0, Math.min(next, Math.max(0, railFlick.contentHeight - railFlick.height)))
      if (next !== railFlick.contentY) {
        railFlick.contentY = next
        root.computeDrop()
      }
    }
  }

  // Recessed rail surface and inner hairline border.
  Rectangle {
    anchors.fill: parent
    color: root.railFill
  }
  Rectangle {
    x: root.onLeft ? (parent.width - 1) : 0
    y: 0
    width: 1
    height: parent.height
    color: root.railBorder
  }

  // Floating drag ghost rendered above clipping.
  Item {
    id: ghost
    parent: root.dragSpace
    visible: root.dragging && !!root.dragApp
    z: 100
    enabled: false
    width: root.tileSize
    height: root.tileSize
    x: root.dragPoint.x - width / 2
    y: root.dragPoint.y - height / 2
    scale: 1.08
    opacity: 0.95

    Rectangle {
      anchors.fill: parent
      radius: Math.max(Style.space(4), Style.cornerRadius)
      color: Style.hoverFillFor(root.foreground, root.foreground)
      border.width: 1
      border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.28)
    }
    TrayIcon {
      anchors.centerIn: parent
      width: root.iconSize
      height: width
      icon: root.dragApp ? root.iconFor(root.dragApp, root.dragId) : ""
      allowFileSource: root.iconAllowsFile(root.dragId)
      foreground: root.foreground
      monochrome: false
    }
  }

  // Rail tile delegate with outset corner badges.
  component RailTile: MouseArea {
    id: tile
    required property string modelData
    required property int index
    required property int groupIndex

    readonly property var app: root.appMap[modelData] ?? null
    readonly property string placement: root.placementFor(modelData)
    readonly property bool pinned: placement !== "in-tray"
    readonly property color starAccent: placement === "on-tray" ? root.barAccent : root.favoriteAccent
    readonly property string starTip: root.strings.t(placement === "on-tray" ? "placeOnBarNext"
      : (placement === "in-tray-favorite" ? "placeFavoriteNext" : "star"))
    readonly property bool hovered: tileHover.hovered
    readonly property bool focused: root.keyboardActive && root.focusedId === modelData
    readonly property bool needsAttention: !!app && app.status === Status.NeedsAttention
    readonly property bool showStar: root.editable && root.showStars && !root.dragging && (tile.pinned || tile.hovered)
    property bool dragged: false
    property bool suppressClick: false
    property point pressAt: Qt.point(0, 0)

    HoverHandler { id: tileHover }

    width: root.tileSize
    height: root.tileSize
    visible: !!app
    opacity: root.dragId === modelData ? 0.28 : 1
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    hoverEnabled: true
    preventStealing: true
    cursorShape: Qt.PointingHandCursor
    Accessible.role: Accessible.Button
    Accessible.name: tile.app ? root.nameFor(tile.app, modelData) : ""

    onPressed: function(mouse) {
      dragged = false
      suppressClick = false
      pressAt = Qt.point(mouse.x, mouse.y)
    }
    onPositionChanged: function(mouse) {
      if (!root.editable || !pressed || !(mouse.buttons & Qt.LeftButton)) return
      if (!dragged && Math.abs(mouse.x - pressAt.x) + Math.abs(mouse.y - pressAt.y) >= Style.space(6)) {
        dragged = true
        root.beginDrag(modelData)
      }
      if (dragged) root.updateDrag(tile.mapToItem(root.dragSpace, mouse.x, mouse.y))
    }
    onReleased: if (dragged) { suppressClick = true; root.endDrag(); dragged = false }
    onCanceled: { if (dragged) { root.cancelDrag(); dragged = false }; suppressClick = false }
    onClicked: function(mouse) {
      if (suppressClick || dragged) { suppressClick = false; dragged = false; return }
      if (!app) return
      if (mouse.button === Qt.RightButton || (mouse.button === Qt.LeftButton && root.opensMenuFor(app, modelData)))
        root.menuRequested(app, tile, mouse)
      else if (mouse.button === Qt.MiddleButton) app.secondaryActivate()
      else app.activate()
    }
    onDoubleClicked: function(mouse) {
      if (mouse.button === Qt.LeftButton && app && !root.opensMenuFor(app, modelData) && String(app.id).startsWith("wine-")) app.activate()
    }
    onWheel: function(wheel) {
      if (railFlick.interactive || !app) {
        wheel.accepted = false
        return
      }
      app.scroll(wheel.angleDelta.y, false)
    }

    Rectangle {
      anchors.fill: parent
      radius: Math.max(Style.space(4), Style.cornerRadius)
      color: tile.focused && !root.dragging
        ? Style.hoverFillFor(root.foreground, Commons.Color.accent)
        : (tile.hovered && !root.dragging ? Style.hoverFillFor(root.foreground, root.foreground) : "transparent")
      border.width: tile.focused && !root.dragging ? 1 : 0
      border.color: Commons.Color.accent
      Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    }

    TrayIcon {
      anchors.centerIn: parent
      width: root.iconSize
      height: width
      icon: tile.app ? root.iconFor(tile.app, tile.modelData) : ""
      allowFileSource: root.iconAllowsFile(tile.modelData)
      foreground: root.foreground
      monochrome: root.monochromeIcons
      hovered: tile.hovered || tile.focused
      scale: tile.pressed && !tile.dragged ? 0.94 : 1
      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(120)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }
    }

    // Outset urgent dot (Status.NeedsAttention): 6x6 with 1px rail cutout ring.
    Rectangle {
      visible: tile.needsAttention && !root.dragging
      z: 2
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.topMargin: -1
      anchors.leftMargin: -1
      width: Style.space(6)
      height: width
      radius: width / 2
      color: Commons.Color.urgent
      border.width: 1
      border.color: root.railCutout
    }

    // Running pip (when NOT urgent): 3.5x3.5 neutral muted foreground dot.
    Rectangle {
      visible: !tile.needsAttention && !root.dragging
      z: 2
      anchors.bottom: parent.bottom
      anchors.right: parent.right
      anchors.bottomMargin: Style.space(2)
      anchors.rightMargin: Style.space(2)
      width: Math.max(3, Style.space(3.5))
      height: width
      radius: width / 2
      color: root.foreground
      opacity: 0.45
    }

    // Star badge: always mounted and opacity-driven to avoid hover binding loops.
    // 10x10 when resting starred -> 13x13 on hover, outset at top: -2, right: -2.
    Rectangle {
      id: starSlot
      z: 3
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.topMargin: -2
      anchors.rightMargin: -2
      width: (tile.hovered || starArea.containsMouse) ? Style.space(13) : Style.space(10)
      height: width
      radius: width / 2
      opacity: tile.showStar ? 1 : 0
      color: starArea.containsMouse
        ? Style.hoverFillFor(root.foreground, Commons.Color.accent)
        : (tile.pinned && root.pinnedOnFill
          ? tile.starAccent
          : Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g, Commons.Color.popups.background.b, 0.9))
      border.width: tile.pinned || starArea.containsMouse ? 1 : 0
      border.color: tile.pinned
        ? Qt.rgba(tile.starAccent.r, tile.starAccent.g, tile.starAccent.b, 0.5)
        : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.25)

      Behavior on opacity { NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }
      Behavior on width { NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: tile.pinned ? "★" : "☆"
        font.family: Style.font.family
        font.pixelSize: (tile.hovered || starArea.containsMouse)
          ? Math.max(8, Style.font.caption - 2)
          : Math.max(7, Style.font.caption - 4)
        color: tile.pinned
          ? (root.pinnedOnFill && !starArea.containsMouse ? root.pinnedInk : tile.starAccent)
          : root.foreground
        opacity: tile.pinned || starArea.containsMouse ? 1 : 0.72
      }

      MouseArea {
        id: starArea
        anchors.fill: parent
        anchors.margins: -Style.space(3)
        enabled: tile.showStar
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        Accessible.name: tile.starTip
        onClicked: root.togglePin(tile.modelData)
      }
    }

    PanelToolTip {
      visible: tile.containsMouse && !root.dragging && !starArea.containsMouse && !!tile.app
      text: tile.app ? TrayLayout.safeTooltip(root.nameFor(tile.app, tile.modelData)) : ""
    }
    PanelToolTip {
      visible: starArea.containsMouse && tile.showStar
      text: tile.starTip
    }
  }

  // Middle scrollable list of non-empty groups.
  Flickable {
    id: railFlick
    anchors.top: parent.top
    anchors.topMargin: root.topPad - root.badgePad
    anchors.bottom: parent.bottom
    anchors.bottomMargin: root.bottomPad - root.badgePad
    anchors.left: parent.left
    anchors.right: parent.right
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: groupWrap.implicitHeight
    interactive: contentHeight > height

    Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }
    WheelScroll { flickable: railFlick; enabled: railFlick.interactive }

    Item {
      id: groupWrap
      width: railFlick.width
      implicitHeight: groupCol.implicitHeight + root.badgePad * 2

      Column {
        id: groupCol
        y: root.badgePad
        width: parent.width
        spacing: 0

        Repeater {
          id: sections
          model: root.groups

          delegate: Item {
            id: section
            required property var modelData
            required property int index

            readonly property var items: modelData && modelData.items ? modelData.items : []
            readonly property bool hasVisibleApps: !!(modelData && modelData.shown && items.some(id => !!root.appMap[id]))
            readonly property bool showDivider: hasVisibleApps && index > root.firstNonEmptyGroup
            readonly property real tilesTop: showDivider ? root.dividerSlotH : 0
            readonly property real tilesHeight: tileCol.implicitHeight

            function tileAt(idx) {
              return tileRepeater.itemAt(idx)
            }
            function tileFor(id) {
              for (var i = 0; i < tileRepeater.count; i++) {
                var item = tileRepeater.itemAt(i)
                if (item && item.modelData === id) return item
              }
              return null
            }

            visible: hasVisibleApps
            width: groupCol.width
            height: visible ? (tilesTop + tileCol.implicitHeight) : 0

            // Subtle centered 18px hairline divider between non-empty groups.
            Item {
              visible: section.showDivider
              width: parent.width
              height: root.dividerSlotH

              Rectangle {
                anchors.centerIn: parent
                width: Style.space(18)
                height: 1
                color: root.foreground
                opacity: 0.16
              }
            }

            Column {
              id: tileCol
              y: section.tilesTop
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: root.tileGap

              Repeater {
                id: tileRepeater
                model: section.items
                delegate: RailTile { groupIndex: section.index }
              }
            }
          }
        }
      }

      // Horizontal 2px insertion bar while dragging vertically.
      Rectangle {
        visible: root.dragging && root.dropGroup >= 0
        z: 10
        width: root.tileSize
        height: 2
        radius: 1
        color: Commons.Color.accent
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.badgePad + Math.max(0, Math.min(groupCol.implicitHeight - height, root.dropLineY - height / 2))
        Behavior on y { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
      }
    }
  }
}
