import QtQuick
import QtQuick.Effects
import qs.Commons
import "TrayLayout.js" as Layout

// Renders a tray icon:
// - Freedesktop "-symbolic" icons and flat monochrome PNGs (detected by an
//   offscreen pixel probe, e.g. black Bitwarden glyphs on a dark card) are
//   re-inked through their alpha mask to `foreground`.
// - Colored icons keep their colors, or desaturate at rest and smoothly regain
//   color on hover when `monochrome` is enabled.
Item {
  id: root
  required property var icon
  property color foreground: "white"
  property bool monochrome: false
  property bool hovered: false
  // User-configured itemOverrides may supply file:// icons; untrusted D-Bus
  // app icons are restricted to Quickshell's in-process image:// providers.
  property bool allowFileSource: false

  readonly property string resolvedSource: {
    var s = String(icon || "")
    if (allowFileSource && s.indexOf("file://") === 0) return s
    return Layout.safeAppIconSource(s)
  }
  readonly property bool symbolic: resolvedSource.split("?")[0].endsWith("-symbolic")
  property bool autoMono: false
  readonly property bool reinked: symbolic || autoMono
  readonly property bool desaturated: monochrome && !reinked

  Image {
    id: image
    anchors.fill: parent
    fillMode: Image.PreserveAspectFit
    // Decode at physical pixels: IconImage uses the logical size, which
    // leaves PNG icons upscaled and blurry on HiDPI displays.
    sourceSize.width: Math.max(1, Math.round(Math.min(width, height) * Screen.devicePixelRatio))
    sourceSize.height: Math.max(1, Math.round(Math.min(width, height) * Screen.devicePixelRatio))
    source: root.resolvedSource
    // Kept as a hidden layer whenever a shader effect samples it.
    visible: !root.reinked && !root.desaturated
    layer.enabled: root.reinked || root.desaturated
    onSourceChanged: {
      root.autoMono = false
      iconProbe.schedule()
    }
    onStatusChanged: if (status === Image.Ready) iconProbe.schedule()
  }

  // Paint the foreground through the icon's alpha so both light-filled and
  // dark-filled monochrome icons stay readable on any theme.
  Rectangle {
    anchors.fill: image
    color: root.foreground
    visible: root.reinked
    layer.enabled: root.reinked
    layer.effect: MultiEffect {
      maskEnabled: true
      maskSource: image
      maskThresholdMin: 0.5
      maskSpreadAtMin: 1.0
    }
  }

  // Optional monochrome-at-rest mode: desaturate colored icons until hovered.
  MultiEffect {
    anchors.fill: image
    source: image
    visible: root.desaturated
    saturation: root.hovered ? 0 : -1
    brightness: root.hovered ? 0 : -0.05
    Behavior on saturation {
      NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
    }
    Behavior on brightness {
      NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
    }
  }

  // Offscreen pixel probe to detect non-symbolic flat monochrome PNGs while
  // leaving colored icons and two-tone tiles (e.g. black-on-white) untouched.
  Canvas {
    id: iconProbe
    width: 16
    height: 16
    opacity: 0
    enabled: false
    renderTarget: Canvas.Image
    renderStrategy: Canvas.Immediate
    property string probed: ""

    function schedule() {
      if (root.symbolic) {
        if (probed) unloadImage(probed)
        probed = ""
        root.autoMono = false
        return
      }
      var src = String(image.source || "")
      if (!src) {
        if (probed) unloadImage(probed)
        probed = ""
        root.autoMono = false
        return
      }
      if (!available || src === probed) return
      if (probed) unloadImage(probed)
      probed = src
      if (isImageLoaded(src)) requestPaint()
      else loadImage(src)
    }

    onAvailableChanged: schedule()
    onImageLoaded: if (probed && isImageLoaded(probed)) requestPaint()
    Component.onDestruction: if (probed) unloadImage(probed)
    onPaint: {
      var src = probed
      if (!src || !isImageLoaded(src)) return
      var ctx = getContext("2d")
      if (!ctx) return
      try {
        ctx.clearRect(0, 0, width, height)
        ctx.drawImage(src, 0, 0, width, height)
        var d = ctx.getImageData(0, 0, width, height).data
        var opaque = 0
        var grey = 0
        var dark = 0
        var light = 0
        for (var i = 0; i < d.length; i += 4) {
          if (d[i + 3] < 96) continue
          opaque++
          var mx = Math.max(d[i], d[i + 1], d[i + 2])
          var mn = Math.min(d[i], d[i + 1], d[i + 2])
          if (mx - mn <= 24) grey++
          var lum = (d[i] + d[i + 1] + d[i + 2]) / 3
          if (lum < 100) dark++
          else if (lum > 155) light++
        }
        var flat = opaque > 0 && (dark / opaque >= 0.95 || light / opaque >= 0.95)
        root.autoMono = opaque > 0 && grey / opaque >= 0.97 && flat
      } catch (e) {
        root.autoMono = false
      }
    }
  }
}
