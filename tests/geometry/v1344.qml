import Quickshell
import QtQuick
import QtQuick.Window
import QtTest
import qs.Commons
// 1.34.4 on the real Clipboard.qml: hover tips approved by Timon (1 Dec):
// search button "Search", footer Incognito switch "Turn Incognito On" /
// "Turn Incognito Off". Real pointer events (QtTest's TestEvent):
// - each tip opens only after the stock 400 ms delay, nothing moves
// - Clear history and the history row bodies still get no tip
// - the existing Settings tip still opens, the queue tip is unchanged
ShellRoot {
  id: shell
  property var clip: null
  property int fails: 0
  property int checks: 0
  property var before: null

  Window { id: win; width: 462; height: 700; visible: true; color: "black" }
  TestEvent { id: ev }

  // Walks children and data, so ToolTips (Popups, not Items) are found too.
  function find(obj, pred, out) {
    if (!obj || out.seen.indexOf(obj) >= 0) return
    out.seen.push(obj)
    if (pred(obj)) out.push(obj)
    var lists = [obj.children || [], obj.data || [], obj.contentItem && obj.contentItem !== obj ? [obj.contentItem] : []]
    for (var l = 0; l < lists.length; l++) for (var i = 0; i < lists[l].length; i++) find(lists[l][i], pred, out)
  }
  function all(pred) { var o = []; o.seen = []; find(win.contentItem, pred, o); return o }
  function byName(n) { return all(function(i) { return i.objectName === n })[0] }
  function textItem(t) { return all(function(i) { return i.text === t && i.font !== undefined && i.visible && i.delay === undefined })[0] }
  function textStarting(t) { return all(function(i) { return typeof i.text === "string" && i.text.indexOf(t) >= 0 && i.font !== undefined && i.visible && i.delay === undefined })[0] }
  function tips() { return all(function(i) { return i.delay !== undefined && i.opened !== undefined && typeof i.text === "string" }) }
  function openTips() { return tips().filter(function(t) { return t.opened }).map(function(t) { return t.text }) }
  function pass(m) { checks++; console.log("V1344 PASS " + m) }
  function fail(m) { checks++; fails++; console.log("V1344 FAIL " + m) }
  function ok(c, m) { if (c) pass(m); else fail(m) }
  function box(it) { var p = it.mapToItem(win.contentItem, 0, 0); return { x: p.x, y: p.y, w: it.width, h: it.height } }
  function same(a, b) { return Math.abs(a.x - b.x) < 0.01 && Math.abs(a.y - b.y) < 0.01 && Math.abs(a.w - b.w) < 0.01 && Math.abs(a.h - b.h) < 0.01 }
  function fmt(b) { return b.x.toFixed(1) + "," + b.y.toFixed(1) + " " + b.w.toFixed(1) + "x" + b.h.toFixed(1) }
  function centre(it) { var b = box(it); return Qt.point(b.x + b.w / 2, b.y + b.h / 2) }
  function move(p) { ev.mouseMove(win.contentItem, p.x, p.y, -1, Qt.NoButton, Qt.NoModifier) }
  // A real pointer is over the target before it presses; TestEvent's click
  // alone presses without a move, which leaves hover state stale.
  function click(p) { move(p); ev.mouseClick(win.contentItem, p.x, p.y, Qt.LeftButton, Qt.NoModifier, -1) }
  function away() { move(Qt.point(win.width / 2, 120)) }  // empty strip below the header, no row there

  function snapshot() {
    return {
      header: box(byName("clipHeader")), hero: box(byName("clipHero")), search: box(byName("searchButton")),
      incognito: box(byName("clipIncognitoTip").parent), gear: box(textItem("󰒓").parent),
      clear: box(textStarting("Clear history (").parent), popup: { x: 0, y: 0, w: clip.width, h: clip.height }
    }
  }
  function compareSnap(a, b, label) {
    var moved = []
    for (var k in a) if (!same(a[k], b[k])) moved.push(k + " " + fmt(a[k]) + " -> " + fmt(b[k]))
    ok(moved.length === 0, label + ": header, search button, footer buttons and popup size unchanged" + (moved.length ? " MOVED " + moved.join("; ") : ""))
  }

  Component.onCompleted: {
    var c = Qt.createComponent("clip/Clipboard.qml")
    if (c.status !== Component.Ready) { console.log("V1344 ERR " + c.errorString()); Qt.quit(); return }
    clip = c.createObject(win.contentItem, {})
    var bg = Quickshell.env("HARNESS_BG") || "#1e1e2e", fg = Quickshell.env("HARNESS_FG") || "#cdd6f4", ac = Quickshell.env("HARNESS_ACCENT") || "#89b4fa"
    clip.background = bg; clip.foreground = fg; clip.accent = ac; clip.border = ac; clip.scrim = "transparent"
    clip.open("{}")
    t1.start()
  }
  Timer { id: t1; interval: 2500; onTriggered: shell.step1() }
  Component { id: oneShot; Timer { property var fn; running: true; onTriggered: { fn(); destroy() } } }
  function later(ms, f) { oneShot.createObject(shell, { interval: ms, fn: f }) }

  // Hover an item: no tip at 200 ms, then exactly `want` (or none) at 700 ms.
  function hoverCheck(item, want, label, then) {
    move(centre(item))
    later(200, function() {
      var early = openTips()
      if (want !== "") ok(early.length === 0, label + ": nothing yet at 200 ms (" + JSON.stringify(early) + ")")
      later(500, function() {
        var o = openTips()
        if (want === "") ok(o.length === 0, label + ": no tip at 700 ms (" + JSON.stringify(o) + ")")
        else ok(o.length === 1 && o[0] === want, label + ": tip '" + want + "' open at 700 ms (" + JSON.stringify(o) + ")")
        away()
        later(300, then)
      })
    })
  }

  function step1() {
    var now = Date.now(), h = []
    for (var i = 1; i <= 6; i++) h.push({ type: "text", text: "history item " + i, at: now - i * 1000 })
    h[0].pinned = true
    clip.history = h
    clip.privateMode = false
    clip.rebuildDisplay(false)
    away()
    later(400, step2)
  }
  function step2() {
    var st = byName("clipSearchTip"), it = byName("clipIncognitoTip")
    ok(!!st && st.delay === 400 && st.text === "Search", "search tip exists, stock delay 400, text 'Search'")
    ok(!!it && it.delay === 400, "incognito switch tip exists, stock delay 400")
    ok(st && st.parent === byName("searchButton"), "search tip sits on the search button")
    var q = tips().filter(function(t) { return t.text === "Stop the paste queue" })
    ok(q.length === 1, "queue tip 'Stop the paste queue' still there")
    ok(openTips().length === 0, "no tip open at rest")
    var clearTips = tips().filter(function(t) { return t.parent === textStarting("Clear history (").parent })
    ok(clearTips.length === 0, "footer Clear history has no tip object")
    before = snapshot()
    hoverCheck(byName("searchButton"), "Search", "search button", step3)
  }
  function step3() {
    compareSnap(before, snapshot(), "after search hover")
    hoverCheck(byName("clipIncognitoTip").parent, "Turn Incognito On", "incognito switch (off)", step4)
  }
  function step4() {
    var sw = byName("clipIncognitoTip").parent
    click(centre(sw))
    ok(clip.privateMode, "clicking the switch turns incognito on")
    away()
    later(300, function() { hoverCheck(byName("clipIncognitoTip").parent, "Turn Incognito Off", "incognito switch (on)", step5) })
  }
  function step5() {
    click(centre(byName("clipIncognitoTip").parent))
    ok(!clip.privateMode, "second click turns incognito off")
    away()
    later(300, function() { hoverCheck(textStarting("Clear history (").parent, "", "footer Clear history", step6) })
  }
  function step6() {
    var row = textItem("history item 3")
    ok(!!row, "history row 'history item 3' found")
    if (!row) { step7(); return }
    hoverCheck(row, "", "history row body", step7)
  }
  function step7() {
    hoverCheck(textItem("󰒓").parent, "Settings", "Settings button (existing)", function() {
      compareSnap(before, snapshot(), "after all hovers")
      ok(textItem("Clipboard") && byName("clipVersion"), "version label from 1.34.3 still there")
      finish()
    })
  }
  function finish() {
    console.log("V1344 RESULT " + (checks - fails) + "/" + checks + (fails ? " FAILED" : " ok"))
    Qt.quit()
  }
}
