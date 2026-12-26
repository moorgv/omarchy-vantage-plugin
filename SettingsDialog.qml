import QtQuick
import qs.Commons
import qs.Commons as Commons
import "OverviewModel.js" as Model

// Lazy-loaded Settings & Global Shortcut Recorder dialog with Hyprland conflict
// warning banner and extra override confirmation modal.
Item {
  id: dialogRoot

  required property var scene
  anchors.fill: parent
  z: 800

  readonly property int surfaceRadius: scene.surfaceRadius
  readonly property int controlRadius: scene.controlRadius
  readonly property int pillRadius: scene.pillRadius
  readonly property var conflicts: scene.draftConflicts || []
  readonly property bool hasConflicts: conflicts.length > 0 && !scene.recordingShortcut && !!scene.draftCombo
  readonly property bool isRtl: LayoutMirroring.enabled

  // Click-outside scrim
  Rectangle {
    anchors.fill: parent
    color: Util.alpha(Commons.Color.menu.scrim, 0.58)

    MouseArea {
      anchors.fill: parent
      onClicked: {
        if (scene.confirmOverrideOpen) scene.cancelConfirmOverride()
        else scene.closeSettings()
      }
    }
  }

  Rectangle {
    id: settingsCard
    anchors.centerIn: parent
    width: Math.min(Style.space(500), parent.width - Style.space(48))
    height: settingsCol.implicitHeight + Style.space(40)
    radius: dialogRoot.surfaceRadius
    color: Util.alpha(Commons.Color.menu.background, 0.98)
    border.width: 1
    border.color: Util.alpha(Commons.Color.foreground, 0.2)
    opacity: 0.0
    scale: 0.96

    Component.onCompleted: {
      opacity = 1.0
      scale = 1.0
    }
    Behavior on opacity { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }

    // Swallow clicks inside card
    MouseArea {
      anchors.fill: parent
      onClicked: {
        if (keyFieldInput.activeFocus) scene.requestKeyFocus()
      }
    }

    Column {
      id: settingsCol
      anchors.fill: parent
      anchors.margins: Style.space(20)
      spacing: Style.space(14)

      // Header
      Item {
        width: parent.width
        height: Style.space(28)

        Row {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(10)

          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(28)
            height: Style.space(28)
            radius: Math.min(width / 2, dialogRoot.pillRadius)
            color: Util.alpha(Commons.Color.accent, 0.18)

            PlainText {
              anchors.centerIn: parent
              text: "\u{F030C}"
              color: Commons.Color.accent
              font.pixelSize: Style.font.subtitle
            }
          }

          PlainText {
            anchors.verticalCenter: parent.verticalCenter
            text: scene.t("settings.title", "Settings")
            color: Commons.Color.foreground
            font.pixelSize: Style.font.title
            font.bold: true
          }
        }

        Rectangle {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(28)
          height: Style.space(28)
          radius: dialogRoot.controlRadius
          color: closeSettingsMouse.containsMouse ? Util.alpha(Commons.Color.foreground, 0.14) : "transparent"

          PlainText {
            anchors.centerIn: parent
            text: "\u{F0156}"
            color: Commons.Color.foreground
            font.pixelSize: Style.font.body
          }

          MouseArea {
            id: closeSettingsMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: scene.closeSettings()
          }
        }
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Util.alpha(Commons.Color.foreground, 0.12)
      }

      // Shortcut section
      Column {
        width: parent.width
        spacing: Style.space(10)

        Item {
          width: parent.width
          height: Style.space(20)

          PlainText {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: scene.t("settings.shortcut", "Global shortcut")
            color: Commons.Color.foreground
            font.pixelSize: Style.font.body
            font.bold: true
          }

          PlainText {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: scene.currentShortcut ? scene.currentShortcut : scene.t("settings.notSet", "Not set")
            color: scene.currentShortcut ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.5)
            font.pixelSize: Style.font.caption
            font.bold: !!scene.currentShortcut
            elide: Text.ElideRight
          }
        }

        // Record bar displaying draft combo
        Row {
          width: parent.width
          spacing: Style.space(8)

          Rectangle {
            width: Math.max(Style.space(120), parent.width - recordBtn.width - Style.space(8))
            height: Style.space(36)
            radius: dialogRoot.controlRadius
            color: scene.recordingShortcut
              ? Util.alpha(Commons.Color.accent, 0.14)
              : (dialogRoot.hasConflicts
                ? Util.alpha(Commons.Color.warning, 0.12)
                : Util.alpha(Commons.Color.foreground, 0.06))
            border.width: (scene.recordingShortcut || dialogRoot.hasConflicts) ? 2 : 1
            border.color: scene.recordingShortcut
              ? Commons.Color.accent
              : (dialogRoot.hasConflicts
                ? Commons.Color.warning
                : Util.alpha(Commons.Color.foreground, 0.16))

            PlainText {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(12)
              anchors.rightMargin: Style.space(12)
              text: scene.recordingShortcut
                ? scene.t("settings.recording", "Press keys… (Esc cancels)")
                : (scene.draftCombo ? scene.draftCombo : scene.t("settings.notSet", "Not set"))
              color: scene.recordingShortcut
                ? Commons.Color.accent
                : (dialogRoot.hasConflicts
                  ? Commons.Color.warning
                  : (scene.draftCombo ? Commons.Color.foreground : Util.alpha(Commons.Color.foreground, 0.45)))
              font.pixelSize: Style.font.bodySmall
              font.bold: scene.recordingShortcut || !!scene.draftCombo
              elide: Text.ElideRight
            }
          }

          Rectangle {
            id: recordBtn
            width: Math.max(Style.space(92), recordLabel.implicitWidth + Style.space(22))
            height: Style.space(36)
            radius: dialogRoot.controlRadius
            color: scene.recordingShortcut
              ? Commons.Color.accent
              : (recordMouse.containsMouse ? Util.alpha(Commons.Color.foreground, 0.14) : Util.alpha(Commons.Color.foreground, 0.08))
            border.width: 1
            border.color: scene.recordingShortcut ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.2)

            PlainText {
              id: recordLabel
              anchors.centerIn: parent
              text: scene.recordingShortcut
                ? scene.t("settings.stop", "Stop")
                : scene.t("settings.record", "Record")
              color: scene.recordingShortcut ? Commons.Color.background : Commons.Color.foreground
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            MouseArea {
              id: recordMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                scene.settingsStatus = ""
                scene.settingsStatusError = false
                scene.recordingShortcut = !scene.recordingShortcut
                scene.requestKeyFocus()
              }
            }
          }
        }

        // Manual modifier toggles + key input (stretches flush right, wraps gracefully when narrow)
        Item {
          id: manualBindContainer
          width: parent.width
          height: manualBindFlow.implicitHeight

          Flow {
            id: manualBindFlow
            width: parent.width
            spacing: Style.space(6)

            Row {
              id: modsRow
              spacing: Style.space(6)

              Repeater {
                model: Model.KEYBIND_MODIFIERS

                Rectangle {
                  required property string modelData
                  readonly property bool activeMod: (scene.draftModifiers || []).indexOf(modelData) >= 0
                  height: Style.space(30)
                  width: modText.implicitWidth + Style.space(16)
                  radius: dialogRoot.controlRadius
                  color: activeMod
                    ? Util.alpha(Commons.Color.accent, 0.22)
                    : Util.alpha(Commons.Color.foreground, 0.05)
                  border.width: 1
                  border.color: activeMod ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.14)

                  PlainText {
                    id: modText
                    anchors.centerIn: parent
                    text: modelData
                    color: activeMod ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.78)
                    font.pixelSize: Style.font.caption
                    font.bold: activeMod
                  }

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: scene.toggleDraftModifier(modelData)
                  }
                }
              }
            }

            Rectangle {
              readonly property real remWidth: manualBindFlow.width - modsRow.width - manualBindFlow.spacing
              height: Style.space(30)
              width: remWidth >= Style.space(90) ? remWidth : manualBindFlow.width
              radius: dialogRoot.controlRadius
              color: Util.alpha(Commons.Color.foreground, keyFieldInput.activeFocus ? 0.11 : 0.06)
              border.width: 1
              border.color: keyFieldInput.activeFocus
                ? Commons.Color.accent
                : Util.alpha(Commons.Color.foreground, 0.16)

              PlainText {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                visible: !keyFieldInput.text && !keyFieldInput.activeFocus
                text: scene.t("settings.keyPlaceholder", "Key (e.g. O, TAB, F12)")
                color: Util.alpha(Commons.Color.foreground, 0.4)
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }

              TextInput {
                id: keyFieldInput
                anchors.fill: parent
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                verticalAlignment: TextInput.AlignVCenter
                color: Commons.Color.foreground
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
                maximumLength: 16
                selectByMouse: true
                Component.onCompleted: text = scene.draftKey
                Connections {
                  target: scene
                  function onDraftKeyChanged() {
                    if (!keyFieldInput.activeFocus && keyFieldInput.text !== scene.draftKey) {
                      keyFieldInput.text = scene.draftKey
                    }
                  }
                }
                onActiveFocusChanged: {
                  if (activeFocus && scene.recordingShortcut) {
                    scene.recordingShortcut = false
                  }
                }
                onTextEdited: {
                  scene.recordingShortcut = false
                  scene.draftKey = text
                  scene.settingsStatus = ""
                  scene.settingsStatusError = false
                }
                onAccepted: {
                  scene.requestKeyFocus()
                  scene.saveDraftShortcut()
                }
                Keys.onEscapePressed: scene.requestKeyFocus()
              }
            }
          }
        }

        // Inline Hyprland keybind conflict warning banner
        Rectangle {
          id: conflictBanner
          width: parent.width
          height: conflictCol.implicitHeight + Style.space(20)
          visible: dialogRoot.hasConflicts
          radius: dialogRoot.controlRadius
          color: Util.alpha(Commons.Color.warning, 0.12)
          border.width: 1
          border.color: Util.alpha(Commons.Color.warning, 0.72)

          Column {
            id: conflictCol
            anchors.fill: parent
            anchors.margins: Style.space(10)
            spacing: Style.space(5)

            Row {
              width: parent.width
              spacing: Style.space(6)

              PlainText {
                anchors.verticalCenter: parent.verticalCenter
                text: "\u{F0026}"
                color: Commons.Color.warning
                font.pixelSize: Style.font.bodySmall
              }

              PlainText {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, parent.width - Style.space(22))
                text: scene.t("settings.conflictTitle", "Already in use in Hyprland")
                color: Commons.Color.warning
                font.pixelSize: Style.font.caption
                font.bold: true
                elide: Text.ElideRight
              }
            }

            Repeater {
              model: dialogRoot.conflicts.slice(0, 4)

              PlainText {
                required property var modelData
                width: parent.width
                text: {
                  var label = modelData.description
                    ? modelData.description
                    : (modelData.dispatcher || scene.t("settings.conflictUnknown", "Existing Hyprland binding"))
                  return "• " + modelData.combo + " — " + label
                }
                color: Commons.Color.foreground
                font.pixelSize: Style.font.caption - 1
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
              }
            }

            PlainText {
              width: parent.width
              text: scene.t("settings.conflictHint", "Saving will disable the existing binding(s) below and assign this shortcut to Vantage.")
              color: Util.alpha(Commons.Color.foreground, 0.76)
              font.pixelSize: Style.font.caption - 2
              wrapMode: Text.WordWrap
            }
          }
        }

        // Quick presets (defaulting to conflict-free Omarchy combos)
        Flow {
          width: parent.width
          spacing: Style.space(6)

          Repeater {
            model: ["SUPER + ALT + O", "SUPER + SHIFT + O", "ALT + GRAVE", "SUPER + F12", "F12"]

            Rectangle {
              required property string modelData
              readonly property bool isSelectedPreset: scene.draftCombo === modelData
              height: Style.space(22)
              width: presetText.implicitWidth + Style.space(12)
              radius: Math.min(height / 2, dialogRoot.pillRadius)
              color: isSelectedPreset
                ? Util.alpha(Commons.Color.accent, 0.2)
                : (presetMouse.containsMouse ? Util.alpha(Commons.Color.foreground, 0.1) : Util.alpha(Commons.Color.foreground, 0.04))
              border.width: 1
              border.color: isSelectedPreset ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.1)

              PlainText {
                id: presetText
                anchors.centerIn: parent
                text: modelData
                color: isSelectedPreset ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.72)
                font.pixelSize: Style.font.caption - 2
              }

              MouseArea {
                id: presetMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: scene.applyPresetCombo(modelData)
              }
            }
          }
        }

        PlainText {
          width: parent.width
          text: scene.settingsStatus
            ? scene.settingsStatus
            : scene.t("settings.shortcutHint", "Saved to ~/.config/hypr/bindings.lua and reloaded live")
          color: scene.settingsStatus
            ? (scene.settingsStatusError ? Commons.Color.urgent : Commons.Color.accent)
            : Util.alpha(Commons.Color.foreground, 0.48)
          font.pixelSize: Style.font.caption - 1
          elide: Text.ElideRight
        }
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Util.alpha(Commons.Color.foreground, 0.12)
      }

      // Default View section
      Item {
        width: parent.width
        height: Style.space(30)

        PlainText {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          text: scene.t("settings.defaultView", "Default view")
          color: Commons.Color.foreground
          font.pixelSize: Style.font.body
          font.bold: true
        }

        Rectangle {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          height: Style.space(30)
          width: defScopeRow.implicitWidth + Style.space(6)
          radius: Math.min(height / 2, dialogRoot.pillRadius)
          color: Util.alpha(Commons.Color.foreground, 0.06)
          border.width: 1
          border.color: Util.alpha(Commons.Color.foreground, 0.12)

          Row {
            id: defScopeRow
            anchors.centerIn: parent
            spacing: Style.space(2)

            Rectangle {
              height: Style.space(24)
              width: defActiveLbl.implicitWidth + Style.space(16)
              radius: Math.min(height / 2, dialogRoot.pillRadius)
              color: scene.defaultScope === "active" ? Commons.Color.accent : "transparent"

              PlainText {
                id: defActiveLbl
                anchors.centerIn: parent
                text: scene.t("scope.active", "Active")
                color: scene.defaultScope === "active" ? Commons.Color.background : Util.alpha(Commons.Color.foreground, 0.78)
                font.pixelSize: Style.font.caption
                font.bold: scene.defaultScope === "active"
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  scene.defaultScope = "active"
                  scene.saveDefaultScopeRequested("active")
                }
              }
            }

            Rectangle {
              height: Style.space(24)
              width: defAllLbl.implicitWidth + Style.space(16)
              radius: Math.min(height / 2, dialogRoot.pillRadius)
              color: scene.defaultScope === "all" ? Commons.Color.accent : "transparent"

              PlainText {
                id: defAllLbl
                anchors.centerIn: parent
                text: scene.t("scope.all", "All")
                color: scene.defaultScope === "all" ? Commons.Color.background : Util.alpha(Commons.Color.foreground, 0.78)
                font.pixelSize: Style.font.caption
                font.bold: scene.defaultScope === "all"
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  scene.defaultScope = "all"
                  scene.saveDefaultScopeRequested("all")
                }
              }
            }
          }
        }
      }

      // Footer actions
      Item {
        width: parent.width
        height: Style.space(34)

        Rectangle {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          height: Style.space(34)
          width: clearLbl.implicitWidth + Style.space(24)
          radius: dialogRoot.controlRadius
          color: clearScMouse.containsMouse ? Util.alpha(Commons.Color.urgent, 0.16) : Util.alpha(Commons.Color.foreground, 0.05)
          border.width: 1
          border.color: clearScMouse.containsMouse ? Commons.Color.urgent : Util.alpha(Commons.Color.foreground, 0.16)

          PlainText {
            id: clearLbl
            anchors.centerIn: parent
            text: scene.t("settings.clear", "Clear")
            color: clearScMouse.containsMouse ? Commons.Color.urgent : Commons.Color.foreground
            font.pixelSize: Style.font.caption
            font.bold: true
          }

          MouseArea {
            id: clearScMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: scene.clearSavedShortcut()
          }
        }

        Rectangle {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          height: Style.space(34)
          width: saveLbl.implicitWidth + Style.space(28)
          radius: dialogRoot.controlRadius
          color: scene.draftCombo
            ? (dialogRoot.hasConflicts
              ? (saveScMouse.containsMouse ? Util.mix(Commons.Color.warning, Commons.Color.foreground, 0.12) : Commons.Color.warning)
              : (saveScMouse.containsMouse ? Util.mix(Commons.Color.accent, Commons.Color.foreground, 0.12) : Commons.Color.accent))
            : Util.alpha(Commons.Color.foreground, 0.12)

          PlainText {
            id: saveLbl
            anchors.centerIn: parent
            text: scene.t("settings.save", "Save & Apply")
            color: scene.draftCombo ? Commons.Color.background : Util.alpha(Commons.Color.foreground, 0.45)
            font.pixelSize: Style.font.caption
            font.bold: true
          }

          MouseArea {
            id: saveScMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: scene.draftCombo ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: scene.saveDraftShortcut()
          }
        }
      }
    }
  }

  // Extra confirmation popup modal when saving a conflicting keybind
  Item {
    id: confirmOverlay
    anchors.fill: parent
    z: 900
    visible: scene.confirmOverrideOpen

    Rectangle {
      anchors.fill: parent
      color: Util.alpha(Commons.Color.menu.scrim, 0.72)

      MouseArea {
        anchors.fill: parent
        onClicked: scene.cancelConfirmOverride()
      }
    }

    Rectangle {
      id: confirmCard
      anchors.centerIn: parent
      width: Math.min(Style.space(440), parent.width - Style.space(56))
      height: confirmCol.implicitHeight + Style.space(40)
      radius: dialogRoot.surfaceRadius
      color: Qt.rgba(Commons.Color.menu.background.r, Commons.Color.menu.background.g, Commons.Color.menu.background.b, 1.0)
      border.width: 2
      border.color: Commons.Color.warning

      // Swallow clicks inside modal card
      MouseArea { anchors.fill: parent }

      Column {
        id: confirmCol
        anchors.fill: parent
        anchors.margins: Style.space(20)
        spacing: Style.space(14)

        Row {
          width: parent.width
          spacing: Style.space(10)

          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(32)
            height: Style.space(32)
            radius: Math.min(width / 2, dialogRoot.pillRadius)
            color: Util.alpha(Commons.Color.warning, 0.18)
            border.width: 1
            border.color: Util.alpha(Commons.Color.warning, 0.6)

            PlainText {
              anchors.centerIn: parent
              text: "\u{F0026}"
              color: Commons.Color.warning
              font.pixelSize: Style.font.title
            }
          }

          PlainText {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, parent.width - Style.space(42))
            text: scene.t("settings.confirmTitle", "Replace existing shortcut?")
            color: Commons.Color.foreground
            font.pixelSize: Style.font.title
            font.bold: true
            wrapMode: Text.WordWrap
          }
        }

        PlainText {
          width: parent.width
          text: scene.t("settings.confirmBody", "%1 is already bound in Hyprland. Continuing will disable the old binding(s) and take over the shortcut for Vantage.").arg(scene.pendingOverrideCombo)
          color: Util.alpha(Commons.Color.foreground, 0.88)
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
        }

        // List every conflicting binding clearly
        Rectangle {
          width: parent.width
          height: confirmListCol.implicitHeight + Style.space(20)
          radius: dialogRoot.controlRadius
          color: Util.alpha(Commons.Color.warning, 0.10)
          border.width: 1
          border.color: Util.alpha(Commons.Color.warning, 0.45)

          Column {
            id: confirmListCol
            anchors.fill: parent
            anchors.margins: Style.space(10)
            spacing: Style.space(5)

            Repeater {
              model: scene.pendingOverrideConflicts || []

              PlainText {
                required property var modelData
                width: parent.width
                text: {
                  var label = modelData.description
                    ? modelData.description
                    : (modelData.dispatcher || scene.t("settings.conflictUnknown", "Existing Hyprland binding"))
                  return "• " + modelData.combo + " — " + label
                }
                color: Commons.Color.foreground
                font.pixelSize: Style.font.caption
                font.bold: true
                wrapMode: Text.WordWrap
              }
            }
          }
        }

        PlainText {
          width: parent.width
          text: scene.t("settings.confirmRestoreHint", "You can restore the old shortcut anytime by clicking Clear in Settings.")
          color: Util.alpha(Commons.Color.foreground, 0.62)
          font.pixelSize: Style.font.caption - 1
          wrapMode: Text.WordWrap
        }

        Row {
          anchors.right: parent.right
          spacing: Style.space(10)

          // Cancel (index 0, default)
          Rectangle {
            readonly property bool focusedBtn: scene.confirmSelectedIndex === 0
            height: Style.space(34)
            width: cancelBtnLbl.implicitWidth + Style.space(26)
            radius: dialogRoot.controlRadius
            color: cancelBtnMouse.containsMouse
              ? Util.alpha(Commons.Color.foreground, 0.16)
              : Util.alpha(Commons.Color.foreground, 0.08)
            border.width: focusedBtn ? 2 : 1
            border.color: focusedBtn ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.22)

            PlainText {
              id: cancelBtnLbl
              anchors.centerIn: parent
              text: scene.t("settings.confirmCancel", "Cancel")
              color: Commons.Color.foreground
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            MouseArea {
              id: cancelBtnMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: scene.cancelConfirmOverride()
            }
          }

          // Replace & Save (index 1, warning fill)
          Rectangle {
            readonly property bool focusedBtn: scene.confirmSelectedIndex === 1
            height: Style.space(34)
            width: replaceBtnLbl.implicitWidth + Style.space(26)
            radius: dialogRoot.controlRadius
            color: replaceBtnMouse.containsMouse
              ? Util.mix(Commons.Color.warning, Commons.Color.foreground, 0.12)
              : Commons.Color.warning
            border.width: focusedBtn ? 2 : 0
            border.color: Commons.Color.foreground

            PlainText {
              id: replaceBtnLbl
              anchors.centerIn: parent
              text: scene.t("settings.confirmReplace", "Replace & Save")
              color: Commons.Color.background
              font.pixelSize: Style.font.caption
              font.bold: true
            }

            MouseArea {
              id: replaceBtnMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: scene.confirmReplaceSave()
            }
          }
        }
      }
    }
  }
}
