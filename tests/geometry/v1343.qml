import Quickshell
import QtQuick
import QtQuick.Window
import QtTest
import qs.Commons
// 1.34.3 on the real Clipboard.qml: the version next to the heading
// (panel rule 15, copied from Auto Brightness 2.17.0). Real pointer events
// (QtTest's TestEvent) on the offscreen window:
// - v + manifest.json version, dim colour, bodySmall, opacity 0 at rest
// - hovering the top row (title, status line, search button, incognito
//   badge) fades it in; header items and the popup size do not move
// - it sits just after the title (8 px) and is centred on the title
// - it stays up for the 120 ms hide delay, then fades out
// - the hover does not eat the search button or incognito badge
// - hidden while the search field replaces the title
ShellRoot {
  id: shell
  property var clip: null
  property int fails: 0
  property int checks: 0
  property var before: null
  property real fadeMid: -1
  property var stepQueue: []
  readonly property string manifestVersion: Quickshell.env("HARNESS_MANIFEST_VERSION") || ""

  Window { id: win; width: 462; height: 700; visible: true; color: "black" }
  TestEvent { id: ev }

  function find(item, pred, out) {
    if (!item) return
    if (pred(item) && out.indexOf(item) < 0) out.push(item)
    var kids = item.children || []
    for (var i = 0; i < kids.length; i++) find(kids[i], pred, out)
  }
  function byName(name) { var o = []; find(win.contentItem, function(i) { return i.objectName === name }, o); return o[0] }
  function textItem(t) { var o = []; find(win.contentItem, function(i) { return i.text === t && i.font !== undefined && i.visible }, o); return o[0] }
  function pass(m) { checks++; console.log("V1343 PASS " + m) }
  function fail(m) { checks++; fails++; console.log("V1343 FAIL " + m) }
  function ok(c, m) { if (c) pass(m); else fail(m) }
  function box(it) { var p = it.mapToItem(win.contentItem, 0, 0); return { x: p.x, y: p.y, w: it.width, h: it.height } }
  function same(a, b) { return Math.abs(a.x - b.x) < 0.01 && Math.abs(a.y - b.y) < 0.01 && Math.abs(a.w - b.w) < 0.01 && Math.abs(a.h - b.h) < 0.01 }
  function fmt(b) { return b.x.toFixed(1) + "," + b.y.toFixed(1) + " " + b.w.toFixed(1) + "x" + b.h.toFixed(1) }
  function centre(it) { var b = box(it); return Qt.point(b.x + b.w / 2, b.y + b.h / 2) }
  function move(p) { ev.mouseMove(win.contentItem, p.x, p.y, -1, Qt.NoButton, Qt.NoModifier) }
  function click(p) { ev.mouseClick(win.contentItem, p.x, p.y, Qt.LeftButton, Qt.NoModifier, -1) }

  function snapshot() {
    var s = {}
    s.hero = box(byName("clipHero"))
    s.header = box(byName("clipHeader"))
    s.title = box(textItem("Clipboard"))
    s.meta = box(textItem(clip.heroMeta.toUpperCase()))
    s.search = box(byName("searchButton"))
    s.icon = box(byName("clipHeroIcon"))
    s.popup = { x: 0, y: 0, w: clip.width, h: clip.height }
    return s
  }
  function compareSnap(a, b, label) {
    var keys = ["hero", "header", "title", "meta", "search", "icon", "popup"], moved = []
    for (var i = 0; i < keys.length; i++) if (!same(a[keys[i]], b[keys[i]])) moved.push(keys[i] + " " + fmt(a[keys[i]]) + " -> " + fmt(b[keys[i]]))
    ok(moved.length === 0, label + ": title, status line, icon, search button, header and popup size unchanged" + (moved.length ? " MOVED " + moved.join("; ") : ""))
  }

  Component.onCompleted: {
    var c = Qt.createComponent("clip/Clipboard.qml")
    if (c.status !== Component.Ready) { console.log("V1343 ERR " + c.errorString()); Qt.quit(); return }
    clip = c.createObject(win.contentItem, {})
    var bg = Quickshell.env("HARNESS_BG") || "#1e1e2e", fg = Quickshell.env("HARNESS_FG") || "#cdd6f4", ac = Quickshell.env("HARNESS_ACCENT") || "#89b4fa"
    clip.background = bg; clip.foreground = fg; clip.accent = ac; clip.border = ac; clip.scrim = "transparent"
    clip.open("{}")
    t1.start()
  }
  Timer { id: t1; interval: 2500; onTriggered: shell.step1() }
  Timer { id: tNext; onTriggered: { var f = shell.stepQueue.shift(); f() } }
  function later(ms, f) { stepQueue.push(f); tNext.interval = ms; tNext.start() }

  function step1() {
    var now = Date.now(), h = []
    for (var i = 1; i <= 6; i++) h.push({ type: "text", text: "history item " + i, at: now - i * 1000 })
    h[0].pinned = true
    clip.history = h
    clip.rebuildDisplay(false)
    move(Qt.point(win.width / 2, win.height - 20))   // pointer away from the header
    later(400, step2)
  }
  function step2() {
    var v = byName("clipVersion")
    ok(!!v, "version label clipVersion exists")
    if (!v) { finish(); return }
    ok(manifestVersion !== "" && v.text === "v" + manifestVersion, "text '" + v.text + "' is v + manifest.json version '" + manifestVersion + "'")
    ok(clip.pluginVersion === manifestVersion, "pluginVersion " + clip.pluginVersion + " read from manifest.json")
    ok(String(v.color) === String(Qt.darker(clip.foreground, 1.4)), "colour is Qt.darker(foreground, 1.4): " + v.color)
    ok(v.font.pixelSize === Style.font.bodySmall && v.font.family === Style.font.menuFamily, "font bodySmall " + v.font.pixelSize + " / menuFamily " + v.font.family)
    ok(v.opacity === 0 && !clip.topRowHovered, "opacity 0 at rest (" + v.opacity + ")")
    before = snapshot()
    move(centre(textItem("Clipboard")))
    ok(clip.topRowHovered, "pointer on the title: top row hovered")
    later(Math.max(30, Style.duration(140) / 2), function() { fadeMid = v.opacity; later(400, step3) })
  }
  function step3() {
    var v = byName("clipVersion")
    ok(fadeMid > 0 && fadeMid < 1, "fades in, not a jump (opacity " + fadeMid.toFixed(2) + " half way through " + Style.duration(140) + " ms)")
    ok(v.opacity === 1 && v.visible, "opacity 1 while the top row is hovered")
    var after = snapshot()
    compareSnap(before, after, "hover on")
    var t = box(textItem("Clipboard")), vb = box(v)
    var gap = vb.x - (t.x + t.w)
    ok(vb.x >= t.x + t.w, "does not overlap the title (version x=" + vb.x.toFixed(1) + " >= title right=" + (t.x + t.w).toFixed(1) + ")")
    ok(Math.abs(gap - Style.space(8)) < 1.5, "sits " + gap.toFixed(1) + " px after the title (want Style.space(8) = " + Style.space(8) + ")")
    var dc = (vb.y + vb.h / 2) - (t.y + t.h / 2)
    ok(Math.abs(dc) < 1.5, "centred on the title (offset " + dc.toFixed(2) + " px)")
    ok(vb.x + vb.w <= after.search.x - Style.space(8) + 0.5, "ends with breathing room before the search button (" + (vb.x + vb.w).toFixed(1) + " <= " + (after.search.x - Style.space(8)).toFixed(1) + ")")
    ok(vb.y >= after.header.y && vb.y + vb.h <= after.header.y + after.hero.h + after.hero.y - after.header.y + 0.5, "inside the header row")
    console.log("V1343 geometry title " + fmt(t) + " version " + fmt(vb) + " meta " + fmt(after.meta) + " search " + fmt(after.search))
    // Status line and search button are part of the top row too.
    move(centre(textItem(clip.heroMeta.toUpperCase())))
    ok(clip.topRowHovered && v.opacity === 1, "still shown on the status line")
    move(centre(byName("searchButton")))
    ok(clip.topRowHovered, "still hovered on the search button")
    // Leave: the 120 ms delay keeps it, then it fades out.
    move(Qt.point(win.width / 2, win.height - 20))
    ok(!clip.topRowHovered && clip.versionShown, "pointer left: still shown during the 120 ms delay")
    later(60, function() {
      ok(clip.versionShown && v.opacity === 1, "still up 60 ms after leaving")
      later(500, step4)
    })
  }
  function step4() {
    var v = byName("clipVersion")
    ok(!clip.versionShown && v.opacity === 0, "faded out after the delay (opacity " + v.opacity + ")")
    compareSnap(before, snapshot(), "hover off")
    // The hover does not eat clicks: hover the row, then click the search button.
    move(centre(textItem("Clipboard")))
    var sb = centre(byName("searchButton"))
    move(sb)
    click(sb)
    ok(clip.searchExpanded && clip.searchShown, "search button click still opens search while the row is hovered")
    later(300, step5)
  }
  function step5() {
    var v = byName("clipVersion")
    ok(clip.topRowHovered, "pointer still on the header while searching")
    ok(!v.visible, "version hidden while the search field replaces the title (visible=" + v.visible + ")")
    ok(!textItem("Clipboard"), "title gone while searching")
    clip.searchExpanded = false
    clip.setFilter("")
    // Incognito: badge in the top row, its tooltip hover still works.
    clip.privateMode = true
    move(Qt.point(win.width / 2, win.height - 20))
    later(400, step6)
  }
  function step6() {
    var v = byName("clipVersion")
    var badge = textItem("󰗹 Incognito")
    ok(!!badge, "incognito badge shown")
    if (badge) {
      var b2 = Qt.point(centre(badge).x, centre(badge).y)
      move(b2)
      var mas = []; find(badge.parent, function(i) { return i.containsMouse !== undefined && i.hoverEnabled === true }, mas)
      ok(clip.topRowHovered, "hovering the incognito badge counts as the top row")
      ok(mas.length > 0 && mas[0].containsMouse, "badge's own hover (tooltip) still sees the pointer")
    }
    later(400, function() {
      ok(v.visible && v.opacity === 1, "shown in incognito too")
      var t = box(textItem("Clipboard")), vb = box(v)
      ok(vb.x >= t.x + t.w, "incognito: does not overlap the title")
      ok(Math.abs(vb.x - (t.x + t.w) - Style.space(8)) < 1.5, "incognito icon: still 8 px after the title")
      ok(badge && vb.x + vb.w <= box(badge).x - Style.space(8) + 0.5, "ends with breathing room before the incognito badge")
      finish()
    })
  }
  function finish() {
    console.log("V1343 RESULT " + (checks - fails) + "/" + checks + (fails ? " FAILED" : " ok"))
    Qt.quit()
  }
}
