import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "AccentInk.js" as AccentInk
import "TrayLayout.js" as TrayLayout

// The Pocket suite's own apps as tabs on the card's side, and the peek that
// slides out of one. Drawn beside the card, in the card's coordinates, and moved
// between the bar and the drawer together with the shelf (TrayButton.parkShelf).
//
// Each app's real widget slot is lent to a holder in its tab (or stays on the bar
// if the user put it there): same instance, same service, panel and hotkey. The
// holder is always visible, so the bar never unloads the widget, but see-through
// and out of the pointer's way: the tab draws the glyph, and passes every click
// and scroll on to the widget's own button, which does what it always did.
Item {
  id: edge

  // Slots of suite apps by widget ID, and those placed on the bar (WidgetShelf).
  property var slotById: ({})
  property var strings
  property color foreground: Commons.Color.popups.text
  readonly property color surface: Commons.Color.popups.background
  property var borderSpec
  // Where the card stands on its screen.
  property real cardX: 0
  property real cardY: 0
  property real cardWidth: 0
  property real screenWidth: 0
  property real screenHeight: 0
  // The favorites card or the full tray is open.
  property bool active: false

  // The peek's "Open": the tray steps out of the window's way first.
  signal aboutToOpenApp()

  // --- layout --------------------------------------------------------------

  readonly property real tabTop: Style.space(TrayLayout.TAB_TOP)
  readonly property real tabHeight: Style.space(TrayLayout.TAB_HEIGHT)
  readonly property real tabGap: Style.space(TrayLayout.TAB_GAP)
  readonly property real tabLongest: Style.space(TrayLayout.TAB_MAX)
  readonly property real peekWidth: Style.space(TrayLayout.PEEK_WIDTH)
  readonly property real screenMargin: Style.space(5)
  readonly property real borderWidth: Math.max(1, Border.uniformWidth(borderSpec))
  readonly property color borderColor: Border.color(borderSpec)
  readonly property var ids: TrayLayout.suiteTabs(Object.keys(slotById))
  readonly property real minimumCardHeight: TrayLayout.tabsHeight(ids.length, tabTop, tabHeight, tabGap)
  readonly property real reservedSideWidth: ids.length > 0 ? (tabLongest + screenMargin) : 0
  readonly property string side: TrayLayout.edgeSide(cardX, cardWidth, screenWidth, tabLongest + peekWidth + screenMargin)
  readonly property bool onLeft: side === "left"
  function rowY(index) { return TrayLayout.tabY(index, tabTop, tabHeight, tabGap) }

  // Holders the shelf lends the slots to, by widget ID.
  property var holders: ({})

  // Everything that takes the pointer, in the card's coordinates, for the
  // drawer's input mask: the gaps between stay click-through.
  readonly property var hitRects: {
    if (!active) return []
    var out = []
    for (var i = 0; i < tabs.count; i++) {
      var t = tabs.itemAt(i)
      if (t && t.present) out.push(Qt.rect(onLeft ? -t.length : cardWidth, t.y, t.length, tabHeight))
    }
    if (peeking) out.push(Qt.rect(peek.x, peek.y, peek.width, peek.height))
    return out
  }

  // --- which peek ------------------------------------------------------------

  property int hoveredTab: -1
  property int peekTab: -1
  readonly property bool peeking: peekTab >= 0
  // What the peek draws; stays while it slides back in.
  property int drawnTab: -1
  readonly property var app: drawnTab >= 0 ? tabs.itemAt(drawnTab) : null
  readonly property bool hovered: active && (hoveredTab >= 0 || (peeking && peekHover.hovered) || seekBar.dragging)

  onActiveChanged: if (!active) { openTimer.stop(); closeTimer.stop(); hoveredTab = -1; peekTab = -1; keyActive = false }
  onPeekTabChanged: if (peekTab >= 0) drawnTab = peekTab
  onHoveredTabChanged: {
    if (active && hoveredTab >= 0 && hoveredTab !== peekTab) openTimer.restart()
    else openTimer.stop()
  }
  onHoveredChanged: {
    if (hovered || !peeking || keyActive) closeTimer.stop()
    else closeTimer.restart()
  }
  Timer {
    id: openTimer
    interval: 90
    onTriggered: if (edge.active && edge.hoveredTab >= 0) { edge.keyActive = false; edge.peekTab = edge.hoveredTab }
  }
  Timer {
    id: closeTimer
    interval: 220
    onTriggered: if (!edge.hovered && !edge.keyActive) edge.peekTab = -1
  }

  // --- keyboard --------------------------------------------------------------

  // The tray's key catcher steers these: keyControl -1 is the tab itself, then
  // the peek's controls in order.
  property bool keyActive: false
  property int keyControl: -1
  readonly property var controls: app ? TrayLayout.peekControls(app.kind, app.condition) : []
  onControlsChanged: if (keyControl >= controls.length) keyControl = controls.length - 1

  function presentTabs() {
    var out = []
    for (var i = 0; i < tabs.count; i++) if (tabs.itemAt(i).present) out.push(i)
    return out
  }
  function enterKeys() {
    var list = presentTabs()
    if (!active || !list.length) return false
    if (list.indexOf(peekTab) === -1) peekTab = list[0]
    keyControl = -1
    keyActive = true
    return true
  }
  function leaveKeys() {
    keyActive = false
    if (!hovered) peekTab = -1
  }
  function moveKeys(dx, dy) {
    if (dy !== 0) {
      var list = presentTabs()
      var at = Math.max(0, Math.min(list.length - 1, list.indexOf(peekTab) + dy))
      if (list[at] !== peekTab) { peekTab = list[at]; keyControl = -1 }
    } else {
      keyControl = Math.max(-1, Math.min(controls.length - 1, keyControl + dx))
    }
  }
  function activateKeys() {
    if (!app) return
    if (keyControl < 0) app.press(Qt.LeftButton)
    else run(controls[keyControl])
  }
  function hasKey(name) { return keyActive && keyControl >= 0 && controls[keyControl] === name }

  function run(name) {
    var target = app
    if (!target) return
    if (name === "open") aboutToOpenApp()
    target.run(name)
  }

  // --- tabs --------------------------------------------------------------------

  component Label: Text {
    textFormat: Text.PlainText
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
    color: edge.foreground
    elide: Text.ElideRight
    horizontalAlignment: Text.AlignLeft
  }

  Repeater {
    id: tabs
    // Always all three, so a holder never goes while a slot is in it.
    model: TrayLayout.SUITE_APPS

    delegate: Item {
      id: tab
      required property var modelData
      required property int index
      readonly property string appId: modelData.id
      readonly property string kind: modelData.kind
      readonly property color accent: modelData.accent
      readonly property color accentInk: AccentInk.ink(accent, edge.surface)

      // --- the app, read from its own widget. A plugin only gets its own
      // service from the shell, so the tray goes by what the widget shows.
      readonly property var slot: edge.slotById[appId] || null
      readonly property var widget: slot ? slot.activeItem : null
      readonly property bool present: !!widget
      readonly property var service: widget && widget.service ? widget.service : null
      readonly property bool isHifi: kind === "hifi"
      readonly property bool isCam: kind === "cam"
      readonly property bool playing: !!widget && !isCam && !!(isHifi ? widget.isPlaying : widget.playing)
      readonly property bool hasMedia: !!widget && !isCam && !!(isHifi ? widget.hasTrack : widget.hasMedia)
      readonly property string condition: !widget ? "closed" : TrayLayout.suiteState(kind, isCam
        ? { camState: String(widget.camState) }
        : { running: isHifi ? widget.isRunning : widget.hasPlayer, playing: playing, hasMedia: hasMedia })
      readonly property bool live: condition === "live"
      readonly property string title: words(!widget ? "" : (isHifi ? widget.trackTitle : (isCam ? "" : widget.title)))
      readonly property string subtitle: words(!widget ? "" : (isHifi ? widget.trackArtist : (isCam ? "" : widget.channel)))
      readonly property string quality: words(widget && isHifi ? (widget.qualitySpec || widget.qualityBadge) : "")
      readonly property string shortQuality: words(widget && isHifi ? widget.qualityBadge : "")
      readonly property string art: widget && !isCam ? TrayLayout.safeArtUrl(widget.artUrl) : ""
      readonly property real duration: seconds(!widget || isCam ? 0 : (isHifi ? widget.trackLength : widget.duration))
      readonly property real position: seconds(!widget || isCam ? 0 : (isHifi ? widget.trackPosition : widget.position))
      readonly property bool canSeek: !!widget && !isCam && duration > 0
        && !!(isHifi ? (service && service.canSeek) : widget.canSeek)
      readonly property bool isLive: hasMedia && TrayLayout.peekIsLive(kind, duration, canSeek)
      readonly property string camLine: words(widget && isCam ? widget.lineText : "")
      readonly property bool camError: !!(widget && isCam && widget.line && widget.line.error)

      function words(value) { return TrayLayout.clampText(value, TrayLayout.MAX_LABEL_CHARS, false).trim() }
      function seconds(value) { var n = Number(value); return isFinite(n) && n > 0 ? n : 0 }

      function can(name) {
        if (name === "open") return !!widget && ((!!service && typeof service.openApp === "function") || (!!widget.bar && typeof widget.bar.run === "function"))
        if (!service || isCam) return false
        if (name === "playPause") return typeof service.playPause === "function" && (isHifi ? !!service.canPlayPause : !!widget.hasPlayer)
        if (name === "next") return typeof service.next === "function" && !!service.canGoNext
        // Pocket TV's own panel also goes back to the start of the video.
        return typeof service.previous === "function" && (!!service.canGoPrevious || (!isHifi && canSeek && position > 4))
      }
      function run(name) {
        if (!can(name)) return
        if (name === "open") {
          if (service && typeof service.openApp === "function") service.openApp(widget.bar)
          else if (widget.bar && typeof widget.bar.run === "function") widget.bar.run("pocket-" + kind + " open")
        } else if (name === "playPause" && service && typeof service.playPause === "function") service.playPause(widget.bar)
        else if (name === "next" && service && typeof service.next === "function") service.next(widget.bar)
        else if (name === "previous" && service && typeof service.previous === "function") service.previous(widget.bar)
      }
      function seekTo(value) { if (canSeek && service && typeof service.seek === "function") service.seek(value) }
      // The players only report where they are when asked.
      function tick() {
        if (!service) return
        if (!isHifi) {
          if (typeof service.tickPosition === "function") service.tickPosition()
        } else if (service.player && typeof service.player.positionChanged === "function") {
          service.player.positionChanged()
        }
      }

      // The widget's own button, wherever the widget is now.
      function button() {
        var kids = widget ? widget.children : []
        for (var i = 0; i < kids.length; i++) if (kids[i] && typeof kids[i].triggerPress === "function") return kids[i]
        return null
      }
      function press(mouseButton) {
        var b = button()
        if (b) b.triggerPress(mouseButton)
      }

      // --- looks
      readonly property int row: edge.ids.indexOf(appId)
      readonly property bool joined: edge.drawnTab === index && peek.shown > 0
      // The tab a peek hangs on comes out all the way, so the two are one shape.
      readonly property real length: Style.space(joined || edge.peekTab === index ? TrayLayout.TAB_MAX : TrayLayout.tabExtent(condition))
      property real drawnLength: length
      Behavior on drawnLength { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }

      y: edge.rowY(Math.max(0, row))
      x: edge.onLeft ? -drawnLength : edge.cardWidth
      width: drawnLength
      height: edge.tabHeight

      Item {
        id: holder
        anchors.centerIn: parent
        width: childrenRect.width
        height: childrenRect.height
        opacity: 0
        enabled: false
      }
      Component.onCompleted: {
        var next = Object.assign({}, edge.holders)
        next[appId] = holder
        edge.holders = next
      }

      // Cut off at the card's edge, so it comes out from behind it.
      Item {
        anchors.fill: parent
        visible: tab.present
        clip: true

        Rectangle {
          readonly property real tuck: radius + edge.borderWidth
          x: edge.onLeft ? (tab.joined ? -tuck : 0) : -tuck
          width: parent.width + tuck * (tab.joined ? 2 : 1)
          height: parent.height
          radius: Math.max(Style.cornerRadius, Style.space(6))
          color: edge.surface
          border.width: edge.borderWidth
          border.color: edge.borderColor
        }

        // The brand stitch: only while live.
        Column {
          visible: tab.live
          anchors.verticalCenter: parent.verticalCenter
          x: edge.onLeft ? edge.borderWidth + Style.space(2) : parent.width - width - edge.borderWidth - Style.space(2)
          spacing: Style.space(3)
          Repeater {
            model: Math.max(1, Math.floor((edge.tabHeight - Style.space(9)) / Style.space(7)))
            Rectangle { width: Style.space(2); height: Style.space(4); color: tab.accentInk }
          }
        }

        PocketGlyph {
          id: glyph
          anchors.centerIn: parent
          anchors.horizontalCenterOffset: tab.live ? (edge.onLeft ? 1 : -1) * Style.space(1) : 0
          width: Style.space(18)
          height: width
          source: Qt.resolvedUrl("icons/" + TrayLayout.tabGlyph(tab.kind, tab.condition))
          color: tab.live ? tab.accentInk : edge.foreground
          animateColor: true
          opacity: tab.condition === "closed" ? 0.5 : (tab.condition === "unknown" ? 0.6 : 1)
          scale: tabMouse.pressed ? 0.9 : 1
          Behavior on scale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
        }
        // As on Pocket Cam's own tile: the outline alone would say nothing uses it.
        Label {
          visible: tab.condition === "unknown"
          anchors.left: glyph.right
          anchors.bottom: glyph.bottom
          anchors.leftMargin: -Style.space(2)
          anchors.bottomMargin: -Style.space(3)
          text: "?"
          font.bold: true
        }

        Rectangle {
          visible: edge.keyActive && edge.keyControl < 0 && edge.peekTab === tab.index
          anchors.fill: parent
          anchors.margins: edge.borderWidth + Style.space(2)
          radius: Style.space(4)
          color: "transparent"
          border.width: Math.max(1, Style.space(2))
          border.color: edge.foreground
        }

        MouseArea {
          id: tabMouse
          anchors.fill: parent
          enabled: edge.active && tab.present
          acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          Accessible.role: Accessible.Button
          Accessible.name: edge.strings.t("tab." + tab.condition).arg(tab.modelData.name)
          Accessible.onPressAction: tab.press(Qt.LeftButton)
          onContainsMouseChanged: {
            if (containsMouse) edge.hoveredTab = tab.index
            else if (edge.hoveredTab === tab.index) edge.hoveredTab = -1
          }
          onClicked: function(mouse) { tab.press(mouse.button) }
          onWheel: function(wheel) {
            var b = tab.button()
            if (b && typeof b.wheelMoved === "function") b.wheelMoved(wheel.angleDelta.y)
          }
        }
      }
      onPresentChanged: {
        if (present) return
        if (edge.hoveredTab === index) edge.hoveredTab = -1
        if (edge.peekTab === index) { edge.peekTab = -1; edge.keyActive = false }
      }
    }
  }

  // --- the peek ------------------------------------------------------------------

  component Badge: Rectangle {
    id: badge
    property string text: ""
    // Said instead of `text` where that doesn't fit.
    property string shortText: text
    readonly property bool cramped: full.implicitWidth + Style.space(12) > maximumWidth
    property bool filled: false
    property color fill: edge.foreground
    property real maximumWidth: Style.space(110)
    visible: text !== ""
    width: Math.min(maximumWidth, badgeText.implicitWidth + Style.space(12))
    height: badgeText.implicitHeight + Style.space(4)
    radius: Math.min(Style.space(4), Style.cornerRadius)
    color: filled ? fill : "transparent"
    border.width: filled ? 0 : 1
    border.color: Qt.rgba(edge.foreground.r, edge.foreground.g, edge.foreground.b, 0.4)
    Label { id: full; visible: false; text: badge.text; font.bold: true }
    Label {
      id: badgeText
      anchors.centerIn: parent
      width: Math.min(implicitWidth, badge.width - Style.space(8))
      text: badge.cramped ? badge.shortText : badge.text
      color: badge.filled ? TrayLayout.SUITE_INK : edge.foreground
      font.bold: true
    }
  }

  component RoundButton: Rectangle {
    id: round
    property string action: ""
    property string glyphText: ""
    property bool primary: false
    readonly property bool usable: !!edge.app && edge.app.can(action)
    width: Style.space(primary ? 34 : 28)
    height: width
    radius: width / 2
    color: primary && edge.app ? edge.app.accent
      : (roundMouse.containsMouse && usable ? Style.hoverFillFor(edge.foreground, edge.foreground) : "transparent")
    opacity: usable ? 1 : 0.35
    scale: roundMouse.pressed ? 0.95 : 1
    Behavior on scale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: round.glyphText
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      color: round.primary ? TrayLayout.SUITE_INK : edge.foreground
    }
    Rectangle {
      visible: edge.hasKey(round.action)
      anchors.fill: parent
      anchors.margins: -Style.space(3)
      radius: width / 2
      color: "transparent"
      border.width: Math.max(1, Style.space(2))
      border.color: edge.foreground
    }
    MouseArea {
      id: roundMouse
      anchors.fill: parent
      enabled: round.usable && edge.peeking
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      Accessible.role: Accessible.Button
      Accessible.name: edge.strings.t(round.action === "playPause" ? (edge.app && edge.app.playing ? "pause" : "play") : round.action)
      Accessible.onPressAction: edge.run(round.action)
      onClicked: edge.run(round.action)
    }
  }

  // Slides out of the tab, cut off at the tab's edge while it does.
  Item {
    id: peek
    readonly property real padding: Style.space(12)
    readonly property var place: TrayLayout.peekRect({
      side: edge.side, cardX: edge.cardX, cardY: edge.cardY, cardW: edge.cardWidth, tabs: edge.tabLongest,
      tabY: edge.app ? edge.app.y : 0, width: edge.peekWidth, height: content.implicitHeight + padding * 2,
      screenW: edge.screenWidth, screenH: edge.screenHeight, margin: edge.screenMargin
    })
    property real shown: edge.peeking ? 1 : 0
    Behavior on shown {
      id: sliding
      NumberAnimation { duration: Style.duration(sliding.targetValue > 0 ? 180 : 120); easing.type: Easing.OutCubic }
    }
    x: place.x - edge.cardX
    y: place.y - edge.cardY
    width: place.width
    height: place.height
    clip: true
    visible: shown > 0 && !!edge.app

    HoverHandler { id: peekHover; enabled: edge.peeking }
    Accessible.role: Accessible.Pane
    Accessible.name: edge.app ? edge.app.modelData.name : ""

    Rectangle {
      id: sheet
      readonly property bool level: !!edge.app && Math.abs(edge.app.y - peek.y) < 1
      width: parent.width
      height: parent.height
      x: (edge.onLeft ? 1 : -1) * width * (1 - peek.shown)
      color: edge.surface
      radius: Style.cornerRadius
      topRightRadius: edge.onLeft && level ? 0 : radius
      topLeftRadius: !edge.onLeft && level ? 0 : radius
      border.width: edge.borderWidth
      border.color: edge.borderColor

      // A click on the peek is not a click outside the tray.
      MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; enabled: edge.peeking }

      // No line between the tab and its peek.
      Rectangle {
        x: edge.onLeft ? parent.width - width : 0
        y: (edge.app ? edge.app.y - peek.y : 0) + edge.borderWidth
        width: edge.borderWidth
        height: edge.tabHeight - edge.borderWidth * 2
        color: edge.surface
      }

      Column {
        id: content
        x: peek.padding
        y: peek.padding
        width: parent.width - peek.padding * 2
        spacing: Style.space(8)
        LayoutMirroring.enabled: Commons.I18n.rightToLeft
        LayoutMirroring.childrenInherit: true

        readonly property var app: edge.app
        readonly property bool player: !!app && TrayLayout.hasPlayerControls(app.kind, app.condition)

        // --- something is loaded
        Row {
          visible: content.player
          width: parent.width
          spacing: Style.space(10)

          Column {
            id: picture
            readonly property bool wanted: content.player && (content.app.isHifi || content.app.art !== "")
            visible: wanted && (content.app.isHifi || art.status !== Image.Error)
            width: Style.space(content.player && !content.app.isHifi ? 80 : 54)
            spacing: Style.space(2)
            Rectangle {
              width: parent.width
              height: content.player && !content.app.isHifi ? Math.round(width * 9 / 16) : width
              color: Qt.rgba(edge.foreground.r, edge.foreground.g, edge.foreground.b, 0.08)
              SizedImage {
                id: art
                anchors.fill: parent
                crop: true
                cache: false
                url: picture.wanted && peek.visible ? content.app.art : ""
              }
              PocketGlyph {
                anchors.centerIn: parent
                visible: content.player && content.app.isHifi && art.status !== Image.Ready
                width: Style.space(26)
                height: width
                source: Qt.resolvedUrl("icons/pocket-hifi-idle.svg")
                color: edge.foreground
                opacity: 0.85
              }
            }
            // YouTube's pictures say where they come from, as in Pocket TV's panel.
            Label {
              visible: content.player && !content.app.isHifi
              text: "YouTube"
              opacity: 0.7
            }
          }

          Column {
            width: parent.width - (picture.visible ? picture.width + parent.spacing : 0)
            spacing: Style.space(3)
            Label {
              width: parent.width
              text: content.player ? (content.app.title || content.app.modelData.name) : ""
              font.pixelSize: Style.font.body
              font.bold: true
              wrapMode: Text.Wrap
              maximumLineCount: content.player && content.app.isHifi ? 1 : 2
            }
            Label {
              visible: text !== ""
              width: parent.width
              text: content.player ? content.app.subtitle : ""
              opacity: 0.75
            }
            Row {
              id: badges
              width: parent.width
              spacing: Style.space(5)
              Badge {
                id: pausedBadge
                text: content.player && content.app.condition === "paused" ? edge.strings.t("paused") : ""
              }
              Badge {
                filled: true
                maximumWidth: badges.width - (pausedBadge.visible ? pausedBadge.width + badges.spacing : 0)
                fill: content.player ? content.app.accent : edge.foreground
                text: !content.player ? "" : (content.app.isLive ? edge.strings.t("live") : content.app.quality)
                shortText: !content.player || content.app.isLive ? text : content.app.shortQuality
              }
            }
          }
        }

        // Time runs left to right in every language.
        Item {
          visible: content.player && !content.app.isLive
          width: parent.width
          height: seekBar.height
          LayoutMirroring.enabled: false
          LayoutMirroring.childrenInherit: true
          readonly property real timeWidth: Math.max(elapsed.implicitWidth, total.implicitWidth)
          Label {
            id: elapsed
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: TrayLayout.formatTime(seekBar.dragging ? seekBar.liveValue : (content.player ? content.app.position : 0))
            opacity: 0.75
          }
          PanelSlider {
            id: seekBar
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: parent.timeWidth + Style.space(4)
            anchors.rightMargin: parent.timeWidth + Style.space(4)
            anchors.verticalCenter: parent.verticalCenter
            enabled: content.player && content.app.canSeek && edge.peeking
            maximum: Math.max(1, content.player ? content.app.duration : 1)
            value: content.player ? Math.min(maximum, content.app.position) : 0
            step: 5
            trackColor: Qt.rgba(edge.foreground.r, edge.foreground.g, edge.foreground.b, 0.18)
            fillColor: content.app ? content.app.accentInk : edge.foreground
            knobColor: edge.foreground
            knobSize: Style.space(10)
            Accessible.role: Accessible.Slider
            Accessible.name: edge.strings.t("seek")
            // A drag begun on one track must not land in the next.
            readonly property string track: content.player ? [content.app.appId, content.app.title, content.app.duration].join("\n") : ""
            property string draggedTrack: ""
            // `released` comes right after a drag ends, but not after a cancelled one.
            onDraggingChanged: {
              if (dragging) draggedTrack = track
              else Qt.callLater(function() { if (!seekBar.dragging) seekBar.draggedTrack = "" })
            }
            onReleased: value => { if (dragging || draggedTrack === "" || draggedTrack === track) content.app.seekTo(value); draggedTrack = "" }
          }
          Label {
            id: total
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: TrayLayout.formatTime(content.player ? content.app.duration : 0)
            opacity: 0.75
          }
        }

        Row {
          visible: content.player
          x: Math.round((parent.width - width) / 2)
          spacing: Style.space(12)
          LayoutMirroring.enabled: false
          LayoutMirroring.childrenInherit: true
          RoundButton { anchors.verticalCenter: parent.verticalCenter; action: "previous"; glyphText: "\u{F04AE}" }
          RoundButton { action: "playPause"; primary: true; glyphText: content.app && content.app.playing ? "\u{F03E4}" : "\u{F040A}" }
          RoundButton { anchors.verticalCenter: parent.verticalCenter; action: "next"; glyphText: "\u{F04AD}" }
        }

        // --- Pocket Cam, and anything with nothing loaded
        Item {
          visible: !content.player
          width: parent.width
          height: Math.max(name.implicitHeight, camBadge.visible ? camBadge.height : 0)
          Label {
            id: name
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width - (camBadge.visible ? camBadge.width + Style.space(6) : 0))
            text: content.app ? content.app.modelData.name : ""
            font.pixelSize: Style.font.body
            font.bold: true
          }
          Badge {
            id: camBadge
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            filled: !!content.app && content.app.live
            fill: content.app ? content.app.accent : edge.foreground
            text: {
              if (!content.app || !content.app.isCam) return ""
              var words = { live: "camOnAir", hidden: "camHidden", inUse: "camInUse" }[content.app.condition]
              return words ? edge.strings.t(words) : ""
            }
          }
        }
        Label {
          visible: !content.player && text !== ""
          width: parent.width
          wrapMode: Text.Wrap
          maximumLineCount: 3
          text: {
            var a = content.app
            if (!a) return ""
            if (a.isCam) return a.camLine
            if (a.condition === "closed") return edge.strings.t("notRunning").arg(a.modelData.name)
            return edge.strings.t(a.isHifi ? "nothingPlaying" : "nothingOn")
          }
          color: content.app && content.app.camError ? AccentInk.ink(Commons.Color.urgent, edge.surface) : edge.foreground
          opacity: 0.85
        }
        Rectangle {
          visible: !content.player
          width: parent.width
          height: Style.space(28)
          radius: Math.min(Style.space(6), Style.cornerRadius)
          color: openMouse.containsMouse ? Style.hoverFillFor(edge.foreground, edge.foreground) : "transparent"
          border.width: edge.hasKey("open") ? Math.max(1, Style.space(2)) : 1
          border.color: Qt.rgba(edge.foreground.r, edge.foreground.g, edge.foreground.b, edge.hasKey("open") ? 1 : 0.3)
          Label {
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - Style.space(12))
            text: content.app ? edge.strings.t("openApp").arg(content.app.modelData.name) : ""
          }
          MouseArea {
            id: openMouse
            anchors.fill: parent
            enabled: edge.peeking
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            Accessible.role: Accessible.Button
            Accessible.name: content.app ? edge.strings.t("openApp").arg(content.app.modelData.name) : ""
            Accessible.onPressAction: edge.run("open")
            onClicked: edge.run("open")
          }
        }
      }
    }
  }

  // Only while a peek is out over something playing.
  Timer {
    interval: 1000
    repeat: true
    triggeredOnStart: true
    running: edge.peeking && !!edge.app && edge.app.live && !edge.app.isCam
    onTriggered: edge.app.tick()
  }
}
