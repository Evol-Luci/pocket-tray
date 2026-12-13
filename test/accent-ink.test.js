// Run: node test/accent-ink.test.js
const fs = require("fs")
const path = require("path")
const assert = require("assert")

const source = fs.readFileSync(path.join(__dirname, "..", "AccentInk.js"), "utf8").replace(/^\.pragma library.*$/m, "")
const A = new Function(source + "; return { ink, contrast, channels }")()
const vectors = JSON.parse(fs.readFileSync(path.join(__dirname, "accent-ink.json"), "utf8"))
for (const v of vectors) {
    const got = A.ink(v.accent, v.surface)
    assert.strictEqual(got, v.expected.toUpperCase(), `${v.accent} on ${v.surface}`)
    assert.ok(A.contrast(A.channels(got), A.channels(v.surface)) >= v.expectedMinContrast || got === "#000000" || got === "#FFFFFF")
}
// QML colors (0..1 channels) work too.
assert.strictEqual(A.ink({ r: 90 / 255, g: 200 / 255, b: 250 / 255 }, { r: 239 / 255, g: 241 / 255, b: 245 / 255 }), "#0685BF")
console.log(`accent ink: ${vectors.length} shared vectors pass`)
