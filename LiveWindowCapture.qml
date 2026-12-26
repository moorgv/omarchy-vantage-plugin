import QtQuick
import Quickshell.Wayland

// Lazily instantiated only while the overview is open and live capture is active.
// Keeping Quickshell.Wayland isolated here keeps OverviewScene.qml pure QtQuick
// for zero-overhead offscreen tests and deterministic preview rendering.
Item {
  id: captureRoot

  property var captureTarget: null
  property bool captureLive: true
  property int maxPixelWidth: 480
  property int maxPixelHeight: 300
  readonly property bool hasContent: view.hasContent

  ScreencopyView {
    id: view
    anchors.centerIn: parent
    width: Math.min(parent.width, implicitWidth > 0 && implicitHeight > 0 ? parent.height * (implicitWidth / implicitHeight) : parent.width)
    height: Math.min(parent.height, implicitWidth > 0 && implicitHeight > 0 ? parent.width * (implicitHeight / implicitWidth) : parent.height)
    captureSource: captureRoot.captureTarget
    live: captureRoot.captureLive && captureRoot.captureTarget !== null
    paintCursor: false
    constraintSize: Qt.size(
      Math.max(16, Math.min(1280, Math.floor(captureRoot.maxPixelWidth))),
      Math.max(16, Math.min(800, Math.floor(captureRoot.maxPixelHeight)))
    )
  }
}
