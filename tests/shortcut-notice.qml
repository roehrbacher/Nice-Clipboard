import Quickshell
import QtQuick
import QtQuick.Window
// Occupied-key notice on the real Clipboard.qml: prints the Settings >
// Shortcuts status text after the global-keys check.
ShellRoot {
  id: shell
  property var clip: null
  Window { id: win; width: 462; height: 700; visible: true }
  Component.onCompleted: {
    var c = Qt.createComponent("clip/Clipboard.qml")
    if (c.status !== Component.Ready) { console.log("NOTICE ERR " + c.errorString()); Qt.quit(); return }
    clip = c.createObject(win.contentItem, {})
  }
  Timer { interval: 6000; running: true; onTriggered: {
    console.log("NOTICE STATUS " + (clip ? clip.globalKeysInfo.text : "noclip"))
    console.log("NOTICE FLAG " + (clip ? clip.shortcutConflictNotified : "?"))
    Qt.quit()
  } }
}
