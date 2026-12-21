import Quickshell
import QtQuick
import QtQuick.Window
import QtTest
import qs.Commons
// Row hover is derived from the real pointer (rowMouse.containsMouse), never
// from a remembered index. Real pointer events (QtTest's TestEvent) on the
// real Clipboard.qml: open, hover, leave, pin, unpin, delete, search,
// scroll, reopen; keyboard Down still lights its row.
ShellRoot {
  id: shell
  property var clip: null
  property int fails: 0
  property int checks: 0
  property var stepQueue: []
  Window { id: win; width: 462; height: 700; visible: true; color: "black" }
  TestEvent { id: ev }
  function find(item, pred, out) {
    if (!item) return
    if (pred(item) && out.indexOf(item) < 0) out.push(item)
    var kids = item.children || []
    for (var i = 0; i < kids.length; i++) find(kids[i], pred, out)
    if (item.contentItem && item.contentItem !== item) find(item.contentItem, pred, out)
  }
  function rows() { var o = []; find(win.contentItem, function(i) { return i.objectName === "clipRow" && i.visible }, o); return o }
  function row(t) { var r = rows(); for (var i = 0; i < r.length; i++) if (r[i].previewText === t) return r[i]; return null }
  function litRows() { return rows().filter(function(r) { return r.lit }).map(function(r) { return r.previewText }) }
  function underPointer() { return rows().filter(function(r) { var p = r.mapFromItem(win.contentItem, ptr.x, ptr.y); return p.x >= 0 && p.y >= 0 && p.x < r.width && p.y < r.height }).map(function(r) { return r.previewText }) }
  function pass(m) { checks++; console.log("HOVERSTATE PASS " + m) }
  function fail(m) { checks++; fails++; console.log("HOVERSTATE FAIL " + m) }
  function ok(c, m) { if (c) pass(m); else fail(m) }
  property point ptr: Qt.point(0, 0)
  function centre(it) { var p = it.mapToItem(win.contentItem, it.width / 2, it.height / 2); return Qt.point(p.x, p.y) }
  function move(p) { ptr = p; ev.mouseMove(win.contentItem, p.x, p.y, -1, Qt.NoButton, Qt.NoModifier) }
  function click(p) { move(p); ev.mouseClick(win.contentItem, p.x, p.y, Qt.LeftButton, Qt.NoModifier, -1) }
  // Hover a row (two moves: the popup ignores a pointer that has not moved),
  // wait for its buttons to show, then click one.
  function hover(t) { var r = row(t); var c = centre(r); move(Qt.point(c.x - 2, c.y)); move(c) }
  function press(t, tip, then) {
    hover(t)
    later(300, function() {
      var b = action(row(t), tip); ok(!!b, "'" + tip + "' button shown on " + t)
      if (!b) { later(800, then); return }
      click(centre(b))
      // Flicker check: what is painted right after the click and on every
      // frame while the list settles (fill still fading, border, stale hover).
      var bad = stalePainted()
      ok(bad.length === 0, tip + " on " + t + ": nothing stale painted right after the click (" + bad + ")")
      sampleFrames(tip + " on " + t, 20, then)
    })
  }
  // Rows drawn highlighted (fill not fully transparent, cursor border, or
  // stale hover action buttons / highlighted pin button) that the pointer
  // is not over.
  function stalePainted() {
    var under = underPointer(), out = []
    rows().forEach(function(r) {
      if (under.indexOf(r.previewText) >= 0) return
      var f = []; find(r, function(i) { return i.objectName === "clipRowFill" }, f)
      var a = f.length ? f[0].color.a : 0
      var acts = []; find(r, function(i) { return i.objectName === "clipAction" && i.visible && i.parent && i.parent.visible }, acts)
      var hotAct = acts.some(function(b) { return b.color && b.color.a > 0.001 })
      if (a > 0.001 || r.hasCursor || r.showActions || acts.length > 0 || hotAct)
        out.push(r.previewText + " a=" + a.toFixed(3) + " border=" + r.hasCursor + " actions=" + acts.length + " hotAct=" + hotAct)
    })
    return out
  }
  function sampleFrames(label, n, then) {
    var seen = [], left = n
    function tick() {
      var b = stalePainted(); if (b.length) seen.push(b.join("/"))
      if (--left > 0) later(16, tick)
      else { ok(seen.length === 0, label + ": no stale highlight in any of " + n + " frames after it (" + seen.slice(0, 3) + ")"); later(500, then) }
    }
    later(16, tick)
  }
  function action(r, tip) { var a = []; find(r, function(i) { return i.objectName === "clipAction" && i.visible && i.tooltipText === tip }, a); return a[0] }
  // The invariant after every change: lit rows are exactly the pointer's row
  // (or none), never a row the pointer is not over.
  function onlyUnder(label) {
    var lit = litRows(), under = underPointer()
    ok(lit.length <= 1 && lit.every(function(t) { return under.indexOf(t) >= 0 }), label + ": lit=[" + lit + "] under pointer=[" + under + "]")
  }
  function none(label) { var l = litRows(); ok(l.length === 0, label + ": no row lit (lit=[" + l + "])") }
  Component.onCompleted: {
    var c = Qt.createComponent("clip/Clipboard.qml")
    if (c.status !== Component.Ready) { console.log("HOVERSTATE ERR " + c.errorString()); Qt.quit(); return }
    clip = c.createObject(win.contentItem, {})
    clip.open("{}")
    later(2500, s1)
  }
  Timer { id: tNext; onTriggered: { var f = shell.stepQueue.shift(); f() } }
  function later(ms, f) { stepQueue.push(f); tNext.interval = ms; tNext.start() }
  function setHistory(n, pinned) {
    var now = Date.now(), h = []
    for (var i = 1; i <= n; i++) h.push({ type: "text", text: "item " + i, at: now - i * 1000, pinned: i <= pinned })
    clip.history = h; clip.rebuildDisplay(false)
  }
  property point outside: Qt.point(5, 695)
  function s1() {
    setHistory(6, 1)
    move(outside)
    later(300, function() {
      none("1 open, pointer outside the list")
      hover("item 3")
      later(150, s2)
    })
  }
  function s2() {
    ok(litRows().join() === "item 3", "2 pointer on item 3 lights only item 3 (lit=[" + litRows() + "])")
    hover("item 4")
    ok(litRows().join() === "item 4", "2b moving to item 4 moves the hover (lit=[" + litRows() + "])")
    move(outside)
    later(150, function() { none("3 pointer left the list"); s4() })
  }
  // 4: pin the only history row: the History part goes away, pointer ends on empty space.
  function s4() {
    setHistory(2, 1)
    later(300, function() {
      press("item 2", "Pin", function() {
        ok(clip.history.every(function(e) { return e.pinned }), "4 item 2 pinned")
        ok(underPointer().length === 0, "4 pointer now over empty space")
        none("4 after pin, pointer on empty space")
        s5()
      })
    })
  }
  // 5: pin a middle row: it moves away, another row slides under the pointer.
  function s5() {
    setHistory(6, 1)
    later(300, function() {
      press("item 4", "Pin", function() {
        ok(row("item 4") && row("item 4").pinned, "5 item 4 pinned")
        ok(!row("item 4").lit, "5 moved-away item 4 not lit")
        onlyUnder("5 after pin")
        move(Qt.point(ptr.x + 3, ptr.y + 1))
        later(150, function() { onlyUnder("5b pointer nudged"); ok(litRows().length === 1, "5b row under the pointer lit after a move"); s6() })
      })
    })
  }
  // 6: unpin
  function s6() {
    press("item 4", "Unpin", function() { ok(!row("item 4").pinned, "6 item 4 unpinned"); onlyUnder("6 after unpin"); s7() })
  }
  // 7: delete (click twice: arm, confirm) on the last row.
  function s7() {
    press("item 6", "Delete", function() {
      var b2 = action(row("item 6"), "Click again to delete"); ok(!!b2, "7 delete armed"); if (b2) click(centre(b2))
      later(800, function() { ok(!row("item 6"), "7 item 6 deleted"); onlyUnder("7 after delete"); s8() })
    })
  }
  // 8: search narrows the list under a resting pointer.
  function s8() {
    hover("item 2")
    later(150, function() {
      clip.setFilter("item 5")
      later(500, function() {
        var l = litRows()
        ok(l.length === 1 && l[0] === "item 5", "8 typing lights the top match for Enter (keyboard): lit=[" + l + "]")
        clip.setFilter("")
        later(500, function() { onlyUnder("8b search cleared"); s9() })
      })
    })
  }
  // 9: scroll under a resting pointer.
  function s9() {
    setHistory(30, 1)
    later(400, function() {
      hover("item 3")
      later(150, function() {
        ok(litRows().join() === "item 3", "9 item 3 hovered before scroll")
        var lists = []; find(win.contentItem, function(i) { return i.objectName === "resultList" }, lists)
        lists[0].contentY += clip.rowHeight * 4
        later(400, function() { ok(!row("item 3") || !row("item 3").lit, "9 scrolled-away item 3 not lit"); onlyUnder("9 after scroll"); s10() })
      })
    })
  }
  // 10: keyboard Down lights a row even with the pointer outside; reopen clears.
  function s10() {
    move(outside)
    later(150, function() {
      none("10 pointer left after scroll")
      var e = { key: Qt.Key_Down, modifiers: 0, accepted: false, text: "" }; clip.handleSearchKey(e)
      ok(litRows().length === 1, "10 Down lights one row (keyboard cursor): [" + litRows() + "]")
      clip.close()
      later(300, function() {
        clip.open("{}")
        later(500, function() { none("11 reopened, pointer outside"); finish() })
      })
    })
  }
  function finish() { console.log("HOVERSTATE RESULT " + (checks - fails) + "/" + checks + (fails ? " FAILED" : " ok")); Qt.quit() }
}
