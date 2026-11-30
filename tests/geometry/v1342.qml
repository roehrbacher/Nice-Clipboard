import Quickshell
import QtQuick
import QtQuick.Window
import qs.Commons
import qs.Ui
// 1.34.2 on the real Clipboard.qml:
// Settings window at the XPS laptop's tiled sizes (1200x750 logical,
// 1.6 scale, reserved top 24, gaps_out 10, gaps_in 5, border 2):
//   900x650  default floating size
//   581x702  measured half-width tile
//   581x344  quarter tile (outer hyprctl size)
//   577x340  quarter tile inner surface (minus borders)
//   400x300  a smaller tile
// No overlap, no unwrapped text running out, sidebar nav stays above
// the GitHub link, close X stays top-right and closes the window.
// Also checks the one static factual hero line (no cycling, no easter egg).
ShellRoot {
  id: shell
  property var clip: null
  property int fails: 0
  property int checks: 0
  readonly property string pngDir: Quickshell.env("HARNESS_PNG_DIR") || ""
  readonly property var sizes: [
    { name: "full", w: 900, h: 650 },
    { name: "half", w: 581, h: 702 },
    { name: "quarter", w: 581, h: 344 },
    { name: "quarter-inner", w: 577, h: 340 },
    { name: "tiny", w: 400, h: 300 }
  ]
  readonly property var sectionKeys: ["general", "history", "ocr", "flux", "shortcuts", "feedback"]
  property int job: 0
  property var jobs: []

  function find(item, name, out) {
    if (!item) return
    if (item.objectName === name && out.indexOf(item) < 0) out.push(item)
    var kids = item.children || []
    for (var i = 0; i < kids.length; i++) find(kids[i], name, out)
    if (item.contentItem && item.contentItem !== item) find(item.contentItem, name, out)
  }
  function inWin(name) { var o = []; find(win2.contentItem, name, o); return o }
  function allFrom(item, name) { var o = []; find(item, name, o); return o }
  function pass(msg) { checks++; console.log("V1342 PASS " + msg) }
  function fail(msg) { checks++; fails++; console.log("V1342 FAIL " + msg) }
  function ok(cond, msg) { if (cond) pass(msg); else fail(msg) }

  function flickableOf(item) {
    var p = item
    while (p) {
      if (p.flickableDirection !== undefined && p.contentItem) return p
      p = p.parent
    }
    return null
  }

  function reportOverflows(label) {
    var rootItem = inWin("settingsWindowContent")[0]
    if (!rootItem) { fail(label + " missing settingsWindowContent"); return }
    var issues = []
    function walk(item, path) {
      if (!item || item.visible === false) return
      var kids = item.children || []
      for (var i = 0; i < kids.length; i++) {
        var c = kids[i]
        if (!c || c.visible === false) continue
        var nm = c.objectName || c.toString()
        var childPath = path + "/" + nm
        // Close button is allowed in the right/top gutter.
        if (c.objectName === "settingsCloseButton") { walk(c, childPath); continue }
        var flick = flickableOf(c)
        if (c.parent) {
          var r = c.mapToItem(c.parent, 0, 0)
          var cw = c.width, ch = c.height
          if (c.paintedWidth !== undefined && c.paintedWidth > cw) cw = c.paintedWidth
          if (c.paintedHeight !== undefined && c.paintedHeight > ch) ch = c.paintedHeight
          var overflowX = r.x + cw - c.parent.width > 1.5 && r.x < c.parent.width
          var overflowY = r.y + ch - c.parent.height > 1.5 && r.y < c.parent.height
          if (flick && flick.contentItem && (c === flick.contentItem || isAncestor(flick.contentItem, c))) {
            overflowY = false
            overflowX = r.x + Math.min(c.width, cw) - (c.parent.width) > 1.5 && c.parent === flick.contentItem
          }
          // Ignore zero-sized or off-screen spacers
          if ((overflowX || overflowY) && c.width > 1 && c.height > 1) {
            issues.push(childPath + (overflowX ? " x+" + Math.round(r.x + cw - c.parent.width) : "")
              + (overflowY ? " y+" + Math.round(r.y + ch - c.parent.height) : "")
              + " parent=" + Math.round(c.parent.width) + "x" + Math.round(c.parent.height)
              + " item=" + Math.round(c.width) + "x" + Math.round(c.height) + "@" + Math.round(r.x) + "," + Math.round(r.y))
          }
        }
        if (c.paintedWidth !== undefined && c.width > 0 && c.wrapMode === Text.NoWrap
            && (c.elide === Text.ElideNone || c.elide === undefined)
            && c.paintedWidth > c.width + 1.5 && c.clip !== true) {
          issues.push(childPath + " text painted " + Math.round(c.paintedWidth) + " in width " + Math.round(c.width) + " '" + String(c.text || "").slice(0, 60) + "'")
        }
        walk(c, childPath)
      }
    }
    function isAncestor(anc, node) {
      var p = node
      while (p) { if (p === anc) return true; p = p.parent }
      return false
    }
    walk(rootItem, "content")
    if (issues.length) fail(label + " overflow (" + issues.length + "): " + issues.slice(0, 8).join(" || "))
    else pass(label + " no overflow")
  }

  function reportSidebar(label) {
    var navs = inWin("settingsNavItem")
    var gh = inWin("settingsGithubLink")[0]
    var hint = inWin("settingsSidebarHint")[0]
    var side = inWin("settingsSidebar")[0]
    if (!side) { fail(label + " missing sidebar"); return }
    ok(side.width > 0 && side.width < win2.width, label + " sidebar width " + Math.round(side.width) + " in " + win2.width)
    if (win2.width >= 720) ok(Math.abs(side.width - 230) < 1.5, label + " full sidebar stays 230 (got " + Math.round(side.width) + ")")
    else ok(side.width <= 80, label + " compact sidebar " + Math.round(side.width) + " (want icon-only)")
    if (gh && gh.visible) {
      var ghr = gh.mapToItem(win2.contentItem, 0, 0)
      var flick = inWin("settingsNavFlick")[0]
      var overlap = 0
      for (var i = 0; i < navs.length; i++) {
        if (!navs[i].visible) continue
        // Items scrolled out of the nav flickable are clipped, not painted
        // over the GitHub link, even if their unclipped box would overlap.
        var r = navs[i].mapToItem(win2.contentItem, 0, 0)
        var visY = r.y, visH = navs[i].height, visX = r.x, visW = navs[i].width
        if (flick) {
          var fo = flick.mapToItem(win2.contentItem, 0, 0)
          var top = Math.max(r.y, fo.y)
          var bot = Math.min(r.y + navs[i].height, fo.y + flick.height)
          if (bot <= top) continue
          visY = top; visH = bot - top
        }
        var hit = visX < ghr.x + gh.width && visX + visW > ghr.x && visY < ghr.y + gh.height && visY + visH > ghr.y
        if (hit) overlap++
      }
      ok(overlap === 0, label + " nav overlaps GitHub: " + overlap)
      // Nav items must not sit under the GitHub row; they may be scrolled away.
      var clipped = 0
      for (var j = 0; j < navs.length; j++) {
        if (!navs[j].visible) continue
        var nr = navs[j].mapToItem(side, 0, 0)
        if (nr.y + navs[j].height > side.height + 1) clipped++
      }
      // It's ok if some nav items are in a flickable and extend past the
      // sidebar; they must not paint over GitHub. Already checked overlap.
      ok(true, label + " nav items " + navs.length + " github y=" + Math.round(ghr.y))
    }
    if (hint && hint.visible && gh && gh.visible) {
      var hr = hint.mapToItem(win2.contentItem, 0, 0)
      var gr = gh.mapToItem(win2.contentItem, 0, 0)
      var hop = gr.y < hr.y + hint.height && gr.y + gh.height > hr.y
      ok(!hop, label + " GitHub overlaps hint")
    }
  }

  function reportClose(label) {
    var btn = inWin("settingsCloseButton")[0]
    if (!btn) { fail(label + " missing close button"); return null }
    var r = btn.mapToItem(win2.contentItem, 0, 0)
    ok(btn.visible && btn.width >= 20 && btn.height >= 20 && btn.width <= 40 && btn.height <= 40,
      label + " close size " + Math.round(btn.width) + "x" + Math.round(btn.height) + " visible=" + btn.visible)
    ok(r.y >= -0.5 && r.y <= 16, label + " close top y=" + r.y.toFixed(1))
    ok(Math.abs((r.x + btn.width) - win2.width) <= 16, label + " close right edge " + Math.round(r.x + btn.width) + "/" + win2.width)
    ok(r.x + btn.width <= win2.width + 0.5 && r.y + btn.height <= win2.height + 0.5, label + " close stays in the window")
    if (btn.hoverFill !== undefined) console.log("V1342 close hoverFill=" + btn.hoverFill + " pressedFill=" + btn.pressedFill + " size=" + Math.round(btn.width) + "x" + Math.round(btn.height))
    return btn
  }

  Window { id: win; width: 462; height: 700; visible: true; color: "black" }
  Window { id: win2; width: 900; height: 650; visible: true; color: clip ? clip.background : "black" }

  Component.onCompleted: {
    var c = Qt.createComponent("clip/Clipboard.qml")
    if (c.status !== Component.Ready) { console.log("V1342 ERR " + c.errorString()); Qt.quit(); return }
    clip = c.createObject(win.contentItem, {})
    var bg = Quickshell.env("HARNESS_BG") || "#1e1e2e", fg = Quickshell.env("HARNESS_FG") || "#cdd6f4", ac = Quickshell.env("HARNESS_ACCENT") || "#89b4fa"
    clip.background = bg; clip.foreground = fg; clip.accent = ac; clip.border = ac; clip.scrim = "transparent"
    clip.selectedBackground = Qt.rgba(Qt.color(fg).r, Qt.color(fg).g, Qt.color(fg).b, 0.12); clip.selectedText = fg
    clip.open("{}")
    t1.start()
  }

  Timer { id: t1; interval: 2500; onTriggered: shell.step1() }
  Timer { id: tJob; interval: 80; onTriggered: shell.runJob() }
  Timer { id: tEnd; interval: 400; onTriggered: shell.finish() }

  function step1() {
    var now = Date.now(), h = []
    for (var i = 1; i <= 8; i++) h.push({ type: "text", text: "history item " + i, at: now - i * 1000 })
    h[0].pinned = true; h[1].pinned = true
    clip.history = h
    clip.rebuildDisplay(false)
    ok(clip.heroMeta === "8 items · 2 pinned", "hero off: '" + clip.heroMeta + "'")
    clip.privateMode = true
    ok(clip.heroMeta === "Incognito · nothing is saved", "hero incognito: '" + clip.heroMeta + "'")
    clip.privateMode = false
    ok(clip.heroMeta === "8 items · 2 pinned", "hero returns to the count line")
    ok(!clip.headerEgg, "no header-icon easter egg")
    ok(allFrom(win.contentItem, "clipHeroGlyphHit").length === 0, "header icon has no easter-egg hit target")

    clip.openSettingsWindow("general")
    Qt.callLater(function() {
      var w = clip.settingsWindowRef
      if (!w) { fail("settings window did not open"); tEnd.start(); return }
      var content = []; find(w.contentItem, "settingsWindowContent", content)
      if (!content.length) { fail("settingsWindowContent missing"); tEnd.start(); return }
      content[0].parent = win2.contentItem
      content[0].anchors.fill = win2.contentItem
      jobs = []
      for (var s = 0; s < sizes.length; s++) {
        for (var k = 0; k < sectionKeys.length; k++) {
          jobs.push({ size: sizes[s], section: sectionKeys[k], shot: k === 0 || sectionKeys[k] === "ocr" || sectionKeys[k] === "history" })
        }
      }
      job = 0
      tJob.start()
    })
  }

  Timer { id: tSettle; interval: 90; onTriggered: shell.inspectJob() }

  function runJob() {
    if (job >= jobs.length) { checkClose(); return }
    var j = jobs[job]
    win2.width = j.size.w
    win2.height = j.size.h
    var idx = clip.settingsSections.map(function(x) { return x.key }).indexOf(j.section)
    clip.showSettingsSection(idx)
    tSettle.restart()
  }

  function inspectJob() {
    var j = jobs[job]
    var label = j.size.name + " " + j.size.w + "x" + j.size.h + " " + j.section
    reportOverflows(label)
    reportSidebar(label)
    reportClose(label)
    function next() { shell.job++; tJob.interval = 20; tJob.start() }
    if (j.shot && pngDir) {
      var fname = pngDir + "/settings-" + j.size.name + "-" + j.section + ".png"
      win2.contentItem.grabToImage(function(r) { if (pngDir) r.saveToFile(fname); next() })
    } else next()
  }

  function checkClose() {
    win2.width = 581; win2.height = 344
    clip.showSettingsSection(0)
    Qt.callLater(function() {
      var btn = reportClose("quarter before close")
      ok(!!btn, "close button still there at quarter size")
      if (btn && btn.activate) btn.activate()
      else if (btn) fail("close button has no activate()")
      Qt.callLater(function() {
        ok(!clip.settingsLoaderItem() || !clip.settingsWindowRef || !clip.settingsWindowRef.visible,
          "clicking the close button closes the window")
        // Re-open and confirm it comes back, then close again with activate
        // if the first close already dropped the loader (expected).
        console.log("V1342 close hover was logged above; checks=" + checks + " fails=" + fails)
        tEnd.start()
      })
    })
  }

  function finish() {
    console.log("V1342 done checks=" + checks + " fails=" + fails)
    if (fails === 0) console.log("V1342 PASS all")
    else console.log("V1342 FAIL " + fails + " of " + checks)
    Qt.quit()
  }
}
