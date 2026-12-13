.pragma library

// Accent ink (Pocket TV docs/DESIGN.md, shared vectors in test/accent-ink.json): a brand accent
// used as a thin mark keeps at least 3.5:1 against the surface it is drawn on. Below that, HSL
// lightness steps by 1% (darker on light surfaces, lighter on dark ones), each step rounded to
// 8-bit, and the first step that reaches 3.5:1 wins. Same rule as Theme::accentInk and AccentInk.kt.

function channels(c) {
    if (typeof c === "string") {
        var h = c.replace("#", "")
        if (h.length === 8) h = h.substring(2)
        return [parseInt(h.substring(0, 2), 16), parseInt(h.substring(2, 4), 16), parseInt(h.substring(4, 6), 16)]
    }
    // A QML color: r, g, b in 0..1.
    return [Math.round(c.r * 255), Math.round(c.g * 255), Math.round(c.b * 255)]
}

function luminance(rgb) {
    function lin(v) { v /= 255; return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4) }
    return 0.2126 * lin(rgb[0]) + 0.7152 * lin(rgb[1]) + 0.0722 * lin(rgb[2])
}

function contrast(a, b) {
    var la = luminance(a), lb = luminance(b)
    return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05)
}

function hex(rgb) {
    return "#" + rgb.map(function (v) { return ("0" + v.toString(16)).slice(-2) }).join("").toUpperCase()
}

// Qt's qRound for the non-negative values used here.
function round(v) { return v >= 0 ? Math.floor(v + 0.5) : -Math.floor(-v + 0.5) }

function ink(accent, surface) {
    var a = channels(accent), s = channels(surface)
    if (contrast(a, s) >= 3.5)
        return hex(a)
    var direction = luminance(s) > 0.18 ? -1 : 1
    var lightness = (Math.min(a[0], a[1], a[2]) + Math.max(a[0], a[1], a[2])) / 510
    var span = Math.min(lightness, 1 - lightness)
    for (var step = 1; step <= 100; ++step) {
        var l = Math.min(1, Math.max(0, lightness + direction * step / 100))
        var scale = span > 0 ? Math.min(l, 1 - l) / span : 0
        var candidate = a.map(function (c) { return round(255 * l + (c - 255 * lightness) * scale) })
        if (contrast(candidate, s) >= 3.5)
            return hex(candidate)
    }
    return direction < 0 ? "#000000" : "#FFFFFF"
}
