import QtQuick
import QtQuick.Effects
import qs.Commons

// One-color Pocket glyph: draws a monochrome SVG re-inked through its alpha
// mask to `color`, so it follows whatever ink it is given (the bar foreground
// on a tile, the popup text color in a panel header). The same technique as
// Pocket Tray's TrayIcon.qml. Kept as a copy in each Pocket plugin, since
// plugins can't share files.
Item {
  id: root

  property url source
  property color color: "white"
  // Fade between inks (the tile's idle-to-playing change). Off for static use.
  property bool animateColor: false

  implicitWidth: Style.space(16)
  implicitHeight: Style.space(16)

  Image {
    id: glyphImage
    anchors.fill: parent
    fillMode: Image.PreserveAspectFit
    sourceSize.width: Math.max(1, Math.round(width * Screen.devicePixelRatio))
    sourceSize.height: Math.max(1, Math.round(height * Screen.devicePixelRatio))
    source: root.source
    // Hidden layer the mask samples.
    visible: false
    layer.enabled: true
  }

  Rectangle {
    anchors.fill: glyphImage
    color: root.color
    Behavior on color {
      enabled: root.animateColor
      ColorAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
    }
    layer.enabled: true
    layer.effect: MultiEffect {
      maskEnabled: true
      maskSource: glyphImage
      maskThresholdMin: 0.5
      maskSpreadAtMin: 1.0
    }
  }
}
