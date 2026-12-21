import Quickshell
import QtQuick
import QtQuick.Window
import qs.Commons
// Pin order on the real Clipboard.qml: pinning (button, Ctrl+P, row action)
// puts the item last among the pinned items; existing pins keep their order
// and Alt+Shift numbers; unpin + pin again goes last again; Ctrl+Z restores;
// dragging a history row into Pinned still lands at the drop slot.
// Prints "PINORDER PASS ..." / "PINORDER FAIL ...".
ShellRoot {
  id: shell
  property var clip: null
  property int fails: 0
  function check(name, ok, got) { if (!ok) shell.fails++; console.log("PINORDER " + (ok ? "PASS " : "FAIL ") + name + (got !== undefined ? "  [" + got + "]" : "")) }
  function shown() { var o = []; for (var i = 0; i < clip.displayModelCount(); i++) { var r = clip.displayRow(i); o.push(clip.history[r.historyIndex].text + (r.pinned ? "*" : "") + r.slot) } return o.join(",") }
  function rowOf(text) { for (var i = 0; i < clip.displayModelCount(); i++) if (clip.history[clip.displayRow(i).historyIndex].text === text) return i; return -1 }
  function key(code, mods) { var e = { key: code, nativeScanCode: 0, modifiers: mods, text: "", accepted: false }; clip.handleSearchKey(e); return e.accepted }
  function ctrlZ() { return key(Qt.Key_Z, Qt.ControlModifier) }
  function setup() {
    var now = Date.now()
    clip.history = [
      { type: "text", text: "new", at: now - 100 },
      { type: "text", text: "P1", pinned: true, at: now - 5000 },
      { type: "text", text: "mid", at: now - 200 },
      { type: "text", text: "P2", pinned: true, at: now - 6000 },
      { type: "text", text: "old", at: now - 300 }
    ]
    clip.undoStack = []
    clip.close(); clip.open("{}"); clip.rebuildDisplay(false)
  }
  Window { id: win; width: 462; height: 700; visible: true; color: "black" }
  Component.onCompleted: {
    var c = Qt.createComponent("clip/Clipboard.qml")
    if (c.status !== Component.Ready) { console.log("PINORDER ERR " + c.errorString()); Qt.quit(); return }
    clip = c.createObject(win.contentItem, {})
    t1.start()
  }
  property int stepNo: 0
  Timer { id: t1; interval: 2500; onTriggered: shell.next() }
  Timer { id: tNext; interval: 300; onTriggered: shell.next() }
  function next() {
    var steps = [step0, step1, step2, step3, step4]
    if (shell.stepNo >= steps.length) { console.log("PINORDER done fails=" + shell.fails); Qt.quit(); return }
    steps[shell.stepNo++]()
  }
  function step0() {
    setup()
    check("start", shown() === "P1*1,P2*2,new3,mid4,old5", shown())
    clip.togglePinDisplayIndex(rowOf("new"))
    check("pin newest item: last among pins", shown() === "P1*1,P2*2,new*3,mid4,old5", shown())
    clip.togglePinDisplayIndex(rowOf("mid"))
    check("pin another: last again", shown() === "P1*1,P2*2,new*3,mid*4,old5", shown())
    // Unpin P1, pin it again: goes to the end.
    clip.togglePinDisplayIndex(rowOf("P1"))
    check("unpin P1: top of History, others keep order", shown() === "P2*1,new*2,mid*3,P14,old5", shown())
    clip.togglePinDisplayIndex(rowOf("P1"))
    check("re-pin P1: end of pins", shown() === "P2*1,new*2,mid*3,P1*4,old5", shown())
    tNext.start()
  }
  function step1() {
    setup()
    // Keyboard: select "old" and Ctrl+P.
    clip.selectedIndex = rowOf("old"); clip.cursorActive = true
    key(Qt.Key_P, Qt.ControlModifier)
    check("Ctrl+P on old item: last among pins", shown() === "P1*1,P2*2,old*3,new4,mid5", shown())
    ctrlZ()
    check("Ctrl+Z after pin: back as before", shown() === "P1*1,P2*2,new3,mid4,old5", shown())
    tNext.start()
  }
  function step2() {
    setup()
    // Drag "new" (display row 2) into Pinned at the top slot.
    clip.dragStart(rowOf("new"))
    clip.dragMoveTo(0)
    clip.dragFinish()
    check("drag into Pinned at top: lands at the drop slot", shown() === "new*1,P1*2,P2*3,mid4,old5", shown())
    tNext.start()
  }
  function step3() {
    setup()
    // Drag "old" into Pinned between P1 and P2.
    clip.dragStart(rowOf("old"))
    clip.dragMoveTo(1)
    clip.dragFinish()
    check("drag into Pinned in the middle: lands at the drop slot", shown() === "P1*1,old*2,P2*3,new4,mid5", shown())
    // Then pin "mid" by button: after the dragged order.
    clip.togglePinDisplayIndex(rowOf("mid"))
    check("pin after a drag reorder: last", shown() === "P1*1,old*2,P2*3,mid*4,new5", shown())
    tNext.start()
  }
  function step4() {
    setup()
    clip.togglePinDisplayIndex(rowOf("new"))
    tNext.start()
  }
}
