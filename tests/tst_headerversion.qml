// Run: QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software /usr/lib/qt6/bin/qmltestrunner -input tests/tst_headerversion.qml
// Regression tests for the popup header version label next to PanelHero:
// - reproduces the old collision caused by PanelHero's Style.heroTitleInset
//   (heroIconSlot = Math.round(display * 7 / 6) pushing the title right when
//   the glyph is narrower than heroIconSlot)
// - verifies exact bounding-box non-overlap between heading, version label,
//   incognito badge and search button at all popup widths (462, 393, 300, 220),
//   both normal and incognito, and with narrow vs wide hero icons
// - verifies searchBox aligns with titleLeft and versionLabel hides on search
import QtQuick
import QtTest

Item {
  id: root
  width: 462; height: 200

  property real headerWidth: 434
  property bool privateMode: false
  property bool searchShown: false
  property bool topRowHovered: false
  property bool versionShown: false
  property string pluginVersion: "1.34.6"
  // Vary glyph width: narrow glyph (like Nerd Font clipboard ~14px) vs wide glyph (>28px)
  property string customIconText: "C"
  property real displayPx: 24
  property real titlePx: 14
  property real bodySmallPx: 11
  property real captionPx: 10
  property real headerHeight: 34

  // Exact replica of omacom/omarchy shell/Commons/Style.qml heroTitleInset
  readonly property int heroIconSlot: Math.round(displayPx * 7 / 6)
  function heroTitleInset(iconWidth) {
    return 14 + Math.max(0, heroIconSlot - iconWidth)
  }

  onTopRowHoveredChanged: {
    if (topRowHovered) { versionHideTimer.stop(); versionShown = true }
    else versionHideTimer.restart()
  }
  Timer { id: versionHideTimer; interval: 120; onTriggered: root.versionShown = false }

  Item {
    id: headerRow
    x: 14; y: 14
    width: root.headerWidth
    height: Math.max(hero.implicitHeight, root.headerHeight)

    property Item heroTitleItem: null
    function findHeroTitle(item) {
      if (!item) return null
      var kids = item.children || []
      for (var i = 0; i < kids.length; i++) {
        var k = kids[i]
        if (k && k.text === "Clipboard" && k.font !== undefined) return k
        var nested = findHeroTitle(k)
        if (nested) return nested
      }
      return null
    }
    readonly property real titleLeft: {
      if (heroTitleItem) {
        var x = 0
        for (var p = heroTitleItem; p && p !== headerRow; p = p.parent) x += p.x
        return x
      }
      var iw = fallbackIconMetrics.advanceWidth
      return hero.x + iw + root.heroTitleInset(iw)
    }
    readonly property real titleRight: titleLeft + (heroTitleItem ? heroTitleItem.width : fallbackTitleMetrics.advanceWidth)
    readonly property real titleCenterY: {
      if (heroTitleItem) {
        var y = 0
        for (var p = heroTitleItem; p && p !== headerRow; p = p.parent) y += p.y
        return y + heroTitleItem.height / 2
      }
      return hero.y + hero.height / 2
    }
    readonly property real versionX: titleRight + 8
    readonly property real versionRightLimit: heroTrailing.width > 0 ? heroTrailing.x - 8 : width
    readonly property real versionMaxWidth: Math.max(0, versionRightLimit - versionX)

    HoverHandler {
      id: topRowHover
      onHoveredChanged: root.topRowHovered = hovered
    }

    TextMetrics { id: fallbackIconMetrics; font.family: "monospace"; font.pixelSize: root.displayPx; text: root.customIconText }
    TextMetrics { id: fallbackTitleMetrics; font.family: "monospace"; font.pixelSize: root.titlePx; font.bold: true; text: "Clipboard" }

    // Old buggy formula for reproducing the collision in tests
    Text { id: oldIconProbe; visible: false; text: root.customIconText; font.family: "monospace"; font.pixelSize: root.displayPx }
    Text { id: oldTitleProbe; visible: false; text: "Clipboard"; font.family: "monospace"; font.pixelSize: root.titlePx; font.bold: true }
    readonly property real oldBuggyVersionX: hero.x + oldIconProbe.implicitWidth + 14 + oldTitleProbe.implicitWidth + 8

    // Exact replica of omacom/omarchy shell/Ui/PanelHero.qml geometry
    Item {
      id: hero
      property string title: root.searchShown ? "" : "Clipboard"
      property string meta: root.searchShown ? "" : (root.privateMode ? "INCOGNITO · NOTHING IS SAVED" : "6 ITEMS · 1 PINNED")
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width - (heroTrailing.width > 0 ? heroTrailing.width + 12 : 0)
      implicitHeight: Math.max(iconLoader.implicitHeight, heroLabels.implicitHeight)
      height: implicitHeight
      Component.onCompleted: headerRow.heroTitleItem = headerRow.findHeroTitle(hero)

      Loader {
        id: iconLoader
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        sourceComponent: Component {
          Text {
            id: heroIcon
            textFormat: Text.PlainText
            text: root.customIconText
            color: "white"
            font.family: "monospace"
            font.pixelSize: root.displayPx
          }
        }
      }

      Column {
        id: heroLabels
        anchors.left: iconLoader.right
        anchors.leftMargin: root.heroTitleInset(iconLoader.width)
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2

        Row {
          id: titleRow
          visible: hero.title !== ""
          width: parent.width
          Text {
            id: heroTitleText
            textFormat: Text.PlainText
            visible: hero.title !== ""
            text: hero.title
            width: Math.min(implicitWidth, Math.max(0, parent.width))
            color: "white"
            font.family: "monospace"
            font.pixelSize: root.titlePx
            font.bold: true
            elide: Text.ElideRight
          }
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          text: hero.meta
          visible: text !== ""
          color: "#888"
          font.family: "monospace"
          font.pixelSize: root.captionPx
          font.bold: true
          font.letterSpacing: 1.2
          elide: Text.ElideRight
        }
      }
    }

    Text {
      id: versionLabel
      objectName: "clipVersion"
      visible: !root.searchShown && headerRow.versionMaxWidth > 0
      textFormat: Text.PlainText
      text: root.pluginVersion ? "v" + root.pluginVersion : ""
      color: "#888"
      font.family: "monospace"
      font.pixelSize: root.bodySmallPx
      elide: Text.ElideRight
      width: Math.min(implicitWidth, headerRow.versionMaxWidth)
      opacity: root.versionShown ? 1 : 0
      x: headerRow.versionX
      y: headerRow.titleCenterY - height / 2
      Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
    }

    Row {
      id: heroTrailing
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: 8

      Rectangle {
        id: incognitoBadge
        visible: root.privateMode
        anchors.verticalCenter: parent.verticalCenter
        width: badgeText.implicitWidth + 12
        height: badgeText.implicitHeight + 4
        color: "#333"
        Text {
          id: badgeText
          anchors.centerIn: parent
          text: "I Incognito"
          font.family: "monospace"
          font.pixelSize: root.captionPx
          font.bold: true
        }
      }

      Rectangle {
        id: searchButton
        visible: !root.searchShown
        anchors.verticalCenter: parent.verticalCenter
        height: root.headerHeight
        width: height
        color: "#444"
      }
    }

    Rectangle {
      id: searchBox
      visible: root.searchShown
      anchors.left: parent.left
      anchors.leftMargin: headerRow.titleLeft
      anchors.right: heroTrailing.left
      anchors.rightMargin: heroTrailing.width > 0 ? 12 : 0
      anchors.verticalCenter: parent.verticalCenter
      height: root.headerHeight
      color: "#222"
    }
  }

  TestCase {
    name: "HeaderVersion"
    when: windowShown

    function box(it) {
      var p = it.mapToItem(headerRow, 0, 0)
      return { x: p.x, y: p.y, r: p.x + it.width, b: p.y + it.height, w: it.width, h: it.height }
    }

    function overlaps(a, b) {
      return a.x < b.r && b.x < a.r && a.y < b.b && b.y < a.b
    }

    function test_oldFormulaCollidedWithHeading() {
      root.headerWidth = 434
      root.privateMode = false
      root.searchShown = false
      root.customIconText = "C" // narrower than heroIconSlot (28px), like Nerd Font clipboard glyph
      wait(30)
      var tb = box(headerRow.heroTitleItem)
      verify(headerRow.oldBuggyVersionX < tb.r,
        "old formula (" + headerRow.oldBuggyVersionX.toFixed(1) + ") collided with title right (" + tb.r.toFixed(1) + ")")
    }

    function test_noCollisionAcrossAllWidthsAndModes() {
      var widths = [434, 365, 300, 260, 220]
      var icons = ["C", "WW"] // narrow (< heroIconSlot) and wide (>= heroIconSlot)
      var modes = [false, true]

      for (var ii = 0; ii < icons.length; ii++) {
        root.customIconText = icons[ii]
        for (var mi = 0; mi < modes.length; mi++) {
          root.privateMode = modes[mi]
          for (var wi = 0; wi < widths.length; wi++) {
            root.headerWidth = widths[wi]
            root.searchShown = false
            root.versionShown = true
            wait(20)

            var tb = box(headerRow.heroTitleItem)
            var sb = box(searchButton)
            if (versionLabel.visible) {
              var vb = box(versionLabel)
              verify(!overlaps(tb, vb), "no title/version overlap at w=" + widths[wi] + " priv=" + modes[mi] + " icon=" + icons[ii])
              var gap = vb.x - tb.r
              verify(Math.abs(gap - 8) < 0.5, "exact 8px gap after title (got " + gap.toFixed(2) + ") at w=" + widths[wi])
              var dc = Math.abs((vb.y + vb.h / 2) - (tb.y + tb.h / 2))
              verify(dc < 0.5, "vertically centered on title (offset " + dc.toFixed(2) + ")")
              verify(!overlaps(vb, sb), "no version/searchButton overlap at w=" + widths[wi])
              verify(vb.r <= sb.x - 7.5, "breathing room before searchButton at w=" + widths[wi])
              if (root.privateMode) {
                var ib = box(incognitoBadge)
                verify(!overlaps(vb, ib), "no version/incognitoBadge overlap at w=" + widths[wi])
                verify(vb.r <= ib.x - 7.5, "breathing room before incognitoBadge at w=" + widths[wi])
              }
            }
          }
        }
      }
    }

    function test_hoverFadeAndSearchAlignment() {
      root.headerWidth = 434
      root.privateMode = false
      root.searchShown = false
      root.customIconText = "C"
      root.topRowHovered = false
      root.versionShown = false
      mouseMove(root, 5, 190)
      wait(200)
      compare(versionLabel.opacity, 0, "hidden at rest")

      // Hover heading -> fades in cleanly without moving title
      var beforeTitle = box(headerRow.heroTitleItem)
      var tc = headerRow.heroTitleItem.mapToItem(root, 20, 8)
      mouseMove(root, tc.x, tc.y)
      wait(200)
      compare(versionLabel.opacity, 1, "shown on header hover")
      var afterTitle = box(headerRow.heroTitleItem)
      compare(afterTitle.x, beforeTitle.x, "title x unchanged on hover")
      compare(afterTitle.y, beforeTitle.y, "title y unchanged on hover")

      // Search toggle hides version and aligns searchBox with titleLeft
      root.searchShown = true
      wait(20)
      verify(!versionLabel.visible, "version hidden while searching")
      var sbox = box(searchBox)
      verify(Math.abs(sbox.x - beforeTitle.x) < 0.5, "searchBox x (" + sbox.x + ") aligns with titleLeft (" + beforeTitle.x + ")")

      // Leaving search restores version cleanly at exact same spot
      root.searchShown = false
      wait(20)
      verify(versionLabel.visible, "version shown again after search")
      compare(box(versionLabel).x, beforeTitle.r + 8, "version x restored after search")
    }
  }
}
