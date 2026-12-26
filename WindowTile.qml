import QtQuick
import qs.Commons
import qs.Commons as Commons

Item {
  id: tile

  property var windowData: ({})
  property var monitorRect: ({ x: 0, y: 0, width: 1920, height: 1080 })
  property real canvasWidth: 320
  property real canvasHeight: 200
  property bool isSelected: false
  property bool isDraggingThis: false
  property bool filterActive: false
  property bool liveCaptureEnabled: false
  property bool liveCapturePaused: false
  property var sceneRoot: null
  property var strings: null

  signal activateRequested(var windowData)
  signal floatToggleRequested(var windowData)
  signal closeRequested(var windowData)
  signal dragStarted(var windowData, real rootX, real rootY, real tileW, real tileH)
  signal dragMoved(real rootX, real rootY)
  signal dragEnded(real rootX, real rootY)
  signal dragCancelled()

  readonly property var projected: sceneRoot
    ? sceneRoot.projectWindowRect(windowData, monitorRect, canvasWidth, canvasHeight, 4)
    : ({ x: 4, y: 4, width: Math.max(12, canvasWidth - 8), height: Math.max(12, canvasHeight - 8) })
  readonly property bool isMatched: !filterActive || (sceneRoot
    ? sceneRoot.isWindowMatched(windowData)
    : (windowData && windowData.matched !== false))
  readonly property bool isFloating: !!(windowData && windowData.floating)
  readonly property bool isFullscreen: !!(windowData && windowData.fullscreen)
  readonly property bool isPinned: !!(windowData && windowData.pinned)
  readonly property bool isUrgent: !!(windowData && windowData.urgent)
  readonly property bool isFocused: !!(windowData && windowData.focused)
  readonly property color accentColor: (windowData && windowData.previewAccent) ? Qt.color(windowData.previewAccent) : Commons.Color.accent
  readonly property string titleText: windowData && windowData.title ? String(windowData.title) : ""
  readonly property string appNameText: windowData && (windowData.appName || windowData.appClass) ? String(windowData.appName || windowData.appClass) : ""
  readonly property string previewKind: windowData && windowData.previewKind ? String(windowData.previewKind) : ""
  readonly property string previewImage: windowData && windowData.previewImage ? String(windowData.previewImage) : ""
  readonly property var previewLines: windowData && windowData.previewLines && typeof windowData.previewLines.length === "number" ? windowData.previewLines : []
  readonly property string iconSource: windowData && windowData.iconSource ? String(windowData.iconSource) : ""
  readonly property bool hasWaylandCapture: liveCaptureEnabled && windowData && !!windowData.wayland
  readonly property bool liveHasContent: captureLoader.item ? captureLoader.item.hasContent === true : false
  readonly property bool hasRenderedContent: liveHasContent || previewImageView.visible
  readonly property bool tileHovered: pointerArea.containsMouse || floatMouse.containsMouse || closeMouse.containsMouse
  readonly property bool showHoverActions: tile.tileHovered && !isDraggingThis && tile.width >= Style.space(58)
  readonly property int tileRadius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, 10) : 0
  readonly property int microRadius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(3)) : 0

  x: projected.x
  y: projected.y
  width: projected.width
  height: projected.height

  opacity: isDraggingThis ? 0.25 : (isMatched ? 1.0 : 0.22)
  scale: isSelected && !isDraggingThis ? 1.015 : (tile.tileHovered && !isDraggingThis ? 1.01 : 1.0)
  z: isSelected ? 20 : (isFloating ? 10 : (tile.tileHovered ? 15 : 1))

  Behavior on x { NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
  Behavior on y { NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
  Behavior on width { NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
  Behavior on height { NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
  Behavior on opacity { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
  Behavior on scale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

  // Outer frame
  Rectangle {
    id: frame
    anchors.fill: parent
    radius: tile.tileRadius
    color: Util.mix(Commons.Color.background, Commons.Color.foreground, 0.08)
    border.width: (tile.isSelected || (tile.filterActive && tile.isMatched) || tile.isUrgent) ? 2 : 1
    border.color: tile.isUrgent
      ? Commons.Color.urgent
      : (tile.isSelected || (tile.filterActive && tile.isMatched)
        ? Commons.Color.accent
        : (tile.isFocused
          ? Util.alpha(Commons.Color.accent, 0.72)
          : (tile.tileHovered
            ? Util.alpha(Commons.Color.foreground, 0.45)
            : Util.alpha(Commons.Color.foreground, 0.2))))
    clip: true

    // Soft floating elevation halo for floating windows
    Rectangle {
      anchors.fill: parent
      radius: parent.radius
      color: "transparent"
      border.width: tile.isFloating ? 1 : 0
      border.color: Util.alpha(Commons.Color.accent, 0.28)
      visible: tile.isFloating
    }

    // Subtle colored miniature surface for live fallback / demo visuals
    Rectangle {
      anchors.fill: parent
      visible: !tile.hasRenderedContent
      color: Util.mix(Commons.Color.background, tile.accentColor, 0.05)
    }

    // Real captured window preview image (used by preview/demo renderer)
    Image {
      id: previewImageView
      anchors.fill: parent
      anchors.margins: frame.border.width
      source: (!tile.liveHasContent && tile.previewImage !== "") ? tile.previewImage : ""
      visible: source !== "" && status === Image.Ready
      fillMode: Image.PreserveAspectCrop
      asynchronous: false
      smooth: true
      mipmap: true
    }

    // Live Wayland ScreencopyView (loaded only when overview is open & live)
    Loader {
      id: captureLoader
      anchors.fill: parent
      anchors.margins: frame.border.width
      active: tile.hasWaylandCapture
      source: active ? Qt.resolvedUrl("LiveWindowCapture.qml") : ""
      onLoaded: {
        if (!item) return
        item.captureTarget = Qt.binding(function() { return tile.windowData ? tile.windowData.wayland : null })
        item.captureLive = Qt.binding(function() { return !tile.liveCapturePaused })
        item.maxPixelWidth = Qt.binding(function() { return Math.max(32, Math.floor(tile.projected.width - frame.border.width * 2)) })
        item.maxPixelHeight = Qt.binding(function() { return Math.max(32, Math.floor(tile.projected.height - frame.border.width * 2)) })
      }
    }

    // Unified click + drag gesture handler placed inside frame BEFORE headerBar
    // so headerBar micro hover buttons (float / close) receive clicks cleanly.
    MouseArea {
      id: pointerArea
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
      cursorShape: pressed && dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor

      property bool dragging: false
      property real pressX: 0
      property real pressY: 0

      Component.onDestruction: {
        if (dragging) {
          dragging = false
          tile.dragCancelled()
        }
      }

      onPressed: function(mouse) {
        mouse.accepted = true
        dragging = false
        pressX = mouse.x
        pressY = mouse.y
      }

      onPositionChanged: function(mouse) {
        if (!(mouse.buttons & Qt.LeftButton) || !tile.sceneRoot) return
        if (!dragging) {
          var dx = mouse.x - pressX
          var dy = mouse.y - pressY
          if (dx * dx + dy * dy >= 36) {
            dragging = true
            var startPos = pointerArea.mapToItem(tile.sceneRoot, mouse.x, mouse.y)
            tile.dragStarted(tile.windowData, startPos.x, startPos.y, tile.width, tile.height)
          }
        } else {
          var pos = pointerArea.mapToItem(tile.sceneRoot, mouse.x, mouse.y)
          tile.dragMoved(pos.x, pos.y)
        }
      }

      onReleased: function(mouse) {
        mouse.accepted = true
        if (dragging && tile.sceneRoot) {
          var pos = pointerArea.mapToItem(tile.sceneRoot, mouse.x, mouse.y)
          dragging = false
          tile.dragEnded(pos.x, pos.y)
          return
        }
        dragging = false
        if (mouse.button === Qt.LeftButton) {
          tile.activateRequested(tile.windowData)
        } else if (mouse.button === Qt.MiddleButton) {
          tile.floatToggleRequested(tile.windowData)
        } else if (mouse.button === Qt.RightButton) {
          tile.closeRequested(tile.windowData)
        }
      }

      onCanceled: {
        if (dragging) {
          dragging = false
          tile.dragCancelled()
        }
      }
    }

    // Miniature chrome header bar (always crisp on fallback/demo, subtle overlay on hover/filter for live)
    Rectangle {
      id: headerBar
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      height: Math.min(Math.max(Style.space(18), 18), Math.max(16, tile.height * 0.22))
      visible: !tile.hasRenderedContent || tile.showHoverActions || (tile.filterActive && tile.isMatched)
      color: tile.hasRenderedContent
        ? Util.alpha(Commons.Color.background, 0.84)
        : Util.alpha(Commons.Color.background, 0.45)

      Row {
        anchors.left: parent.left
        anchors.right: actionRow.visible ? actionRow.left : parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Style.space(6)
        anchors.rightMargin: Style.space(4)
        spacing: Style.space(4)

        // App accent dot (or small themed icon when available)
        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(6)
          height: Style.space(6)
          radius: Style.cornerRadius > 0 ? width / 2 : 0
          color: tile.isUrgent ? Commons.Color.urgent : tile.accentColor
          visible: !headerIcon.visible
        }

        Image {
          id: headerIcon
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(11)
          height: Style.space(11)
          source: tile.iconSource
          visible: tile.iconSource !== "" && status === Image.Ready
          fillMode: Image.PreserveAspectFit
          asynchronous: true
          sourceSize: Qt.size(22, 22)
        }

        PlainText {
          anchors.verticalCenter: parent.verticalCenter
          width: Math.max(0, parent.width - Style.space(16))
          text: tile.titleText || tile.appNameText
          color: Commons.Color.foreground
          font.pixelSize: Math.max(8, Math.min(Style.font.caption - 1, 10))
          elide: Text.ElideRight
          maximumLineCount: 1
        }
      }

      // Micro hover actions (float / close)
      Row {
        id: actionRow
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.rightMargin: Style.space(3)
        spacing: Style.space(2)
        visible: tile.showHoverActions

        Rectangle {
          width: Style.space(14)
          height: Style.space(14)
          radius: tile.microRadius
          color: floatMouse.containsMouse ? Util.alpha(Commons.Color.accent, 0.28) : "transparent"

          PlainText {
            anchors.centerIn: parent
            text: "\u{F0E58}"
            color: floatMouse.containsMouse ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.78)
            font.pixelSize: Math.max(8, Style.font.caption - 1)
          }

          MouseArea {
            id: floatMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: function(mouse) {
              mouse.accepted = true
              tile.floatToggleRequested(tile.windowData)
            }
          }
        }

        Rectangle {
          width: Style.space(14)
          height: Style.space(14)
          radius: tile.microRadius
          color: closeMouse.containsMouse ? Util.alpha(Commons.Color.urgent, 0.36) : "transparent"

          PlainText {
            anchors.centerIn: parent
            text: "\u{F0156}"
            color: closeMouse.containsMouse ? Commons.Color.urgent : Util.alpha(Commons.Color.foreground, 0.78)
            font.pixelSize: Math.max(8, Style.font.caption - 1)
          }

          MouseArea {
            id: closeMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: function(mouse) {
              mouse.accepted = true
              tile.closeRequested(tile.windowData)
            }
          }
        }
      }

      Rectangle {
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: 1
        color: Util.alpha(Commons.Color.foreground, 0.1)
      }
    }

    // Fallback / Demo styled interior content
    Item {
      id: fallbackBody
      anchors.top: headerBar.bottom
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.margins: Style.space(5)
      visible: !tile.hasRenderedContent

      // Rich miniature preview when previewLines are provided (demo mode)
      Loader {
        anchors.fill: parent
        active: tile.previewLines.length > 0 && tile.height >= Style.space(58) && tile.width >= Style.space(76)
        sourceComponent: Column {
          spacing: Style.space(2)

          // Subtle URL/subtitle pill for browser/docs/editor/music
          Rectangle {
            width: parent.width
            height: Style.space(11)
            radius: tile.microRadius
            visible: tile.windowData && !!tile.windowData.previewSubtitle
            color: Util.alpha(tile.accentColor, 0.14)

            PlainText {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(4)
              anchors.rightMargin: Style.space(4)
              text: tile.windowData && tile.windowData.previewSubtitle ? String(tile.windowData.previewSubtitle) : ""
              color: Util.mix(Commons.Color.foreground, tile.accentColor, 0.55)
              font.pixelSize: Math.max(7, Style.font.caption - 2)
              elide: Text.ElideRight
            }
          }

          // Miniature code/terminal/monitor lines
          Repeater {
            model: tile.previewLines

            PlainText {
              required property string modelData
              required property int index
              width: parent.width
              text: modelData
              color: index === 0
                ? Util.mix(Commons.Color.foreground, tile.accentColor, 0.35)
                : Util.alpha(Commons.Color.foreground, tile.previewKind === "terminal" ? 0.72 : 0.62)
              font.pixelSize: tile.width >= Style.space(180) ? Math.max(8, Style.font.caption - 2) : Math.max(7, Style.font.caption - 3)
              elide: Text.ElideRight
              maximumLineCount: 1
              visible: index < Math.max(1, Math.floor((fallbackBody.height - Style.space(18)) / Math.max(10, Style.space(11))))
            }
          }
        }
      }

      // Clean centered app icon badge when no demo preview lines are available (live fallback)
      Column {
        anchors.centerIn: parent
        spacing: Style.space(3)
        visible: !(tile.previewLines.length > 0 && tile.height >= Style.space(58) && tile.width >= Style.space(76))

        Image {
          id: fallbackIcon
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.max(16, Math.min(Style.space(34), Math.min(fallbackBody.width, fallbackBody.height) * 0.58))
          height: width
          source: !tile.hasRenderedContent ? tile.iconSource : ""
          visible: source !== "" && status === Image.Ready
          fillMode: Image.PreserveAspectFit
          asynchronous: true
          sourceSize: Qt.size(64, 64)
        }

        Rectangle {
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.max(18, Math.min(Style.space(28), Math.min(fallbackBody.width, fallbackBody.height) * 0.52))
          height: width
          radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Math.round(width * 0.28)) : 0
          visible: !fallbackIcon.visible
          color: Util.alpha(tile.accentColor, 0.22)
          border.width: 1
          border.color: Util.alpha(tile.accentColor, 0.55)

          PlainText {
            anchors.centerIn: parent
            text: (tile.appNameText || tile.titleText || "?").slice(0, 1).toUpperCase()
            color: Commons.Color.foreground
            font.pixelSize: Math.max(9, Math.round(parent.width * 0.48))
            font.bold: true
          }
        }
      }
    }

    // Bottom status badges (Floating / Fullscreen / Pinned)
    Row {
      anchors.bottom: parent.bottom
      anchors.right: parent.right
      anchors.margins: Style.space(3)
      spacing: Style.space(2)
      visible: (tile.isFloating || tile.isFullscreen || tile.isPinned) && tile.width >= Style.space(54)

      Rectangle {
        visible: tile.isFloating
        height: Style.space(12)
        width: floatLabel.implicitWidth + Style.space(6)
        radius: tile.microRadius
        color: Util.alpha(Commons.Color.background, 0.85)
        border.width: 1
        border.color: Util.alpha(tile.accentColor, 0.55)

        PlainText {
          id: floatLabel
          anchors.centerIn: parent
          text: tile.strings ? tile.strings.t("badge.floating") : "Float"
          color: tile.accentColor
          font.pixelSize: Math.max(6, Style.font.caption - 3)
          font.bold: true
        }
      }

      Rectangle {
        visible: tile.isFullscreen
        height: Style.space(12)
        width: fullLabel.implicitWidth + Style.space(6)
        radius: tile.microRadius
        color: Util.alpha(Commons.Color.background, 0.85)
        border.width: 1
        border.color: Util.alpha(Commons.Color.accent, 0.65)

        PlainText {
          id: fullLabel
          anchors.centerIn: parent
          text: tile.strings ? tile.strings.t("badge.fullscreen") : "Full"
          color: Commons.Color.accent
          font.pixelSize: Math.max(6, Style.font.caption - 3)
          font.bold: true
        }
      }

      Rectangle {
        visible: tile.isPinned
        height: Style.space(12)
        width: pinGlyph.implicitWidth + Style.space(6)
        radius: tile.microRadius
        color: Util.alpha(Commons.Color.background, 0.85)

        PlainText {
          id: pinGlyph
          anchors.centerIn: parent
          text: "\u{F0403}"
          color: Commons.Color.warning
          font.pixelSize: Math.max(7, Style.font.caption - 2)
        }
      }
    }

    // Accent selection glow overlay
    Rectangle {
      anchors.fill: parent
      radius: parent.radius
      color: Util.alpha(Commons.Color.accent, tile.isSelected ? 0.12 : (tile.filterActive && tile.isMatched ? 0.08 : 0.0))
      visible: tile.isSelected || (tile.filterActive && tile.isMatched)
    }
  }
}
