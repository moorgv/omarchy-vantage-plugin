import QtQuick
import qs.Commons
import qs.Commons as Commons

Item {
  id: card

  property var cardData: ({})
  property real cardWidth: 320
  property real canvasHeight: 200
  property real headerHeight: Style.space(26)
  property string wallpaperUrl: ""
  property bool isDropHover: false
  property string dropMode: "" // "window" | "workspace" | ""
  property bool isSwappingSource: false
  property bool isSelectedCard: false
  property string selectedWindowAddress: ""
  property string draggedWindowAddress: ""
  property bool filterActive: false
  property bool liveCaptureEnabled: false
  property bool liveCapturePaused: false
  property var sceneRoot: null
  property var strings: null

  signal workspaceActivateRequested(var cardData)
  signal windowActivateRequested(var windowData)
  signal windowFloatRequested(var windowData)
  signal windowCloseRequested(var windowData)
  signal windowDragStarted(var windowData, real rootX, real rootY, real tileW, real tileH)
  signal windowDragMoved(real rootX, real rootY)
  signal windowDragEnded(real rootX, real rootY)
  signal windowDragCancelled()
  signal swapDragStarted(var cardData, real rootX, real rootY)
  signal swapDragMoved(real rootX, real rootY)
  signal swapDragEnded(real rootX, real rootY)
  signal swapDragCancelled()

  readonly property int workspaceId: cardData && cardData.id !== undefined ? Number(cardData.id) : -1
  readonly property int slotNumber: cardData && cardData.slot !== undefined ? Number(cardData.slot) : 1
  readonly property bool isActiveWorkspace: !!(cardData && cardData.isActive)
  readonly property bool isGuestWorkspace: !!(cardData && cardData.isGuest)
  readonly property bool isOccupied: !!(cardData && cardData.occupied)
  readonly property int windowCount: cardData && cardData.windowCount !== undefined ? Number(cardData.windowCount) : 0
  readonly property var windowList: cardData && cardData.windows && typeof cardData.windows.length === "number" ? cardData.windows : []
  readonly property var monitorRect: cardData && cardData.monitorRect ? cardData.monitorRect : ({ x: 0, y: 0, width: 1920, height: 1080 })
  readonly property int cardRadius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius + 2, 16) : 0
  readonly property int badgeRadius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Math.max(4, Math.round(cardRadius * 0.5))) : 0
  readonly property string badgeText: card.isGuestWorkspace
    ? Commons.I18n.formatNumber(card.workspaceId)
    : Commons.I18n.formatNumber(card.slotNumber)

  width: cardWidth
  height: canvasHeight + headerHeight
  opacity: isSwappingSource ? 0.35 : 1.0
  scale: isDropHover ? 1.02 : 1.0

  Behavior on scale { NumberAnimation { duration: Style.duration(130); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
  Behavior on opacity { NumberAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic } }

  // Header strip above the spatial viewport
  Item {
    id: header
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    height: card.headerHeight

    Row {
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(6)

      // Slot number badge
      Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        height: Math.max(Style.space(18), 18)
        width: Math.max(height, slotText.implicitWidth + Style.space(10))
        radius: card.badgeRadius
        color: card.isActiveWorkspace
          ? Commons.Color.accent
          : (card.isOccupied
            ? Util.alpha(Commons.Color.foreground, 0.14)
            : Util.alpha(Commons.Color.foreground, 0.06))
        border.width: card.isGuestWorkspace ? 1 : 0
        border.color: Util.alpha(Commons.Color.warning, 0.6)

        PlainText {
          id: slotText
          anchors.centerIn: parent
          text: card.badgeText
          color: card.isActiveWorkspace ? Commons.Color.background : Commons.Color.foreground
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }

      PlainText {
        anchors.verticalCenter: parent.verticalCenter
        text: card.isOccupied
          ? (card.strings ? card.strings.tn("windowCount", card.windowCount).arg(Commons.I18n.formatNumber(card.windowCount)) : String(card.windowCount))
          : (card.strings ? card.strings.t("workspace.empty") : "Empty")
        color: card.isActiveWorkspace || card.isOccupied
          ? Util.alpha(Commons.Color.foreground, 0.85)
          : Util.alpha(Commons.Color.foreground, 0.45)
        font.pixelSize: Style.font.caption
      }
    }

    // Draggable workspace swap handle
    Rectangle {
      id: swapHandle
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(22)
      height: Style.space(18)
      radius: card.badgeRadius
      visible: card.isOccupied || card.isActiveWorkspace
      color: swapArea.containsMouse || swapArea.pressed
        ? Util.alpha(Commons.Color.accent, 0.22)
        : Util.alpha(Commons.Color.foreground, 0.06)
      border.width: swapArea.containsMouse ? 1 : 0
      border.color: Util.alpha(Commons.Color.accent, 0.5)

      PlainText {
        anchors.centerIn: parent
        text: "\u{F04E1}"
        color: swapArea.containsMouse ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.62)
        font.pixelSize: Style.font.caption
      }

      MouseArea {
        id: swapArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor

        property bool dragging: false
        property real pressX: 0
        property real pressY: 0

        Component.onDestruction: {
          if (dragging) {
            dragging = false
            card.swapDragCancelled()
          }
        }

        onPressed: function(mouse) {
          mouse.accepted = true
          dragging = false
          pressX = mouse.x
          pressY = mouse.y
        }

        onPositionChanged: function(mouse) {
          if (!(mouse.buttons & Qt.LeftButton) || !card.sceneRoot) return
          if (!dragging) {
            var dx = mouse.x - pressX
            var dy = mouse.y - pressY
            if (dx * dx + dy * dy >= 25) {
              dragging = true
              var startPos = swapHandle.mapToItem(card.sceneRoot, mouse.x, mouse.y)
              card.swapDragStarted(card.cardData, startPos.x, startPos.y)
            }
          } else {
            var pos = swapHandle.mapToItem(card.sceneRoot, mouse.x, mouse.y)
            card.swapDragMoved(pos.x, pos.y)
          }
        }

        onReleased: function(mouse) {
          mouse.accepted = true
          if (dragging && card.sceneRoot) {
            var pos = swapHandle.mapToItem(card.sceneRoot, mouse.x, mouse.y)
            dragging = false
            card.swapDragEnded(pos.x, pos.y)
          } else {
            dragging = false
          }
        }

        onCanceled: {
          if (dragging) {
            dragging = false
            card.swapDragCancelled()
          }
        }
      }
    }
  }

  // Spatial workspace viewport
  Rectangle {
    id: viewport
    anchors.top: header.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    radius: card.cardRadius
    color: Util.mix(Commons.Color.background, Commons.Color.foreground, 0.04)
    border.width: card.isDropHover ? 2 : (card.isActiveWorkspace ? 2 : (card.isSelectedCard ? 1.5 : 1))
    border.color: card.isDropHover
      ? Commons.Color.accent
      : (card.isActiveWorkspace
        ? Util.alpha(Commons.Color.accent, 0.9)
        : (card.isSelectedCard
          ? Util.alpha(Commons.Color.foreground, 0.55)
          : (viewportArea.containsMouse
            ? Util.alpha(Commons.Color.foreground, 0.34)
            : Util.alpha(Commons.Color.foreground, 0.16))))
    clip: true

    Behavior on border.color { ColorAnimation { duration: Style.duration(120) } }

    // Wallpaper background thumbnail (capped to card size)
    Image {
      id: wallImg
      anchors.fill: parent
      source: card.wallpaperUrl
      visible: card.wallpaperUrl !== "" && status === Image.Ready
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      cache: true
      sourceSize: Qt.size(640, 400)
      opacity: card.isOccupied ? 0.55 : 0.25
    }

    // Subtle procedural fallback canvas wash when no wallpaper image is set
    Rectangle {
      anchors.fill: parent
      visible: !wallImg.visible
      gradient: Gradient {
        GradientStop { position: 0.0; color: Util.mix(Commons.Color.background, Commons.Color.accent, card.isActiveWorkspace ? 0.14 : 0.07) }
        GradientStop { position: 1.0; color: Util.mix(Commons.Color.background, Commons.Color.foreground, 0.02) }
      }
    }

    // Dark legibility scrim over wallpaper
    Rectangle {
      anchors.fill: parent
      color: Util.alpha(Commons.Color.background, card.isOccupied ? 0.34 : 0.48)
    }

    // Click on empty background area switches to this workspace
    MouseArea {
      id: viewportArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: card.workspaceActivateRequested(card.cardData)
    }

    // Empty workspace watermark
    Column {
      anchors.centerIn: parent
      spacing: Style.space(4)
      visible: !card.isOccupied && !card.isDropHover

      PlainText {
        anchors.horizontalCenter: parent.horizontalCenter
        text: card.badgeText
        color: Util.alpha(Commons.Color.foreground, 0.18)
        font.pixelSize: Math.max(20, Math.min(44, Math.round(card.canvasHeight * 0.26)))
        font.bold: true
      }
    }

    // Spatial window tiles
    Repeater {
      model: card.windowList

      WindowTile {
        required property var modelData
        windowData: modelData
        monitorRect: card.monitorRect
        canvasWidth: viewport.width
        canvasHeight: viewport.height
        isSelected: card.selectedWindowAddress !== "" && modelData && modelData.address === card.selectedWindowAddress
        isDraggingThis: card.draggedWindowAddress !== "" && modelData && modelData.address === card.draggedWindowAddress
        filterActive: card.filterActive
        liveCaptureEnabled: card.liveCaptureEnabled
        liveCapturePaused: card.liveCapturePaused
        sceneRoot: card.sceneRoot
        strings: card.strings

        onActivateRequested: function(w) { card.windowActivateRequested(w) }
        onFloatToggleRequested: function(w) { card.windowFloatRequested(w) }
        onCloseRequested: function(w) { card.windowCloseRequested(w) }
        onDragStarted: function(w, rx, ry, tw, th) { card.windowDragStarted(w, rx, ry, tw, th) }
        onDragMoved: function(rx, ry) { card.windowDragMoved(rx, ry) }
        onDragEnded: function(rx, ry) { card.windowDragEnded(rx, ry) }
        onDragCancelled: card.windowDragCancelled()
      }
    }

    // Drop target highlight overlay
    Rectangle {
      anchors.fill: parent
      radius: parent.radius
      visible: card.isDropHover
      color: Util.alpha(Commons.Color.accent, 0.16)
      border.width: 2
      border.color: Commons.Color.accent

      Rectangle {
        anchors.centerIn: parent
        visible: !card.isOccupied
        height: Style.space(24)
        width: dropHintLabel.implicitWidth + Style.space(16)
        radius: card.badgeRadius
        color: Util.alpha(Commons.Color.background, 0.92)
        border.width: 1
        border.color: Commons.Color.accent

        PlainText {
          id: dropHintLabel
          anchors.centerIn: parent
          text: card.dropMode === "workspace"
            ? (card.strings ? card.strings.t("workspace.swapHere") : "Swap")
            : (card.strings ? card.strings.t("workspace.dropHere") : "Drop here")
          color: Commons.Color.accent
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }
    }
  }
}
