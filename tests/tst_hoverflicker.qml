// Run: QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software /usr/lib/qt6/bin/qmltestrunner -input tests/tst_hoverflicker.qml
// Regression tests for row hover and action-button flicker across ALL list
// state transitions (pin, unpin, delete, undo, reorder, search/filter, scroll,
// open/close, pointer leaving list, keyboard nav, static action button reuse).
import QtQuick
import QtTest
import "../ClipboardHistory.js" as H

Item {
  id: root
  width: 462; height: 500

  property var history: []
  property string filterText: ""
  property bool opened: true
  property bool cursorActive: true
  property string cursorSource: "none"
  property int selectedIndex: 0
  property int pointerRowIndex: -1
  property bool pointerGatePrimed: false
  property real pointerGateX: 0
  property real pointerGateY: 0
  property bool listSettling: false
  property int armedDeleteIndex: -1
  property var undoStack: []
  property int reselectHistoryIndex: -1
  property int buttonCreations: 0
  property var clipKeyCache: ({})
  property int clipKeyCacheCount: 0

  function clipKeyCached(entry) {
    if (!entry) return ""
    if (entry.type !== "text") return H.clipKeyOf(entry, Qt.md5)
    var t = String(entry.text || "")
    if (!t) return ""
    if (t.length > 65536) return "text:" + Qt.md5(t)
    var slot = "k:" + t
    var cached = root.clipKeyCache[slot]
    if (cached !== undefined) return cached
    if (root.clipKeyCacheCount >= 512) { root.clipKeyCache = ({}); root.clipKeyCacheCount = 0 }
    var k = "text:" + Qt.md5(t)
    root.clipKeyCache[slot] = k
    root.clipKeyCacheCount++
    return k
  }

  Timer { id: listSettleTimer; interval: 150; onTriggered: root.listSettling = false }
  ListModel { id: displayModel }

  function rowKey(r) { return r ? r.entryType + "\n" + r.path + "\n" + r.fullText : "" }

  function disarmPointer() {
    if (listHover.hovered) {
      root.pointerGateX = listHover.point.position.x
      root.pointerGateY = listHover.point.position.y
      root.pointerGatePrimed = true
    } else {
      root.pointerGatePrimed = false
    }
  }

  function beginListSettle(clearKeys) {
    root.listSettling = true
    listSettleTimer.restart()
    root.pointerRowIndex = -1
    if (clearKeys || root.cursorSource === "pointer") root.cursorSource = "none"
    root.disarmPointer()
  }

  function rowIndexAtViewport(vx, vy) {
    if (topButton.visible && vx >= topButton.x && vx < topButton.x + topButton.width
        && vy >= topButton.y && vy < topButton.y + topButton.height) return -1
    var cp = listViewport.mapToItem(resultList.contentItem, vx, vy)
    return resultList.indexAt(cp.x, cp.y)
  }

  function handleListPointerMove(vx, vy) {
    if (!root.pointerGatePrimed) {
      root.pointerGateX = vx; root.pointerGateY = vy; root.pointerGatePrimed = true
      return
    }
    if (Math.abs(vx - root.pointerGateX) <= 1 && Math.abs(vy - root.pointerGateY) <= 1) return
    root.pointerGateX = vx; root.pointerGateY = vy
    var idx = root.rowIndexAtViewport(vx, vy)
    if (idx < 0) {
      root.pointerRowIndex = -1
      if (root.cursorSource === "pointer") root.cursorSource = "none"
      return
    }
    if (root.armedDeleteIndex !== -1 && idx !== root.selectedIndex) root.armedDeleteIndex = -1
    root.pointerRowIndex = idx
    root.cursorActive = true
    root.cursorSource = "pointer"
    root.selectedIndex = idx
  }

  function syncModel(items) {
    var want = {}
    for (var w = 0; w < items.length; w++) want[rowKey(items[w])] = (want[rowKey(items[w])] || 0) + 1
    for (var d = displayModel.count - 1; d >= 0; d--) {
      var k = rowKey(displayModel.get(d))
      if (want[k] > 0) want[k]--
      else displayModel.remove(d, 1)
    }
    for (var i = 0; i < items.length; i++) {
      var key = rowKey(items[i]), found = -1
      for (var j = i; j < displayModel.count; j++) if (rowKey(displayModel.get(j)) === key) { found = j; break }
      if (found < 0) { displayModel.insert(i, items[i]); continue }
      if (found !== i) displayModel.move(found, i, 1)
      var cur = displayModel.get(i)
      for (var prop in items[i]) if (cur[prop] !== items[i][prop]) displayModel.setProperty(i, prop, items[i][prop])
    }
  }

  function rebuildDisplay() {
    var rows = H.displayRows(root.history, root.filterText, 200)
    var pc = 0; for (var p = 0; p < rows.length; p++) if (rows[p].pinned) pc++
    var items = []
    for (var i = 0; i < rows.length; i++) {
      var r = rows[i]
      items.push({
        entryType: r.entryType, fullText: r.fullText, previewText: r.previewText,
        path: r.path, pinned: r.pinned, historyIndex: r.index,
        clipKey: root.clipKeyCached(root.history[r.index]),
        sectionName: H.sectionName(r.pinned, pc, root.filterText !== "", rows.length, r.at, Date.now(), false)
      })
    }
    root.beginListSettle(false)
    root.syncModel(items)
    if (root.reselectHistoryIndex >= 0) {
      for (var rh = 0; rh < displayModel.count; rh++) if (displayModel.get(rh).historyIndex === root.reselectHistoryIndex) { root.selectedIndex = rh; break }
      root.reselectHistoryIndex = -1
    }
    if (displayModel.count === 0) root.selectedIndex = 0
    else if (root.selectedIndex >= displayModel.count) root.selectedIndex = displayModel.count - 1
  }

  function togglePin(idx, fromPointer) {
    if (idx < 0 || idx >= displayModel.count) return
    var r = displayModel.get(idx)
    var hi = r.historyIndex
    var neighbour = idx + 1 < displayModel.count ? idx + 1 : idx - 1
    var neighbourKey = neighbour >= 0 ? rowKey(displayModel.get(neighbour)) : ""
    root.undoStack = H.pushUndo(root.undoStack, root.history[hi], hi, "pin")
    root.history = r.pinned ? H.unpinToTop(root.history, hi, Date.now()) : H.pinToEnd(root.history, hi)
    if (fromPointer === true) root.beginListSettle(true)
    root.rebuildDisplay()
    for (var i = 0; neighbourKey !== "" && i < displayModel.count; i++) {
      if (rowKey(displayModel.get(i)) === neighbourKey) { root.selectedIndex = i; break }
    }
  }

  function requestDelete(idx, byClick, fromPointer) {
    if (idx < 0 || idx >= displayModel.count) return
    var r = displayModel.get(idx)
    var armed = root.armedDeleteIndex === r.historyIndex
    if (H.deleteAction(r.pinned || byClick === true, armed) === "arm") {
      root.cursorActive = true
      root.cursorSource = fromPointer === true ? "pointer" : "keys"
      root.selectedIndex = idx
      root.pointerRowIndex = fromPointer === true && listHover.hovered ? idx : -1
      root.armedDeleteIndex = r.historyIndex
      return
    }
    root.armedDeleteIndex = -1
    root.undoStack = H.pushUndo(root.undoStack, root.history[r.historyIndex], r.historyIndex)
    root.history = H.removeEntryAt(root.history, r.historyIndex)
    if (fromPointer === true) root.beginListSettle(true)
    root.rebuildDisplay()
  }

  function undoLast() {
    if (!root.undoStack.length) return false
    var item = root.undoStack[root.undoStack.length - 1]
    root.undoStack = root.undoStack.slice(0, -1)
    var res = H.restoreEntry(root.history, item)
    if (res.index < 0) return false
    root.history = res.history
    root.cursorActive = true
    root.cursorSource = "keys"
    root.reselectHistoryIndex = res.index
    root.rebuildDisplay()
    return true
  }

  function setFilter(f) {
    root.filterText = f
    root.selectedIndex = 0
    root.cursorActive = true
    root.cursorSource = f !== "" ? "keys" : "none"
    root.rebuildDisplay()
  }

  function closeAndReopen() {
    root.opened = false
    root.cursorSource = "none"
    root.pointerRowIndex = -1
    root.pointerGatePrimed = false
    root.opened = true
    root.selectedIndex = 0
    root.cursorActive = true
    root.cursorSource = "none"
    root.rebuildDisplay()
  }

  Item {
    id: listViewport
    anchors.fill: parent
    clip: true

    HoverHandler {
      id: listHover
      onHoveredChanged: {
        if (!hovered) {
          root.pointerRowIndex = -1
          root.pointerGatePrimed = false
          if (root.cursorSource === "pointer") root.cursorSource = "none"
        }
      }
      onPointChanged: if (hovered) root.handleListPointerMove(point.position.x, point.position.y)
    }

    Rectangle {
      id: topButton
      z: 3
      visible: resultList.contentY > 120
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: 8
      width: 64; height: 28
      color: "#333"
    }

    ListView {
      id: resultList
      anchors.fill: parent
      model: displayModel
      spacing: 4
      section.property: "sectionName"
      section.criteria: ViewSection.FullString
      section.delegate: Item {
        required property string section
        width: ListView.view.width
        height: section === "" ? 0 : 24
      }
      onContentYChanged: {
        if (root.cursorSource === "pointer" || root.pointerRowIndex >= 0) root.beginListSettle(false)
      }

      delegate: Rectangle {
        id: row
        required property int index
        required property string previewText
        required property bool pinned
        required property int historyIndex
        readonly property bool cursorRow: root.cursorActive && index === root.selectedIndex
        readonly property bool armed: root.armedDeleteIndex !== -1 && historyIndex === root.armedDeleteIndex
        readonly property bool pointerOver: root.pointerRowIndex === index
        readonly property bool lit: cursorRow && (root.cursorSource === "keys" || (root.cursorSource === "pointer" && pointerOver))
        readonly property bool showActions: lit
        readonly property bool hasCursor: lit
        objectName: "clipRow"
        width: ListView.view.width
        height: 32
        color: "transparent"
        border.width: hasCursor ? 1 : 0
        border.color: "#89b4fa"

        Rectangle {
          objectName: "clipRowFill"
          anchors.fill: parent
          color: row.lit ? Qt.rgba(1, 1, 1, 0.08) : "transparent"
          Behavior on color {
            enabled: !root.listSettling
            ColorAnimation { duration: 60 }
          }
        }

        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
        }

        Row {
          id: actions
          anchors.right: parent.right
          anchors.rightMargin: 10
          anchors.verticalCenter: parent.verticalCenter
          spacing: 2

          Repeater {
            model: ["delete", "pin"]
            delegate: Item {
              id: slot
              required property string modelData
              readonly property bool show: modelData === "delete" ? (row.showActions || row.armed) : (row.showActions || row.pinned)
              readonly property bool interactiveButton: show && (row.showActions || (modelData === "delete" && row.armed))
              visible: show
              width: visible ? 24 : 0
              height: 24

              Text {
                objectName: "clipPinIndicator"
                visible: slot.modelData === "pin" && row.pinned && !row.showActions
                anchors.centerIn: parent
                text: "P"
                color: "#89b4fa"
              }

              // Mirror PanelActionButton: own MouseArea + unconditional 60ms Behavior on color
              Rectangle {
                id: btn
                objectName: "clipAction"
                readonly property string actionKind: slot.modelData
                visible: slot.interactiveButton
                anchors.fill: parent
                Component.onCompleted: root.buttonCreations++
                color: btnMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.15) : "transparent"
                Behavior on color { ColorAnimation { duration: 60 } }
                MouseArea {
                  id: btnMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  onClicked: {
                    if (slot.modelData === "pin") root.togglePin(row.index, true)
                    else root.requestDelete(row.index, true, true)
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  TestCase {
    name: "HoverFlicker"
    when: windowShown

    function findAll(item, pred, out) {
      if (!item) return
      if (pred(item) && out.indexOf(item) < 0) out.push(item)
      var kids = item.children || []
      for (var i = 0; i < kids.length; i++) findAll(kids[i], pred, out)
      if (item.contentItem && item.contentItem !== item) findAll(item.contentItem, pred, out)
    }

    function rows() {
      var o = []
      findAll(resultList, function(i) { return i.objectName === "clipRow" && i.visible }, o)
      return o
    }

    function rowByText(t) {
      var rs = rows()
      for (var i = 0; i < rs.length; i++) if (rs[i].previewText === t) return rs[i]
      return null
    }

    function btnOf(r, kind) {
      var a = []
      findAll(r, function(i) { return i.objectName === "clipAction" && i.actionKind === kind }, a)
      return a[0]
    }

    function fillOf(r) {
      var a = []
      findAll(r, function(i) { return i.objectName === "clipRowFill" }, a)
      return a[0]
    }

    function pinIndOf(r) {
      var a = []
      findAll(r, function(i) { return i.objectName === "clipPinIndicator" && i.visible }, a)
      return a[0]
    }

    function assertNothingLitOrStale(label) {
      var rs = rows()
      for (var i = 0; i < rs.length; i++) {
        var r = rs[i]
        verify(!r.lit, label + ": " + r.previewText + " lit must be false")
        verify(!r.hasCursor, label + ": " + r.previewText + " border/hasCursor must be false")
        verify(fillOf(r).color.a < 0.001, label + ": " + r.previewText + " fill alpha=" + fillOf(r).color.a)
        verify(!r.showActions, label + ": " + r.previewText + " showActions must be false")
        var delB = btnOf(r, "delete"), pinB = btnOf(r, "pin")
        verify(!delB.visible, label + ": " + r.previewText + " delete btn must be hidden")
        verify(!pinB.visible, label + ": " + r.previewText + " pin btn must be hidden")
      }
    }

    function seed(n, pinnedCount) {
      var now = Date.now(), h = []
      for (var i = 1; i <= n; i++) h.push({ type: "text", text: "item " + i, at: now - i * 1000, pinned: i <= pinnedCount })
      root.history = h
      root.filterText = ""
      root.undoStack = []
      root.armedDeleteIndex = -1
      root.cursorSource = "none"
      root.pointerRowIndex = -1
      root.pointerGatePrimed = false
      resultList.contentY = 0
      root.rebuildDisplay()
      wait(50)
    }

    function hoverRow(r) {
      var c = r.mapToItem(root, 80, r.height / 2)
      mouseMove(root, c.x - 4, c.y)
      mouseMove(root, c.x, c.y)
      wait(80)
    }

    function test_pinMiddleRow_zeroFlickerAndSingleNudgeRecovery() {
      seed(6, 1)
      var r4 = rowByText("item 4")
      hoverRow(r4)
      verify(r4.lit && fillOf(r4).color.a > 0.05, "item 4 lit before Pin click")
      var pinB = btnOf(r4, "pin")
      verify(pinB.visible, "Pin button visible")
      var bp = pinB.mapToItem(root, pinB.width / 2, pinB.height / 2)
      mouseMove(root, bp.x, bp.y)
      wait(80)
      verify(pinB.color.a > 0.1, "Pin button hovered before click")

      var creationsBefore = root.buttonCreations
      mouseClick(root, bp.x, bp.y)
      // Check immediately AND across 15 frames (240ms) — past both the 60ms fade and 150ms settle timer
      assertNothingLitOrStale("pin middle T=0")
      for (var f = 1; f <= 15; f++) {
        wait(16)
        assertNothingLitOrStale("pin middle T=" + (f * 16))
      }
      var r4Pinned = rowByText("item 4")
      verify(r4Pinned && r4Pinned.pinned, "item 4 is now pinned")
      verify(!!pinIndOf(r4Pinned), "pinned item 4 shows static pin indicator with no button highlight")
      compare(root.buttonCreations, creationsBefore, "pinning creates zero new action button items")

      // A single >1px pointer nudge immediately lights the row under the pointer
      mouseMove(root, bp.x + 3, bp.y + 1)
      wait(16)
      var litNow = rows().filter(function(r) { return r.lit })
      compare(litNow.length, 1, "one row lit after single pointer nudge")
      verify(litNow[0].previewText !== "item 4", "moved-away item 4 is not lit")
    }

    function test_pinOnlyHistoryRow_emptySpace_zeroFlicker() {
      seed(2, 1)
      var r2 = rowByText("item 2")
      hoverRow(r2)
      var bp = btnOf(r2, "pin").mapToItem(root, 12, 12)
      mouseMove(root, bp.x, bp.y)
      wait(80)
      mouseClick(root, bp.x, bp.y)
      assertNothingLitOrStale("pin only history T=0")
      for (var f = 1; f <= 10; f++) {
        wait(16)
        assertNothingLitOrStale("pin only history T=" + (f * 16))
      }
    }

    function test_unpinAndDelete_zeroFlicker() {
      seed(6, 2)
      // Unpin item 2
      var r2 = rowByText("item 2")
      hoverRow(r2)
      var bp = btnOf(r2, "pin").mapToItem(root, 12, 12)
      mouseMove(root, bp.x, bp.y)
      wait(80)
      mouseClick(root, bp.x, bp.y)
      assertNothingLitOrStale("unpin T=0")
      for (var f = 1; f <= 8; f++) {
        wait(16)
        assertNothingLitOrStale("unpin T=" + (f * 16))
      }

      // Delete item 5 (arm + confirm)
      var r5 = rowByText("item 5")
      hoverRow(r5)
      var dp = btnOf(r5, "delete").mapToItem(root, 12, 12)
      mouseMove(root, dp.x, dp.y)
      wait(80)
      mouseClick(root, dp.x, dp.y) // arm
      verify(r5.armed && r5.lit, "1st delete click arms item 5 while hovered")
      mouseClick(root, dp.x, dp.y) // confirm
      assertNothingLitOrStale("delete T=0")
      for (var g = 1; g <= 8; g++) {
        wait(16)
        assertNothingLitOrStale("delete T=" + (g * 16))
      }
      verify(!rowByText("item 5"), "item 5 deleted")

      // Ctrl+Z undo restores item 5 with keyboard highlight
      verify(root.undoLast(), "undoLast succeeded")
      wait(16)
      var restored = rowByText("item 5")
      verify(restored && restored.lit, "Ctrl+Z lights restored row in keyboard mode")
    }

    function test_clickPinFromKeyboardMode_clearsHighlight() {
      seed(6, 1)
      // Keyboard mode highlights item 4
      root.cursorSource = "keys"
      root.selectedIndex = 3
      wait(80)
      var r4 = rowByText("item 4")
      verify(r4.lit && btnOf(r4, "pin").visible, "item 4 lit via keyboard")
      // Click Pin with mouse
      var bp = btnOf(r4, "pin").mapToItem(root, 12, 12)
      mouseClick(root, bp.x, bp.y)
      assertNothingLitOrStale("mouse pin from keys T=0")
      wait(32)
      assertNothingLitOrStale("mouse pin from keys T=32")
    }

    function test_searchScrollLeaveReopen_zeroFlicker() {
      seed(30, 1)
      // Scroll clears hover immediately without trailing fade
      var r3 = rowByText("item 3")
      hoverRow(r3)
      verify(r3.lit, "item 3 lit before scroll")
      resultList.contentY = 160
      assertNothingLitOrStale("scroll T=0")
      wait(32)
      assertNothingLitOrStale("scroll T=32")

      // Search lights top match for keyboard Enter; clearing returns to unlit
      root.setFilter("item 5")
      wait(16)
      var lit = rows().filter(function(r) { return r.lit })
      compare(lit.length, 1)
      compare(lit[0].previewText, "item 5")
      root.setFilter("")
      assertNothingLitOrStale("clear search T=0")
      wait(32)
      assertNothingLitOrStale("clear search T=32")

      // Pointer leaving list clears hover; close & reopen stays unlit
      resultList.positionViewAtBeginning()
      wait(50)
      hoverRow(rowByText("item 2"))
      verify(rowByText("item 2").lit, "item 2 lit")
      mouseMove(root, -5, -5)
      wait(80)
      assertNothingLitOrStale("pointer left list")

      root.cursorSource = "keys"
      root.selectedIndex = 1
      wait(16)
      root.closeAndReopen()
      assertNothingLitOrStale("after reopen")
    }

    function test_hoverChurnCreatesZeroNewButtons() {
      seed(6, 1)
      var before = root.buttonCreations
      var names = ["item 2", "item 3", "item 4", "item 5", "item 3", "item 1"]
      for (var i = 0; i < names.length; i++) hoverRow(rowByText(names[i]))
      compare(root.buttonCreations, before, "hovering across rows creates zero new buttons")
    }

    // Regression for the QV4 WeakMap GC segfault during hoverstate s4 -> s5
    // (shrink history, pin, trigger GC, grow history, hover & pin again).
    function test_historyShrinkGrowAcrossGc_noCrash() {
      for (var round = 0; round < 10; round++) {
        seed(6, 1)
        hoverRow(rowByText("item 3"))
        seed(2, 1)
        var r2 = rowByText("item 2")
        hoverRow(r2)
        var bp = btnOf(r2, "pin").mapToItem(root, 12, 12)
        mouseMove(root, bp.x, bp.y)
        mouseClick(root, bp.x, bp.y)
        gc()
        seed(6, 1)
        var r4 = rowByText("item 4")
        verify(!!r4, "item 4 exists after shrink->gc->grow round " + round)
        hoverRow(r4)
        verify(r4.lit && btnOf(r4, "pin").visible, "item 4 hovered cleanly after GC")
        gc()
      }
      // Prototype-key strings never collide in clipKeyCache
      var protoEntries = [
        { type: "text", text: "__proto__" },
        { type: "text", text: "toString" },
        { type: "text", text: "constructor" }
      ]
      for (var p = 0; p < protoEntries.length; p++) {
        compare(root.clipKeyCached(protoEntries[p]), "text:" + Qt.md5(protoEntries[p].text))
      }
    }
  }
}
