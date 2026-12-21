// Bar icon for timon.clipboard (fixed-width icon slot, like the other bar icons).
// Left click: open history. Right click: incognito on/off.
// Shows the incognito icon while incognito is on. No hover tooltip.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Ui
import "Bridge.js" as Bridge

BarWidget {
  id: root
  moduleName: "timon.clipboard"

  property bool privateMode: false
  readonly property string statePath: (Quickshell.env("XDG_DATA_HOME") || (Quickshell.env("HOME") + "/.local/share")) + "/timon.clipboard/state.json"

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  FileView {
    path: root.statePath
    watchChanges: true
    printErrors: false
    onLoaded: {
      try { root.privateMode = JSON.parse(text()).private === true } catch (e) { root.privateMode = false }
    }
    onFileChanged: reload()
  }

  // Hand the icon to the overlay so the popup opens right under it.
  // This widget is the popup's owner in the bar (like the Wi-Fi widget), so
  // the bar draws its stock open-panel underline under the icon.
  Component.onCompleted: Bridge.setAnchor(button, root.bar, root)
  onBarChanged: Bridge.setAnchor(button, root.bar, root)

  // Called by the bar when another popup opens, and by the popup itself.
  function close() { if (Bridge.overlay) Bridge.overlay.close() }
  Component.onDestruction: Bridge.clearAnchor(button)

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.privateMode ? "󰗹" : "󰅌"
    active: root.privateMode
    tooltipText: ""
    onPressed: function(b) {
      if (b === Qt.RightButton) {
        if (!Bridge.togglePrivate()) root.bar.run("omarchy-shell shell call timon.clipboard togglePrivate x")
      } else if (!Bridge.toggle()) root.bar.run("omarchy-shell shell toggle timon.clipboard '{}'")
    }
  }
}
