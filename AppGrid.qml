import QtQuick
import Quickshell.Services.SystemTray
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// An icon-only grid of tray apps under customizable headings.
//
// `groups` is the effective layout from TrayLayout.js. In `editable` mode
// (the full tray) headings can be renamed, reordered, or removed (leaving a
// heading blank renders a clean divider line), and apps can be starred or
// dragged within and between groups. Otherwise it renders a clean flat grid.
Item {
  id: root

  required property var groups
  required property var appMap
  required property var pins
  required property var strings
  property var nameFor: function(app, key) { return String(app.title || app.id) }
  property var iconFor: function(app, key) { return app ? app.icon : "" }
  property var iconAllowsFile: function(key) { return false }
  property var opensMenuFor: function(app, key) { return !!(app && app.onlyMenu) }
  property color foreground: Commons.Color.popups.text
  // Where each app lives: "in-tray", "in-tray-favorite" or "on-tray" (see
  // TrayLayout.js). The star cycles through them: uncolored, blue, green.
  property var placementFor: function(key) { return root.pins.includes(key) ? "in-tray-favorite" : "in-tray" }
  // Favorite stars carry Pocket Tray's light blue, on-bar stars green. On a
  // light popup a colored glyph is too faint, so there the color becomes the
  // pill's fill with dark ink.
  property color favoriteAccent: "#5AC8FA"
  property color barAccent: "#30D158"
  readonly property color pinnedAccent: favoriteAccent
  readonly property color pinnedInk: "#1C1C1E"
  readonly property bool pinnedOnFill: {
    var b = Commons.Color.popups.background
    return 0.2126 * b.r + 0.7152 * b.g + 0.0722 * b.b > 0.6
  }
  property bool editable: false
  property bool monochromeIcons: false
  property string focusedId: ""
  property bool keyboardActive: false
  // Where the drag ghost lives: above the scrolling card, so it isn't clipped.
  property Item ghostLayer: null
  property Flickable flickable: null

  signal menuRequested(var app, Item anchor, var mouse)
  signal togglePin(string id)
  signal moved(string id, int group, int index)
  signal renamed(int group, string name)
  signal shifted(int group, int delta)
  signal removed(int group)

  readonly property real cellH: Style.space(44)
  readonly property int cols: Math.max(1, Math.floor(width / Style.space(44)))
  readonly property real cellW: width > 0 ? Math.floor(width / cols) : Style.space(44)
  readonly property real iconSize: Style.space(24)
  readonly property int shownCount: groups.filter(g => g.shown).length
  readonly property int firstShown: groups.findIndex(g => g.shown)
  readonly property int lastShown: {
    for (var i = groups.length - 1; i >= 0; i--) if (groups[i].shown) return i
    return -1
  }
  readonly property bool editingAny: {
    for (var i = 0; i < sections.count; i++) {
      var s = sections.itemAt(i)
      if (s && s.editing) return true
    }
    return false
  }

  implicitHeight: column.implicitHeight
  height: implicitHeight

  onEditableChanged: if (!editable) cancelDrag()
  onVisibleChanged: if (!visible) cancelDrag()

  // ---------------------------------------------------------------- dragging
  property string dragId: ""
  property point dragPoint: Qt.point(0, 0)
  property int dropGroup: -1
  property int dropIndex: 0
  property int dropVisualRow: 0
  property int dropVisualCol: 0
  readonly property bool dragging: dragId !== ""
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

  // The section under the pointer, and the slot in it the app would take.
  function computeDrop() {
    if (!dragging) return
    var p = column.mapFromItem(dragSpace, dragPoint.x, dragPoint.y)
    var target = -1
    for (var i = 0; i < sections.count; i++) {
      var candidate = sections.itemAt(i)
      if (!candidate || !candidate.visible) continue
      if (target < 0 || p.y >= candidate.y) target = i
    }
    if (target < 0) return
    var section = sections.itemAt(target)
    var local = section.flowArea.mapFromItem(column, p.x, p.y)
    var index = 0
    var vRow = 0
    var vCol = 0
    if (local.y >= 0 && section.count > 0) {
      var maxRow = Math.floor((section.count - 1) / cols)
      var row = Math.max(0, Math.min(maxRow, Math.floor(local.y / cellH)))
      var lx = LayoutMirroring.enabled ? (section.flowArea.width - local.x) : local.x
      var rowItems = Math.min(cols, section.count - row * cols)
      var col = Math.max(0, Math.min(rowItems, Math.round(lx / cellW)))
      index = Math.min(section.count, row * cols + col)
      vRow = row
      vCol = col
    }
    dropGroup = target
    dropIndex = index
    dropVisualRow = vRow
    dropVisualCol = vCol
  }

  // Opens a heading for typing, scrolled into view.
  function editGroup(index) {
    var section = sections.itemAt(index)
    if (!section) return
    var f = flickable
    if (f) {
      var bottom = section.mapToItem(f.contentItem, 0, section.height).y
      if (bottom > f.contentY + f.height) f.contentY = Math.min(bottom - f.height, Math.max(0, f.contentHeight - f.height))
    }
    section.startEdit()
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
    var f = flickable
    if (!tile || !f) return
    var top = tile.mapToItem(f.contentItem, 0, 0).y
    var bottom = top + tile.height
    if (top < f.contentY) f.contentY = Math.max(0, top - Style.space(6))
    else if (bottom > f.contentY + f.height)
      f.contentY = Math.min(Math.max(0, f.contentHeight - f.height), bottom - f.height + Style.space(6))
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
    running: root.dragging && !!root.flickable
    interval: 30
    repeat: true
    onTriggered: {
      var f = root.flickable
      if (!f || !f.interactive) return
      var y = f.mapFromItem(root.dragSpace, root.dragPoint.x, root.dragPoint.y).y
      var edge = Style.space(32)
      var step = Style.space(12)
      var next = f.contentY
      if (y < edge) next -= step * Math.min(1, (edge - y) / edge)
      else if (y > f.height - edge) next += step * Math.min(1, (y - (f.height - edge)) / edge)
      next = Math.max(0, Math.min(next, f.contentHeight - f.height))
      if (next !== f.contentY) {
        f.contentY = next
        root.computeDrop()
      }
    }
  }

  Item {
    id: ghost
    parent: root.dragSpace
    visible: root.dragging && !!root.dragApp
    z: 100
    enabled: false
    width: root.cellW
    height: root.cellH
    x: root.dragPoint.x - width / 2
    y: root.dragPoint.y - height / 2
    scale: 1.08
    opacity: 0.95

    Rectangle {
      anchors.fill: parent
      anchors.margins: Style.space(2)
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

  // ------------------------------------------------------------------- tiles
  component Tile: MouseArea {
    id: tile
    required property string modelData
    required property int index
    required property int groupIndex

    readonly property var app: root.appMap[modelData] ?? null
    readonly property string placement: root.placementFor(modelData)
    readonly property bool pinned: placement !== "in-tray"
    readonly property color starAccent: placement === "on-tray" ? root.barAccent : root.pinnedAccent
    readonly property string starTip: root.strings.t(placement === "on-tray" ? "placeOnBarNext"
      : (placement === "in-tray-favorite" ? "placeFavoriteNext" : "star"))
    readonly property bool hovered: tileHover.hovered
    readonly property bool focused: root.keyboardActive && root.focusedId === modelData
    readonly property bool needsAttention: !!app && app.status === Status.NeedsAttention
    property bool dragged: false
    property point pressAt: Qt.point(0, 0)

    HoverHandler { id: tileHover }

    width: root.cellW
    height: root.cellH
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
    onReleased: if (dragged) { root.endDrag(); dragged = false }
    onCanceled: if (dragged) { root.cancelDrag(); dragged = false }
    onClicked: function(mouse) {
      if (dragged) { dragged = false; return }
      if (!app) return
      if (mouse.button === Qt.RightButton || (mouse.button === Qt.LeftButton && root.opensMenuFor(app, modelData)))
        root.menuRequested(app, tile, mouse)
      else if (mouse.button === Qt.MiddleButton) app.secondaryActivate()
      else app.activate()
    }
    onDoubleClicked: function(mouse) {
      if (mouse.button === Qt.LeftButton && app && !root.opensMenuFor(app, modelData) && String(app.id).startsWith("wine-")) app.activate()
    }
    // Forward wheel to the app unless the card itself needs scrolling.
    onWheel: function(wheel) {
      if ((root.flickable && root.flickable.interactive) || !app) {
        wheel.accepted = false
        return
      }
      app.scroll(wheel.angleDelta.y, false)
    }

    Rectangle {
      anchors.fill: parent
      anchors.margins: Style.space(2)
      radius: Math.max(Style.space(4), Style.cornerRadius)
      color: tile.focused && !root.dragging
        ? Style.hoverFillFor(root.foreground, Commons.Color.accent)
        : (tile.hovered && !root.dragging ? Style.hoverFillFor(root.foreground, root.foreground) : "transparent")
      border.width: tile.focused && !root.dragging ? 1 : 0
      border.color: Commons.Color.accent
      Behavior on color { ColorAnimation { duration: Style.duration(120) } }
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

    // Attention dot for items reporting Status.NeedsAttention.
    Rectangle {
      visible: tile.needsAttention && !root.dragging
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.topMargin: Style.space(5)
      anchors.leftMargin: Style.space(5)
      width: Style.space(5)
      height: width
      radius: width / 2
      color: Commons.Color.urgent
    }

    // Star badge: pinned apps show a subtle corner indicator; hovering any
    // tile in edit mode reveals a clickable star without overlapping the center.
    Rectangle {
      id: starSlot
      visible: root.editable && (tile.pinned || tile.hovered) && !root.dragging
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.topMargin: Style.space(2)
      anchors.rightMargin: Style.space(2)
      width: Style.space(15)
      height: width
      radius: width / 2
      color: starArea.containsMouse
        ? Style.hoverFillFor(root.foreground, Commons.Color.accent)
        : (tile.pinned && root.pinnedOnFill
          ? tile.starAccent
          : Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g, Commons.Color.popups.background.b, 0.85))
      border.width: tile.pinned || starArea.containsMouse ? 1 : 0
      border.color: tile.pinned
        ? Qt.rgba(tile.starAccent.r, tile.starAccent.g, tile.starAccent.b, 0.45)
        : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.25)

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: tile.pinned ? "★" : "☆"
        font.family: Style.font.family
        font.pixelSize: Math.max(9, Style.font.caption - 2)
        color: tile.pinned ? (root.pinnedOnFill && !starArea.containsMouse ? root.pinnedInk : tile.starAccent) : root.foreground
        opacity: tile.pinned || starArea.containsMouse ? 1 : 0.7
      }
      MouseArea {
        id: starArea
        anchors.fill: parent
        anchors.margins: -Style.space(2)
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        Accessible.name: tile.starTip
        onClicked: root.togglePin(tile.modelData)
      }
    }

    PanelToolTip {
      visible: tile.containsMouse && !root.dragging && !starArea.containsMouse && !!tile.app
      text: tile.app ? root.nameFor(tile.app, tile.modelData) : ""
    }
    PanelToolTip {
      visible: starArea.containsMouse && starSlot.visible
      text: tile.starTip
    }
  }

  // Small glyph button used in section headings.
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
      color: glyph.containsMouse ? Style.hoverFillFor(root.foreground, root.foreground) : "transparent"
    }
    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: glyph.glyphText
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      color: root.foreground
      opacity: glyph.containsMouse ? 1 : 0.65
    }
    PanelToolTip { visible: glyph.containsMouse && glyph.tip !== ""; text: glyph.tip }
  }

  // ---------------------------------------------------------------- sections
  Column {
    id: column
    width: parent.width

    Repeater {
      id: sections
      model: root.groups

      delegate: Item {
        id: section
        required property var modelData
        required property int index

        readonly property var items: modelData.items
        readonly property int count: items.length
        readonly property Item flowArea: flow
        readonly property bool first: index === root.firstShown
        readonly property bool last: index === root.lastShown
        readonly property bool blank: modelData.label === ""
        property bool editing: false

        readonly property real sectionHeaderH: !root.editable ? 0
          : (editing || !blank ? Style.space(24) : (first ? (root.shownCount > 1 ? Style.space(16) : Style.space(10)) : Style.space(18)))
        readonly property real emptyDropH: Style.space(32)

        function startEdit() {
          nameField.text = modelData.label
          editing = true
          Qt.callLater(function() {
            nameField.forceActiveFocus()
            nameField.selectAll()
          })
        }
        function commit() {
          if (!editing) return
          editing = false
          if (nameField.text.trim() !== modelData.label) root.renamed(index, nameField.text)
        }
        function tileFor(id) {
          for (var i = 0; i < tileRepeater.count; i++) {
            var item = tileRepeater.itemAt(i)
            if (item && item.modelData === id) return item
          }
          return null
        }

        visible: modelData.shown && (root.editable || count > 0)
        width: column.width
        height: visible
          ? sectionHeaderH
            + (count > 0 ? flow.height : (root.editable ? emptyDropH : 0))
            + (root.editable && !last ? Style.space(4) : 0)
          : 0

        // Heading: a customizable title, or a clean divider line when left blank.
        Item {
          id: header
          visible: root.editable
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
            color: root.foreground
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
            text: root.strings.t("addHeading")
            elide: Text.ElideRight
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.italic: true
            color: root.foreground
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
            color: root.foreground
            opacity: section.blank && !header.hot ? 0.22 : 0.16
          }

          TextField {
            id: nameField
            visible: section.editing
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            foreground: root.foreground
            font.pixelSize: Style.font.caption
            horizontalPadding: Style.space(6)
            verticalPadding: Style.space(2)
            maximumLength: 40
            placeholderText: root.strings.t("groupName")
            onAccepted: section.commit()
            onActiveFocusChanged: if (!activeFocus) section.commit()
            Keys.onEscapePressed: function(event) {
              section.editing = false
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
              tip: root.strings.t("moveUp")
              visible: !section.first
              onClicked: root.shifted(section.index, -1)
            }
            GlyphButton {
              glyphText: "\u{F0140}"
              tip: root.strings.t("moveDown")
              visible: !section.last
              onClicked: root.shifted(section.index, 1)
            }
            GlyphButton {
              glyphText: "\u{F03EB}"
              tip: root.strings.t("rename")
              onClicked: section.startEdit()
            }
            GlyphButton {
              glyphText: "\u{F0156}"
              tip: root.strings.t("removeGroup")
              visible: root.shownCount > 1
              onClicked: root.removed(section.index)
            }
          }
        }

        Flow {
          id: flow
          y: section.sectionHeaderH
          width: parent.width
          visible: section.count > 0

          Repeater {
            id: tileRepeater
            model: section.items
            delegate: Tile { groupIndex: section.index }
          }
        }

        // An empty group still takes drops.
        Rectangle {
          visible: section.count === 0 && root.editable
          y: section.sectionHeaderH
          width: parent.width
          height: section.emptyDropH
          radius: Math.max(Style.space(4), Style.cornerRadius)
          color: root.dropGroup === section.index ? Style.hoverFillFor(root.foreground, root.foreground) : "transparent"
          border.width: 1
          border.color: root.dropGroup === section.index
            ? Commons.Color.accent
            : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.16)
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.strings.t("dropHere")
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            color: root.foreground
            opacity: root.dropGroup === section.index ? 0.85 : 0.45
          }
        }

        // Where the dragged app will land.
        Rectangle {
          readonly property real logicalX: root.dropVisualCol * root.cellW
          readonly property real rawX: LayoutMirroring.enabled
            ? (section.width - logicalX - width / 2)
            : (logicalX - width / 2)
          visible: root.dragging && root.dropGroup === section.index && section.count > 0
          width: 2
          height: root.cellH - Style.space(14)
          radius: 1
          color: Commons.Color.accent
          x: Math.max(0, Math.min(section.width - width, rawX))
          y: section.sectionHeaderH + root.dropVisualRow * root.cellH + Style.space(7)
          Behavior on x { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
          Behavior on y { NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic } }
        }
      }
    }
  }
}
