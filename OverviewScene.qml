import QtQuick
import qs.Commons
import qs.Commons as Commons
import "OverviewModel.js" as Model

// Pure QtQuick interactive spatial overview scene.
// Runs identically inside OverlayWindow (Overview.qml) and offscreen test/preview runners.
Item {
  id: scene

  property bool shown: false
  property string scope: "active" // "active" | "all"
  property string filterQuery: ""
  property string wallpaperUrl: ""
  property bool liveCaptureEnabled: false
  property var snapshot: Model.createDemoSnapshot()
  property var strings: null

  // Selection state for keyboard navigation
  property int selectedWorkspaceId: -1
  property string selectedWindowAddress: ""

  // Drag-and-drop state
  // { kind: "window" | "workspace", windowData?, cardData?, ghostW, ghostH }
  property var dragState: null
  property real dragX: 0
  property real dragY: 0
  property var _cachedDropTargets: []
  property var activeDropTarget: null
  readonly property bool isDragging: !!scene.dragState

  // Settings & custom keybind state
  property string currentShortcut: ""
  property string currentShortcutDescription: ""
  property string defaultScope: "active"
  property var existingBinds: []
  property bool settingsOpen: false
  property bool recordingShortcut: false
  onRecordingShortcutChanged: scene.recordingChanged(scene.recordingShortcut)
  property var draftModifiers: ["SUPER", "ALT"]
  property string draftKey: "O"
  property string settingsStatus: ""
  property bool settingsStatusError: false
  property bool confirmOverrideOpen: false
  property string pendingOverrideCombo: ""
  property var pendingOverrideConflicts: []
  property int confirmSelectedIndex: 0

  readonly property string draftCombo: {
    var parts = []
    var mods = draftModifiers || []
    for (var i = 0; i < Model.KEYBIND_MODIFIERS.length; i++) {
      var mod = Model.KEYBIND_MODIFIERS[i]
      if (mods.indexOf(mod) >= 0) parts.push(mod)
    }
    var k = Model.normalizeKeyName(draftKey)
    if (k) parts.push(k)
    return Model.normalizeKeybindCombo(parts.join(" + "))
  }
  readonly property var draftConflicts: scene.settingsOpen
    ? Model.findKeybindConflicts(scene.draftCombo, scene.existingBinds, scene.currentShortcut, scene.currentShortcutDescription)
    : []

  LayoutMirroring.enabled: Commons.I18n.rightToLeft
  LayoutMirroring.childrenInherit: true

  // Computed derived layout model — decoupled from filterQuery so typing never
  // tears down Repeaters or live Wayland ScreencopyViews.
  readonly property var layoutData: scene.shown
    ? Model.buildMonitorGroups(
        snapshot ? snapshot.monitors : [],
        snapshot ? snapshot.workspaces : [],
        snapshot ? snapshot.windows : [],
        snapshot ? snapshot.blocks : {},
        { scope: scene.scope, filter: "" }
      )
    : ({ groups: [], specials: [], scope: scene.scope, filter: "", totalWorkspaces: 0, totalWindows: 0, matchCount: 0, firstMatch: null })
  readonly property bool filterActive: scene.filterQuery.trim().length > 0
  readonly property var filterResult: (scene.shown && scene.filterActive)
    ? Model.filterSummary(scene.layoutData.groups, scene.layoutData.specials, scene.filterQuery)
    : ({ count: scene.layoutData.totalWindows, first: null, matchedMap: ({}), hasQuery: false })
  readonly property int displayMatchCount: scene.filterActive ? scene.filterResult.count : scene.layoutData.totalWindows
  readonly property bool isDraggingWindow: !!scene.dragState && scene.dragState.kind === "window"
  readonly property bool isDraggingWorkspace: !!scene.dragState && scene.dragState.kind === "workspace"
  readonly property int cardRadius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius + 2, 16) : 0
  readonly property int surfaceRadius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, 12) : 0
  readonly property int controlRadius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, 10) : 0
  readonly property int pillRadius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius * 2, 999) : 0

  signal closeRequested()
  signal focusWorkspaceRequested(int workspaceId, string monitorName, int monitorBlock)
  signal focusWindowRequested(var windowData)
  signal moveWindowRequested(string address, int targetWorkspaceId, string targetSpecialName)
  signal swapWorkspacesRequested(int wsIdA, int wsIdB)
  signal toggleFloatRequested(var windowData)
  signal closeWindowRequested(var windowData)
  signal toggleSpecialRequested(string specialName)
  signal settingsOpened()
  signal saveShortcutRequested(string combo, var extraUnbinds)
  signal clearShortcutRequested()
  signal saveDefaultScopeRequested(string scope)
  signal recordingChanged(bool active)

  function projectWindowRect(win, monitor, cw, ch, padding) {
    return Model.projectWindowRect(win, monitor, cw, ch, padding)
  }

  function isWindowMatched(win) {
    if (!scene.filterActive) return true
    if (!win || !win.address) return false
    return scene.filterResult.matchedMap[win.address] === true
  }

  function requestKeyFocus() {
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function notifySaveSuccess(combo) {
    scene.settingsStatus = combo
      ? scene.t("settings.saved", "Saved & reloaded")
      : scene.t("settings.cleared", "Shortcut removed")
    scene.settingsStatusError = false
  }

  function notifyManualShortcutNotice() {
    scene.settingsStatus = scene.t("settings.manualShortcutUntouched", "Manual binding in bindings.lua left untouched")
    scene.settingsStatusError = false
  }

  function notifySaveError(message) {
    scene.settingsStatus = scene.t("settings.saveFailed", "Could not save: %1").arg(String(message || "error"))
    scene.settingsStatusError = true
  }

  function openSettings() {
    var parts = Model.parseKeybindParts(scene.currentShortcut || "SUPER + ALT + O")
    scene.draftModifiers = parts.modifiers.slice()
    scene.draftKey = parts.key || "O"
    scene.recordingShortcut = false
    scene.confirmOverrideOpen = false
    scene.pendingOverrideCombo = ""
    scene.pendingOverrideConflicts = []
    scene.confirmSelectedIndex = 0
    scene.settingsStatus = ""
    scene.settingsStatusError = false
    scene.settingsOpen = true
    scene.settingsOpened()
    scene.requestKeyFocus()
  }

  function closeSettings() {
    scene.recordingShortcut = false
    scene.confirmOverrideOpen = false
    scene.pendingOverrideCombo = ""
    scene.pendingOverrideConflicts = []
    scene.settingsOpen = false
    scene.requestKeyFocus()
  }

  function toggleDraftModifier(modName) {
    scene.recordingShortcut = false
    var next = (scene.draftModifiers || []).slice()
    var idx = next.indexOf(modName)
    if (idx >= 0) next.splice(idx, 1)
    else next.push(modName)
    scene.draftModifiers = next
    scene.settingsStatus = ""
    scene.settingsStatusError = false
  }

  function applyPresetCombo(combo) {
    var parts = Model.parseKeybindParts(combo)
    scene.draftModifiers = parts.modifiers.slice()
    scene.draftKey = parts.key
    scene.recordingShortcut = false
    scene.settingsStatus = ""
    scene.settingsStatusError = false
  }

  function saveDraftShortcut() {
    var normalized = scene.draftCombo
    if (!normalized) {
      scene.settingsStatus = scene.t("settings.invalidCombo", "Add a modifier + valid key (or F1–F12)")
      scene.settingsStatusError = true
      return
    }
    scene.recordingShortcut = false
    scene.settingsStatus = ""
    scene.settingsStatusError = false
    var conflicts = scene.draftConflicts || []
    if (conflicts.length > 0) {
      scene.pendingOverrideCombo = normalized
      scene.pendingOverrideConflicts = conflicts.slice()
      scene.confirmSelectedIndex = 0
      scene.confirmOverrideOpen = true
      scene.requestKeyFocus()
      return
    }
    scene.saveShortcutRequested(normalized, [])
  }

  function cancelConfirmOverride() {
    scene.confirmOverrideOpen = false
    scene.pendingOverrideCombo = ""
    scene.pendingOverrideConflicts = []
    scene.confirmSelectedIndex = 0
    scene.requestKeyFocus()
  }

  function confirmReplaceSave() {
    var combo = scene.pendingOverrideCombo
    var conflicts = scene.pendingOverrideConflicts || []
    var unbinds = []
    for (var i = 0; i < conflicts.length; i++) {
      if (conflicts[i] && conflicts[i].unbindCombo) unbinds.push(conflicts[i].unbindCombo)
    }
    scene.confirmOverrideOpen = false
    scene.pendingOverrideCombo = ""
    scene.pendingOverrideConflicts = []
    scene.confirmSelectedIndex = 0
    if (combo) scene.saveShortcutRequested(combo, unbinds)
    scene.requestKeyFocus()
  }

  function clearSavedShortcut() {
    scene.recordingShortcut = false
    scene.confirmOverrideOpen = false
    scene.settingsStatus = ""
    scene.settingsStatusError = false
    scene.clearShortcutRequested()
  }

  function t(key, fallback) {
    return scene.strings ? scene.strings.t(key) : fallback
  }

  // Ensure initial keyboard focus lands nicely on open
  function prepareOpen(requestedScope) {
    if (requestedScope === "all" || requestedScope === "active") {
      scene.scope = requestedScope
    }
    scene.filterQuery = ""
    scene.dragState = null
    scene._cachedDropTargets = []
    scene.activeDropTarget = null
    scene.settingsOpen = false
    scene.confirmOverrideOpen = false
    scene.recordingShortcut = false
    scene.settingsStatus = ""
    var groups = scene.layoutData.groups || []
    if (groups.length > 0) {
      scene.selectedWorkspaceId = groups[0].activeWorkspaceId
      var cards = groups[0].cards || []
      var activeCard = null
      for (var i = 0; i < cards.length; i++) {
        if (cards[i].id === scene.selectedWorkspaceId) { activeCard = cards[i]; break }
      }
      if (activeCard && activeCard.windows && activeCard.windows.length > 0) {
        scene.selectedWindowAddress = activeCard.windows[activeCard.windows.length - 1].address
      } else {
        scene.selectedWindowAddress = ""
      }
    }
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  // Programmatic API for tests & real-QML preview animation
  function setScope(nextScope) {
    scene.scope = nextScope === "all" ? "all" : "active"
  }

  function setFilter(nextFilter) {
    scene.filterQuery = Model.normalizeFilter(nextFilter)
  }

  function startSyntheticDrag(address, rx, ry, gw, gh) {
    var wins = (scene.snapshot && scene.snapshot.windows) ? scene.snapshot.windows : []
    for (var i = 0; i < wins.length; i++) {
      if (Model.normalizeAddress(wins[i].address) === Model.normalizeAddress(address)) {
        scene.dragX = rx
        scene.dragY = ry
        scene.dragState = {
          kind: "window",
          windowData: wins[i],
          ghostW: gw || 180,
          ghostH: gh || 110
        }
        scene._cachedDropTargets = scene.collectDropTargets()
        scene.updateDropTarget(rx, ry)
        return true
      }
    }
    return false
  }

  function updateSyntheticDrag(rx, ry) {
    if (!scene.dragState) return
    scene.dragX = rx
    scene.dragY = ry
    scene.updateDropTarget(rx, ry)
  }

  function finishSyntheticDrag() {
    if (!scene.dragState) return
    scene.completeDrag(scene.dragX, scene.dragY)
  }

  function owningGroupForWindow(windowData) {
    var groups = scene.layoutData.groups || []
    if (groups.length === 0) return null
    if (windowData && windowData.workspaceId > 0) {
      var wsBlock = Model.blockOf(windowData.workspaceId)
      for (var i = 0; i < groups.length; i++) {
        if (groups[i].block === wsBlock) return groups[i]
      }
    }
    return groups[0]
  }

  function owningGroupForWorkspace(wsId) {
    var groups = scene.layoutData.groups || []
    if (groups.length === 0) return null
    for (var gi = 0; gi < groups.length; gi++) {
      var cards = groups[gi].cards || []
      for (var ci = 0; ci < cards.length; ci++) {
        if (cards[ci].id === wsId) return groups[gi]
      }
    }
    return groups[0]
  }

  function collectDropTargets() {
    var targets = []

    // Workspace cards across all monitor groups
    for (var gi = 0; gi < monitorRepeater.count; gi++) {
      var monSection = monitorRepeater.itemAt(gi)
      if (!monSection) continue
      var wsTargets = monSection.getCardDropTargets()
      for (var ti = 0; ti < wsTargets.length; ti++) targets.push(wsTargets[ti])
    }

    // Bottom action dock drop zones (only while dragging a window)
    if (scene.isDraggingWindow) {
      var sRect = scratchpadZone.mapToItem(scene, 0, 0, scratchpadZone.width, scratchpadZone.height)
      targets.push({
        kind: "scratchpad",
        specialName: "special:scratchpad",
        id: -99,
        x: sRect.x,
        y: sRect.y,
        width: sRect.width,
        height: sRect.height,
        priority: 30
      })

      var nRect = newWsZone.mapToItem(scene, 0, 0, newWsZone.width, newWsZone.height)
      var ownerGrp = scene.owningGroupForWindow(scene.dragState ? scene.dragState.windowData : null)
      var nextId = ownerGrp ? ownerGrp.nextFreeId : -1
      if (nextId > 0) {
        targets.push({
          kind: "new-workspace",
          id: nextId,
          slot: ownerGrp.nextFreeSlot,
          monitorName: ownerGrp.name,
          x: nRect.x,
          y: nRect.y,
          width: nRect.width,
          height: nRect.height,
          priority: 30
        })
      }

      var cRect = closeZone.mapToItem(scene, 0, 0, closeZone.width, closeZone.height)
      targets.push({
        kind: "close",
        id: -1,
        x: cRect.x,
        y: cRect.y,
        width: cRect.width,
        height: cRect.height,
        priority: 35
      })
    }

    if (scene.isDraggingWorkspace && scene.dragState && scene.dragState.cardData) {
      var srcId = scene.dragState.cardData.id
      targets = targets.filter(function(t) { return t.kind === "workspace" && t.id !== srcId })
    }

    return targets
  }

  function sameDropTarget(a, b) {
    if (!a && !b) return true
    if (!a || !b) return false
    return a.kind === b.kind && a.id === b.id && a.specialName === b.specialName
  }

  function updateDropTarget(rx, ry) {
    if (!scene.dragState) {
      if (scene.activeDropTarget !== null) scene.activeDropTarget = null
      return
    }
    var targets = scene._cachedDropTargets
    if (!targets || targets.length === 0) {
      targets = scene.collectDropTargets()
      scene._cachedDropTargets = targets
    }
    var next = Model.findDropTarget(rx, ry, targets)
    if (!scene.sameDropTarget(scene.activeDropTarget, next)) {
      scene.activeDropTarget = next
    }
  }

  function completeDrag(rx, ry) {
    var ds = scene.dragState
    if (!ds) return
    scene.updateDropTarget(rx, ry)
    var target = scene.activeDropTarget

    scene.dragState = null
    scene._cachedDropTargets = []
    scene.activeDropTarget = null

    if (!target) return

    if (ds.kind === "window" && ds.windowData) {
      var addr = ds.windowData.address
      // Guard against stale drag if window closed mid-drag
      if (!scene.findWindowByAddress(addr)) return
      if (target.kind === "close") {
        scene.closeWindowRequested(ds.windowData)
      } else if (target.kind === "scratchpad") {
        scene.moveWindowRequested(addr, -1, target.specialName || "special:scratchpad")
      } else if (target.kind === "workspace" || target.kind === "new-workspace") {
        if (target.id !== ds.windowData.workspaceId && target.id > 0) {
          scene.moveWindowRequested(addr, target.id, "")
        }
      }
    } else if (ds.kind === "workspace" && ds.cardData && target.kind === "workspace") {
      if (target.id !== ds.cardData.id && target.id > 0 && ds.cardData.id > 0) {
        scene.swapWorkspacesRequested(ds.cardData.id, target.id)
      }
    }
  }

  function cancelDrag() {
    scene.dragState = null
    scene._cachedDropTargets = []
    scene.activeDropTarget = null
  }

  // Flat list of visible cards with grid column info for 2D keyboard navigation
  function flatCards() {
    var out = []
    var groups = scene.layoutData.groups || []
    for (var gi = 0; gi < groups.length; gi++) {
      var monItem = gi < monitorRepeater.count ? monitorRepeater.itemAt(gi) : null
      var cols = (monItem && monItem.gridMetrics && monItem.gridMetrics.columns > 0) ? monItem.gridMetrics.columns : 1
      var cards = groups[gi].cards || []
      for (var ci = 0; ci < cards.length; ci++) {
        out.push({ card: cards[ci], cols: cols, groupIdx: gi, indexInGroup: ci, groupCount: cards.length })
      }
    }
    return out
  }

  function findWindowByAddress(addr) {
    var entries = scene.flatCards()
    for (var ci = 0; ci < entries.length; ci++) {
      var wins = entries[ci].card.windows || []
      for (var wi = 0; wi < wins.length; wi++) {
        if (wins[wi].address === addr) return wins[wi]
      }
    }
    var specs = scene.layoutData.specials || []
    for (var si = 0; si < specs.length; si++) {
      var swins = specs[si].windows || []
      for (var swi = 0; swi < swins.length; swi++) {
        if (swins[swi].address === addr) return swins[swi]
      }
    }
    return null
  }

  function moveSelection(dx, dy) {
    var entries = scene.flatCards()
    if (entries.length === 0) return
    var curIdx = 0
    for (var i = 0; i < entries.length; i++) {
      if (entries[i].card.id === scene.selectedWorkspaceId) { curIdx = i; break }
    }
    var step = dx !== 0 ? dx : (dy * entries[curIdx].cols)
    var nextIdx = Model.clamp(curIdx + step, 0, entries.length - 1)
    var card = entries[nextIdx].card
    scene.selectedWorkspaceId = card.id
    if (card.windows && card.windows.length > 0) {
      scene.selectedWindowAddress = card.windows[card.windows.length - 1].address
    } else {
      scene.selectedWindowAddress = ""
    }
  }

  function handleSlotShortcut(slotNum, sendWindow) {
    var owner = scene.selectedWorkspaceId > 0
      ? scene.owningGroupForWorkspace(scene.selectedWorkspaceId)
      : (scene.layoutData.groups && scene.layoutData.groups.length > 0 ? scene.layoutData.groups[0] : null)
    if (!owner) return
    var targetId = owner.block * Model.SLOTS + slotNum
    if (sendWindow && scene.selectedWindowAddress) {
      scene.moveWindowRequested(scene.selectedWindowAddress, targetId, "")
    } else {
      scene.focusWorkspaceRequested(targetId, owner.name, owner.block)
    }
  }

  // Animated presentation container
  Item {
    id: contentRoot
    anchors.fill: parent
    opacity: scene.shown ? 1.0 : 0.0
    scale: scene.shown ? 1.0 : 0.96

    Behavior on opacity {
      NumberAnimation {
        duration: Style.duration(scene.shown ? 180 : 120)
        easing.type: Easing.OutCubic
      }
    }
    Behavior on scale {
      NumberAnimation {
        duration: Style.duration(scene.shown ? 180 : 120)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }

    // Dimmed desktop scrim (click outside cards closes overview)
    Rectangle {
      anchors.fill: parent
      color: Util.alpha(Commons.Color.menu.scrim, 0.72)

      MouseArea {
        anchors.fill: parent
        onClicked: scene.closeRequested()
      }
    }

    // Top HUD floating bar — positioned cleanly below the top bar with uniform padding on all 4 sides
    Rectangle {
      id: hudBar
      readonly property int hudPad: Style.space(10)
      readonly property int hudControlHeight: Math.max(Style.space(32), brandCol.implicitHeight)
      anchors.top: parent.top
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.topMargin: Style.bar.sizeHorizontal + Style.space(14)
      height: hudControlHeight + hudPad * 2
      width: Math.min(parent.width - Style.space(40), hudRow.implicitWidth + hudPad * 2)
      radius: Math.min(height / 2, scene.pillRadius)
      color: Util.alpha(Commons.Color.menu.background, 0.96)
      border.width: 1
      border.color: Util.alpha(Commons.Color.foreground, 0.16)
      z: 50

      Row {
        id: hudRow
        anchors.centerIn: parent
        spacing: Style.space(12)

        // Brand + summary
        Row {
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(10)

          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: hudBar.hudControlHeight
            height: hudBar.hudControlHeight
            radius: Math.min(width / 2, scene.pillRadius)
            color: Util.alpha(Commons.Color.accent, 0.18)

            PlainText {
              anchors.centerIn: parent
              text: "\u{F056E}"
              color: Commons.Color.accent
              font.pixelSize: Style.font.title
            }
          }

          Column {
            id: brandCol
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            PlainText {
              text: scene.t("title", "Vantage")
              color: Commons.Color.foreground
              font.pixelSize: Style.font.subtitle
              font.bold: true
              lineHeight: 1.05
            }

            PlainText {
              text: scene.strings
                ? scene.strings.t("summary.line")
                    .arg(scene.strings.tn("workspaceCount", scene.layoutData.totalWorkspaces).arg(Commons.I18n.formatNumber(scene.layoutData.totalWorkspaces)))
                    .arg(scene.strings.tn("windowCount", scene.layoutData.totalWindows).arg(Commons.I18n.formatNumber(scene.layoutData.totalWindows)))
                : (scene.layoutData.totalWorkspaces + " ws · " + scene.layoutData.totalWindows + " win")
              color: Util.alpha(Commons.Color.foreground, 0.62)
              font.pixelSize: Style.font.caption - 1
              lineHeight: 1.05
            }
          }
        }

        // Divider
        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: 1
          height: Math.round(hudBar.hudControlHeight * 0.65)
          color: Util.alpha(Commons.Color.foreground, 0.14)
        }

        // Live type-to-filter search pill
        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: Math.max(Style.space(200), Math.min(Style.space(280), scene.width * 0.24))
          height: hudBar.hudControlHeight
          radius: Math.min(height / 2, scene.pillRadius)
          color: Util.alpha(Commons.Color.foreground, scene.filterActive ? 0.11 : 0.06)
          border.width: 1
          border.color: scene.filterActive
            ? Util.alpha(Commons.Color.accent, 0.72)
            : Util.alpha(Commons.Color.foreground, 0.12)

          Row {
            anchors.fill: parent
            anchors.leftMargin: Style.space(10)
            anchors.rightMargin: Style.space(8)
            spacing: Style.space(6)

            PlainText {
              anchors.verticalCenter: parent.verticalCenter
              text: "\u{F0349}"
              color: scene.filterActive ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.55)
              font.pixelSize: Style.font.bodySmall
            }

            PlainText {
              anchors.verticalCenter: parent.verticalCenter
              width: Math.max(0, parent.width - Style.space(26) - (matchPill.visible ? matchPill.width + Style.space(6) : 0) - (clearBtn.visible ? clearBtn.width + Style.space(4) : 0))
              text: scene.filterQuery.length > 0 ? scene.filterQuery : scene.t("search.placeholder", "Type to filter windows…")
              color: scene.filterQuery.length > 0 ? Commons.Color.foreground : Util.alpha(Commons.Color.foreground, 0.45)
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }

            Rectangle {
              id: matchPill
              anchors.verticalCenter: parent.verticalCenter
              visible: scene.filterActive
              height: Style.space(18)
              width: matchText.implicitWidth + Style.space(10)
              radius: Math.min(height / 2, scene.pillRadius)
              color: scene.displayMatchCount > 0
                ? Util.alpha(Commons.Color.accent, 0.22)
                : Util.alpha(Commons.Color.urgent, 0.22)

              PlainText {
                id: matchText
                anchors.centerIn: parent
                text: Commons.I18n.formatNumber(scene.displayMatchCount)
                color: scene.displayMatchCount > 0 ? Commons.Color.accent : Commons.Color.urgent
                font.pixelSize: Style.font.caption - 1
                font.bold: true
              }
            }

            PlainText {
              id: clearBtn
              anchors.verticalCenter: parent.verticalCenter
              visible: scene.filterActive
              text: "\u{F0156}"
              color: clearMouse.containsMouse ? Commons.Color.foreground : Util.alpha(Commons.Color.foreground, 0.55)
              font.pixelSize: Style.font.caption

              MouseArea {
                id: clearMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: scene.filterQuery = ""
              }
            }
          }
        }

        // Scope segmented toggle (Active | All)
        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          height: hudBar.hudControlHeight
          width: scopeRow.implicitWidth + Style.space(6)
          radius: Math.min(height / 2, scene.pillRadius)
          color: Util.alpha(Commons.Color.foreground, 0.06)
          border.width: 1
          border.color: Util.alpha(Commons.Color.foreground, 0.1)

          Row {
            id: scopeRow
            anchors.centerIn: parent
            spacing: Style.space(2)

            Rectangle {
              height: hudBar.hudControlHeight - Style.space(6)
              width: activeLabel.implicitWidth + Style.space(20)
              radius: Math.min(height / 2, scene.pillRadius)
              color: scene.scope === "active" ? Commons.Color.accent : "transparent"
              Behavior on color { ColorAnimation { duration: Style.duration(120) } }

              PlainText {
                id: activeLabel
                anchors.centerIn: parent
                text: scene.t("scope.active", "Active")
                color: scene.scope === "active" ? Commons.Color.background : Util.alpha(Commons.Color.foreground, 0.78)
                font.pixelSize: Style.font.caption
                font.bold: scene.scope === "active"
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: scene.scope = "active"
              }
            }

            Rectangle {
              height: hudBar.hudControlHeight - Style.space(6)
              width: allLabel.implicitWidth + Style.space(20)
              radius: Math.min(height / 2, scene.pillRadius)
              color: scene.scope === "all" ? Commons.Color.accent : "transparent"
              Behavior on color { ColorAnimation { duration: Style.duration(120) } }

              PlainText {
                id: allLabel
                anchors.centerIn: parent
                text: scene.t("scope.all", "All")
                color: scene.scope === "all" ? Commons.Color.background : Util.alpha(Commons.Color.foreground, 0.78)
                font.pixelSize: Style.font.caption
                font.bold: scene.scope === "all"
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: scene.scope = "all"
              }
            }
          }
        }

        // Settings / keybind button
        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: hudBar.hudControlHeight
          height: hudBar.hudControlHeight
          radius: Math.min(width / 2, scene.pillRadius)
          color: scene.settingsOpen
            ? Commons.Color.accent
            : (settingsBtnMouse.containsMouse ? Util.alpha(Commons.Color.foreground, 0.14) : Util.alpha(Commons.Color.foreground, 0.06))
          border.width: 1
          border.color: scene.settingsOpen
            ? Commons.Color.accent
            : Util.alpha(Commons.Color.foreground, settingsBtnMouse.containsMouse ? 0.28 : 0.1)
          Behavior on color { ColorAnimation { duration: Style.duration(120) } }

          PlainText {
            anchors.centerIn: parent
            text: "\u{F030C}"
            color: scene.settingsOpen ? Commons.Color.background : Commons.Color.foreground
            font.pixelSize: Style.font.subtitle
          }

          MouseArea {
            id: settingsBtnMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              if (scene.settingsOpen) scene.closeSettings()
              else scene.openSettings()
            }
          }
        }
      }
    }

    // Main spatial workspace stage
    Flickable {
      id: stageFlick
      anchors.top: hudBar.bottom
      anchors.bottom: bottomArea.top
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.topMargin: Style.space(18)
      anchors.bottomMargin: Style.space(14)
      anchors.leftMargin: Style.space(32)
      anchors.rightMargin: Style.space(32)
      contentWidth: width
      contentHeight: Math.max(height, stageColumn.implicitHeight)
      clip: true
      interactive: contentHeight > height

      Column {
        id: stageColumn
        width: stageFlick.width
        y: implicitHeight < stageFlick.height ? Math.round((stageFlick.height - implicitHeight) * 0.5) : 0
        spacing: Style.space(20)

        Repeater {
          id: monitorRepeater
          model: scene.layoutData.groups || []

          Item {
            id: monSection
            required property var modelData
            required property int index

            readonly property int monCount: (scene.layoutData.groups || []).length
            readonly property bool showHeader: monCount > 1
            readonly property var cards: modelData && modelData.cards && typeof modelData.cards.length === "number" ? modelData.cards : []
            readonly property bool includeNewCard: scene.scope === "active" && modelData && modelData.nextFreeId > 0
            readonly property int totalCells: cards.length + (includeNewCard ? 1 : 0)
            readonly property real headerH: showHeader ? Style.space(26) : 0
            readonly property real availForGridH: Math.max(180, (stageFlick.height - (monCount - 1) * Style.space(24)) / Math.max(1, monCount) - headerH)
            readonly property var gridMetrics: Model.computeGridMetrics(
              totalCells,
              stageColumn.width,
              availForGridH,
              modelData && modelData.aspectRatio ? modelData.aspectRatio : (16 / 10),
              Style.space(18),
              Style.space(26)
            )

            function getCardDropTargets() {
              var out = []
              for (var i = 0; i < cardRepeater.count; i++) {
                var item = cardRepeater.itemAt(i)
                if (!item) continue
                var rect = item.mapToItem(scene, 0, 0, item.width, item.height)
                out.push({
                  kind: "workspace",
                  id: item.workspaceId,
                  slot: item.slotNumber,
                  monitorName: monSection.modelData.name,
                  x: rect.x,
                  y: rect.y,
                  width: rect.width,
                  height: rect.height,
                  priority: 10
                })
              }
              if (newCardLoader.item) {
                var nr = newCardLoader.item.mapToItem(scene, 0, 0, newCardLoader.item.width, newCardLoader.item.height)
                out.push({
                  kind: "new-workspace",
                  id: monSection.modelData.nextFreeId,
                  slot: monSection.modelData.nextFreeSlot,
                  monitorName: monSection.modelData.name,
                  x: nr.x,
                  y: nr.y,
                  width: nr.width,
                  height: nr.height,
                  priority: 20
                })
              }
              return out
            }

            width: stageColumn.width
            implicitHeight: headerH + cardGrid.implicitHeight

            // Monitor badge (only shown on multi-monitor setups)
            Row {
              id: monHeader
              visible: monSection.showHeader
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: Style.space(6)
              height: monSection.headerH

              PlainText {
                anchors.verticalCenter: parent.verticalCenter
                text: "\u{F0379}"
                color: monSection.modelData.focused ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.55)
                font.pixelSize: Style.font.caption
              }

              PlainText {
                anchors.verticalCenter: parent.verticalCenter
                text: monSection.modelData.name
                color: monSection.modelData.focused ? Commons.Color.foreground : Util.alpha(Commons.Color.foreground, 0.65)
                font.pixelSize: Style.font.caption
                font.bold: true
              }
            }

            Grid {
              id: cardGrid
              anchors.top: monSection.showHeader ? monHeader.bottom : parent.top
              anchors.horizontalCenter: parent.horizontalCenter
              columns: monSection.gridMetrics.columns
              columnSpacing: monSection.gridMetrics.gap
              rowSpacing: monSection.gridMetrics.gap

              Repeater {
                id: cardRepeater
                model: monSection.cards

                WorkspaceCard {
                  required property var modelData
                  cardData: modelData
                  cardWidth: monSection.gridMetrics.cardWidth
                  canvasHeight: monSection.gridMetrics.canvasHeight
                  headerHeight: Style.space(26)
                  wallpaperUrl: scene.wallpaperUrl
                  isDropHover: !!scene.activeDropTarget && scene.activeDropTarget.kind === "workspace" && scene.activeDropTarget.id === modelData.id
                  dropMode: scene.isDraggingWorkspace ? "workspace" : (scene.isDraggingWindow ? "window" : "")
                  isSwappingSource: scene.isDraggingWorkspace && scene.dragState.cardData && scene.dragState.cardData.id === modelData.id
                  isSelectedCard: scene.selectedWorkspaceId === modelData.id
                  selectedWindowAddress: scene.selectedWindowAddress
                  draggedWindowAddress: scene.isDraggingWindow && scene.dragState.windowData ? scene.dragState.windowData.address : ""
                  filterActive: scene.filterActive
                  liveCaptureEnabled: scene.liveCaptureEnabled
                  liveCapturePaused: scene.settingsOpen
                  sceneRoot: scene
                  strings: scene.strings

                  onWorkspaceActivateRequested: function(c) {
                    scene.focusWorkspaceRequested(c.id, c.monitorName, c.monitorBlock)
                  }
                  onWindowActivateRequested: function(w) { scene.focusWindowRequested(w) }
                  onWindowFloatRequested: function(w) { scene.toggleFloatRequested(w) }
                  onWindowCloseRequested: function(w) { scene.closeWindowRequested(w) }
                  onWindowDragStarted: function(w, rx, ry, tw, th) {
                    scene.dragX = rx
                    scene.dragY = ry
                    scene.dragState = {
                      kind: "window",
                      windowData: w,
                      ghostW: tw,
                      ghostH: th
                    }
                    scene._cachedDropTargets = scene.collectDropTargets()
                    scene.updateDropTarget(rx, ry)
                  }
                  onWindowDragMoved: function(rx, ry) {
                    if (!scene.dragState) return
                    scene.dragX = rx
                    scene.dragY = ry
                    scene.updateDropTarget(rx, ry)
                  }
                  onWindowDragEnded: function(rx, ry) { scene.completeDrag(rx, ry) }
                  onWindowDragCancelled: scene.cancelDrag()
                  onSwapDragStarted: function(c, rx, ry) {
                    scene.dragX = rx
                    scene.dragY = ry
                    scene.dragState = {
                      kind: "workspace",
                      cardData: c,
                      ghostW: 180,
                      ghostH: 64
                    }
                    scene._cachedDropTargets = scene.collectDropTargets()
                    scene.updateDropTarget(rx, ry)
                  }
                  onSwapDragMoved: function(rx, ry) {
                    if (!scene.dragState) return
                    scene.dragX = rx
                    scene.dragY = ry
                    scene.updateDropTarget(rx, ry)
                  }
                  onSwapDragEnded: function(rx, ry) { scene.completeDrag(rx, ry) }
                  onSwapDragCancelled: scene.cancelDrag()
                }
              }

              // "+ New workspace" drop card (shown in Active mode)
              Loader {
                id: newCardLoader
                active: monSection.includeNewCard
                width: monSection.gridMetrics.cardWidth
                height: monSection.gridMetrics.cardHeight
                sourceComponent: Item {
                  readonly property bool dropHover: !!scene.activeDropTarget
                    && scene.activeDropTarget.kind === "new-workspace"
                    && scene.activeDropTarget.id === monSection.modelData.nextFreeId

                  Item {
                    anchors.top: parent.top
                    anchors.topMargin: Style.space(26)
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom

                    Rectangle {
                      anchors.fill: parent
                      radius: scene.cardRadius
                      color: dropHover
                        ? Util.alpha(Commons.Color.accent, 0.16)
                        : (newCardMouse.containsMouse ? Util.alpha(Commons.Color.foreground, 0.08) : Util.alpha(Commons.Color.foreground, 0.035))
                      border.width: dropHover ? 2 : 1
                      border.color: dropHover
                        ? Commons.Color.accent
                        : (newCardMouse.containsMouse ? Util.alpha(Commons.Color.foreground, 0.35) : Util.alpha(Commons.Color.foreground, 0.16))

                      scale: dropHover ? 1.02 : 1.0
                      Behavior on scale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

                      Column {
                        anchors.centerIn: parent
                        spacing: Style.space(6)

                        Rectangle {
                          anchors.horizontalCenter: parent.horizontalCenter
                          width: Style.space(34)
                          height: Style.space(34)
                          radius: Math.min(width / 2, scene.pillRadius)
                          color: dropHover ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.08)

                          PlainText {
                            anchors.centerIn: parent
                            text: "\u{F0415}"
                            color: dropHover ? Commons.Color.background : Commons.Color.foreground
                            font.pixelSize: Style.font.heading
                          }
                        }

                        PlainText {
                          anchors.horizontalCenter: parent.horizontalCenter
                          width: Math.max(0, newCardLoader.width - Style.space(20))
                          horizontalAlignment: Text.AlignHCenter
                          text: scene.t("workspace.new", "New workspace")
                          color: dropHover ? Commons.Color.accent : Commons.Color.foreground
                          font.pixelSize: Style.font.bodySmall
                          font.bold: true
                          elide: Text.ElideRight
                        }

                        PlainText {
                          anchors.horizontalCenter: parent.horizontalCenter
                          width: Math.max(0, newCardLoader.width - Style.space(20))
                          horizontalAlignment: Text.AlignHCenter
                          text: scene.t("workspace.newHint", "Drop a window or click to open")
                          color: Util.alpha(Commons.Color.foreground, 0.48)
                          font.pixelSize: Style.font.caption - 1
                          elide: Text.ElideRight
                        }
                      }

                      MouseArea {
                        id: newCardMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: scene.focusWorkspaceRequested(
                          monSection.modelData.nextFreeId,
                          monSection.modelData.name,
                          monSection.modelData.block
                        )
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }

      // No-matches floating notice
      Rectangle {
        anchors.centerIn: parent
        visible: scene.filterActive && scene.displayMatchCount === 0
        width: noMatchCol.implicitWidth + Style.space(40)
        height: noMatchCol.implicitHeight + Style.space(28)
        radius: scene.controlRadius
        color: Util.alpha(Commons.Color.menu.background, 0.92)
        border.width: 1
        border.color: Util.alpha(Commons.Color.foreground, 0.16)

        Column {
          id: noMatchCol
          anchors.centerIn: parent
          spacing: Style.space(4)

          PlainText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: scene.t("noMatches", "No matching windows")
            color: Commons.Color.foreground
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          PlainText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: scene.t("noMatchesHint", "Try a different search or press Esc to clear")
            color: Util.alpha(Commons.Color.foreground, 0.6)
            font.pixelSize: Style.font.caption
          }
        }
      }
    }

    // Bottom Area: Special workspaces + hints normally, tactile Drop Zones while dragging
    Item {
      id: bottomArea
      anchors.bottom: parent.bottom
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottomMargin: Math.max(Style.space(16), 16)
      height: Math.max(Style.space(50), 50)
      z: 60

      // Resting state: Special workspaces + keyboard hint strip
      Column {
        anchors.centerIn: parent
        spacing: Style.space(6)
        opacity: scene.isDraggingWindow ? 0.0 : 1.0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic } }

        // Special workspaces strip (scratchpad, minimized, qconsole)
        Row {
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: Style.space(8)
          visible: (scene.layoutData.specials || []).length > 0

          Repeater {
            model: scene.layoutData.specials || []

            Rectangle {
              required property var modelData
              height: Style.space(26)
              width: specRow.implicitWidth + Style.space(18)
              radius: Math.min(height / 2, scene.pillRadius)
              color: specArea.containsMouse
                ? Util.alpha(Commons.Color.accent, 0.2)
                : Util.alpha(Commons.Color.menu.background, 0.96)
              border.width: 1
              border.color: specArea.containsMouse
                ? Commons.Color.accent
                : Util.alpha(Commons.Color.foreground, 0.16)

              Row {
                id: specRow
                anchors.centerIn: parent
                spacing: Style.space(6)

                PlainText {
                  anchors.verticalCenter: parent.verticalCenter
                  text: modelData.isMinimized ? "\u{F0686}" : "\u{F0F54}"
                  color: Commons.Color.accent
                  font.pixelSize: Style.font.caption
                }

                PlainText {
                  anchors.verticalCenter: parent.verticalCenter
                  text: modelData.shortName === "scratchpad"
                    ? scene.t("special.scratchpad", "Scratchpad")
                    : (modelData.shortName === "minimized"
                      ? scene.t("special.minimized", "Minimized")
                      : (modelData.shortName === "qconsole"
                        ? scene.t("special.qconsole", "Console")
                        : modelData.shortName))
                  color: Commons.Color.foreground
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }

                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  height: Style.space(16)
                  width: Math.max(height, specCount.implicitWidth + Style.space(8))
                  radius: Math.min(height / 2, scene.pillRadius)
                  color: Util.alpha(Commons.Color.foreground, 0.12)

                  PlainText {
                    id: specCount
                    anchors.centerIn: parent
                    text: Commons.I18n.formatNumber(modelData.windowCount)
                    color: Commons.Color.foreground
                    font.pixelSize: Style.font.caption - 2
                    font.bold: true
                  }
                }
              }

              MouseArea {
                id: specArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: scene.toggleSpecialRequested(modelData.name)
              }
            }
          }
        }

        // Subtle keyboard hints
        PlainText {
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.min(implicitWidth, scene.width - Style.space(48))
          horizontalAlignment: Text.AlignHCenter
          text: scene.t("hints.line", "Arrows/hjkl Navigate · Drag Move/Swap · Type Search · Tab Mode · f Float · Shift+X/Del Close · Esc Close")
          color: Util.alpha(Commons.Color.foreground, 0.45)
          font.pixelSize: Style.font.caption - 1
          elide: Text.ElideRight
        }
      }

      // Active Drag State: Tactile Action Drop Zones
      Row {
        id: actionDock
        anchors.centerIn: parent
        spacing: Style.space(12)
        opacity: scene.isDraggingWindow ? 1.0 : 0.0
        scale: scene.isDraggingWindow ? 1.0 : 0.96
        visible: opacity > 0.01

        Behavior on opacity { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: Style.duration(150); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }

        // Scratchpad Drop Zone
        Rectangle {
          id: scratchpadZone
          readonly property bool hot: !!scene.activeDropTarget && scene.activeDropTarget.kind === "scratchpad"
          width: Style.space(170)
          height: Style.space(44)
          radius: Math.min(height / 2, scene.pillRadius)
          color: hot ? Util.alpha(Commons.Color.accent, 0.28) : Util.alpha(Commons.Color.menu.background, 0.96)
          border.width: hot ? 2 : 1
          border.color: hot ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.2)
          scale: hot ? 1.04 : 1.0
          Behavior on scale { NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }

          Row {
            anchors.centerIn: parent
            spacing: Style.space(8)
            PlainText {
              anchors.verticalCenter: parent.verticalCenter
              text: "\u{F0F54}"
              color: scratchpadZone.hot ? Commons.Color.accent : Commons.Color.foreground
              font.pixelSize: Style.font.subtitle
            }
            PlainText {
              anchors.verticalCenter: parent.verticalCenter
              text: scene.t("drop.scratchpad", "Scratchpad")
              color: scratchpadZone.hot ? Commons.Color.accent : Commons.Color.foreground
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }
          }
        }

        // New Workspace Drop Zone
        Rectangle {
          id: newWsZone
          readonly property bool hot: !!scene.activeDropTarget && scene.activeDropTarget.kind === "new-workspace"
          width: Style.space(180)
          height: Style.space(44)
          radius: Math.min(height / 2, scene.pillRadius)
          color: hot ? Util.alpha(Commons.Color.accent, 0.28) : Util.alpha(Commons.Color.menu.background, 0.96)
          border.width: hot ? 2 : 1
          border.color: hot ? Commons.Color.accent : Util.alpha(Commons.Color.foreground, 0.2)
          scale: hot ? 1.04 : 1.0
          Behavior on scale { NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }

          Row {
            anchors.centerIn: parent
            spacing: Style.space(8)
            PlainText {
              anchors.verticalCenter: parent.verticalCenter
              text: "\u{F0415}"
              color: newWsZone.hot ? Commons.Color.accent : Commons.Color.foreground
              font.pixelSize: Style.font.subtitle
            }
            PlainText {
              anchors.verticalCenter: parent.verticalCenter
              text: scene.t("drop.newWorkspace", "New workspace")
              color: newWsZone.hot ? Commons.Color.accent : Commons.Color.foreground
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }
          }
        }

        // Close Window Drop Zone
        Rectangle {
          id: closeZone
          readonly property bool hot: !!scene.activeDropTarget && scene.activeDropTarget.kind === "close"
          width: Style.space(170)
          height: Style.space(44)
          radius: Math.min(height / 2, scene.pillRadius)
          color: hot ? Util.alpha(Commons.Color.urgent, 0.34) : Util.alpha(Commons.Color.menu.background, 0.96)
          border.width: hot ? 2 : 1
          border.color: hot ? Commons.Color.urgent : Util.alpha(Commons.Color.urgent, 0.45)
          scale: hot ? 1.04 : 1.0
          Behavior on scale { NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }

          Row {
            anchors.centerIn: parent
            spacing: Style.space(8)
            PlainText {
              anchors.verticalCenter: parent.verticalCenter
              text: "\u{F0A7A}"
              color: Commons.Color.urgent
              font.pixelSize: Style.font.subtitle
            }
            PlainText {
              anchors.verticalCenter: parent.verticalCenter
              text: scene.t("drop.close", "Close window")
              color: closeZone.hot ? Commons.Color.foreground : Commons.Color.urgent
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }
          }
        }
      }
    }

    // Floating Top-Level Drag Ghost
    Item {
      id: dragGhost
      z: 1000
      visible: !!scene.dragState
      readonly property real gw: scene.dragState ? Math.max(120, Math.min(280, scene.dragState.ghostW)) : 180
      readonly property real gh: scene.dragState ? Math.max(48, Math.min(180, scene.dragState.ghostH)) : 100
      readonly property color ghostAccent: scene.dragState && scene.dragState.windowData && scene.dragState.windowData.previewAccent
        ? Qt.color(scene.dragState.windowData.previewAccent)
        : Commons.Color.accent

      x: scene.dragState ? scene.dragX - gw * 0.5 : 0
      y: scene.dragState ? scene.dragY - gh * 0.5 : 0
      width: gw
      height: gh
      scale: 1.04

      // Outer shadow glow
      Rectangle {
        anchors.fill: parent
        anchors.margins: -4
        radius: Style.cornerRadius > 0 ? scene.surfaceRadius + 4 : 0
        color: Util.alpha(
          scene.activeDropTarget && scene.activeDropTarget.kind === "close" ? Commons.Color.urgent : Commons.Color.accent,
          0.22
        )
      }

      Rectangle {
        anchors.fill: parent
        radius: scene.surfaceRadius
        color: Util.mix(Commons.Color.menu.background, dragGhost.ghostAccent, 0.14)
        border.width: 2
        border.color: scene.activeDropTarget && scene.activeDropTarget.kind === "close"
          ? Commons.Color.urgent
          : Commons.Color.accent
        clip: true

        Column {
          anchors.centerIn: parent
          spacing: Style.space(4)
          width: parent.width - Style.space(20)

          PlainText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: scene.isDraggingWorkspace ? "\u{F04E1}" : "\u{F056E}"
            color: dragGhost.ghostAccent
            font.pixelSize: Style.font.heading
          }

          PlainText {
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: scene.isDraggingWorkspace
              ? (scene.t("workspace.label", "Workspace %1").arg(Commons.I18n.formatNumber(scene.dragState.cardData.isGuest ? scene.dragState.cardData.id : scene.dragState.cardData.slot)))
              : (scene.dragState && scene.dragState.windowData ? scene.dragState.windowData.title : "")
            color: Commons.Color.foreground
            font.pixelSize: Style.font.caption
            font.bold: true
            elide: Text.ElideRight
          }
        }
      }

      // Live drop destination badge anchored below ghost
      Rectangle {
        anchors.top: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: Style.space(8)
        visible: !!scene.activeDropTarget
        height: Style.space(22)
        width: ghostBadgeText.implicitWidth + Style.space(16)
        radius: Math.min(height / 2, scene.pillRadius)
        color: scene.activeDropTarget && scene.activeDropTarget.kind === "close"
          ? Commons.Color.urgent
          : Commons.Color.accent

        PlainText {
          id: ghostBadgeText
          anchors.centerIn: parent
          text: {
            var dt = scene.activeDropTarget
            if (!dt) return ""
            var arrow = Commons.I18n.rightToLeft ? "←" : "→"
            if (scene.isDraggingWorkspace) {
              var srcNum = scene.dragState.cardData.isGuest ? scene.dragState.cardData.id : scene.dragState.cardData.slot
              return scene.t("drag.swapBadge", "⇄ Swap %1 ↔ %2")
                .arg(Commons.I18n.formatNumber(srcNum))
                .arg(Commons.I18n.formatNumber(dt.slot || dt.id))
            }
            if (dt.kind === "close") return scene.t("drag.closeBadge", "× Close window")
            if (dt.kind === "scratchpad") return scene.t("drag.scratchpadBadge", "%1 Scratchpad").arg(arrow)
            if (dt.kind === "new-workspace") {
              return scene.t("drag.newBadge", "%1 New workspace %2").arg(arrow).arg(Commons.I18n.formatNumber(dt.slot || dt.id))
            }
            return scene.t("drag.moveBadge", "%1 Workspace %2").arg(arrow).arg(Commons.I18n.formatNumber(dt.slot || dt.id))
          }
          color: Commons.Color.background
          font.pixelSize: Style.font.caption - 1
          font.bold: true
        }
      }
    }

    // Lazy-loaded Settings & Global Shortcut Overlay (+ conflict confirmation modal)
    Loader {
      id: settingsLoader
      anchors.fill: parent
      z: 800
      active: scene.settingsOpen
      Component.onCompleted: {
        if (active) setSource(Qt.resolvedUrl("SettingsDialog.qml"), { scene: scene })
      }
      onActiveChanged: {
        if (active) setSource(Qt.resolvedUrl("SettingsDialog.qml"), { scene: scene })
        else source = ""
      }
    }
  }

  // Keyboard navigation & instant type-to-filter handler
  Item {
    id: keyCatcher
    anchors.fill: parent
    focus: true

    Keys.onPressed: function(event) {
      if (scene.settingsOpen) {
        if (scene.confirmOverrideOpen) {
          if (event.key === Qt.Key_Escape) {
            scene.cancelConfirmOverride()
          } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Right || event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
            scene.confirmSelectedIndex = scene.confirmSelectedIndex === 0 ? 1 : 0
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (scene.confirmSelectedIndex === 1) scene.confirmReplaceSave()
            else scene.cancelConfirmOverride()
          }
          event.accepted = true
          return
        }
        if (scene.recordingShortcut) {
          if (event.key === Qt.Key_Escape) {
            scene.recordingShortcut = false
          } else {
            var capturedKey = Model.qtKeyToHyprKey(event.key, event.text, event.nativeScanCode)
            if (capturedKey) {
              var capturedMods = []
              if (event.modifiers & Qt.MetaModifier) capturedMods.push("SUPER")
              if (event.modifiers & Qt.ControlModifier) capturedMods.push("CTRL")
              if (event.modifiers & Qt.AltModifier) capturedMods.push("ALT")
              if (event.modifiers & Qt.ShiftModifier) capturedMods.push("SHIFT")
              var attempt = capturedMods.concat([capturedKey]).join(" + ")
              var normalizedAttempt = Model.normalizeKeybindCombo(attempt)
              if (normalizedAttempt) {
                scene.draftModifiers = capturedMods
                scene.draftKey = capturedKey
                scene.recordingShortcut = false
                scene.settingsStatus = scene.t("settings.captured", "Captured %1 — click Save & Apply").arg(normalizedAttempt)
                scene.settingsStatusError = false
              } else {
                scene.settingsStatus = scene.t("settings.invalidCombo", "Add a modifier + valid key (or F1–F12)")
                scene.settingsStatusError = true
              }
            }
          }
          event.accepted = true
          return
        }
        if (event.key === Qt.Key_Escape) {
          scene.closeSettings()
          event.accepted = true
          return
        }
        return
      }

      if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_Comma) {
        scene.openSettings()
        event.accepted = true
        return
      }

      if (event.key === Qt.Key_Escape) {
        if (scene.dragState) scene.cancelDrag()
        else if (scene.filterQuery.length > 0) scene.filterQuery = ""
        else scene.closeRequested()
        event.accepted = true
        return
      }

      if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
        scene.scope = scene.scope === "active" ? "all" : "active"
        event.accepted = true
        return
      }

      if (Util.editsFilter(event, scene.filterQuery)) {
        scene.filterQuery = Util.editedFilter(event, scene.filterQuery)
        event.accepted = true
        return
      }

      if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
        if (scene.filterActive && scene.filterResult.first) {
          var m = scene.filterResult.first
          if (m.isSpecial) {
            scene.toggleSpecialRequested(m.workspaceName)
          } else {
            var mw = scene.findWindowByAddress(m.address)
            if (mw) scene.focusWindowRequested(mw)
          }
        } else if (scene.selectedWindowAddress) {
          var sw = scene.findWindowByAddress(scene.selectedWindowAddress)
          if (sw) scene.focusWindowRequested(sw)
        } else if (scene.selectedWorkspaceId > 0) {
          var owner = scene.owningGroupForWorkspace(scene.selectedWorkspaceId)
          if (owner) scene.focusWorkspaceRequested(scene.selectedWorkspaceId, owner.name, owner.block)
        }
        event.accepted = true
        return
      }

      var noMods = event.modifiers === Qt.NoModifier
      // Navigation when not actively filtering (always allow arrow keys)
      var rk = Util.readingKey(event, !scene.filterActive && noMods)
      if (rk === Qt.Key_Left) { scene.moveSelection(-1, 0); event.accepted = true; return }
      if (rk === Qt.Key_Right) { scene.moveSelection(1, 0); event.accepted = true; return }
      if (event.key === Qt.Key_Up || (!scene.filterActive && noMods && event.text === "k")) { scene.moveSelection(0, -1); event.accepted = true; return }
      if (event.key === Qt.Key_Down || (!scene.filterActive && noMods && event.text === "j")) { scene.moveSelection(0, 1); event.accepted = true; return }

      // Quick actions when filter is empty
      if (!scene.filterActive) {
        var isShiftClose = (event.modifiers === Qt.ShiftModifier) && (event.key === Qt.Key_X || event.text === "X")
        if ((event.key === Qt.Key_Delete || isShiftClose) && scene.selectedWindowAddress) {
          var cw = scene.findWindowByAddress(scene.selectedWindowAddress)
          if (cw) scene.closeWindowRequested(cw)
          event.accepted = true
          return
        }
        if (noMods && event.text === "f" && scene.selectedWindowAddress) {
          var fw = scene.findWindowByAddress(scene.selectedWindowAddress)
          if (fw) scene.toggleFloatRequested(fw)
          event.accepted = true
          return
        }
        // Number keys 1-9, 0 switch workspace (Shift sends selected window) via scancode & symbols
        if (!(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
          var sendWin = !!(event.modifiers & Qt.ShiftModifier)
          var sc = Number(event.nativeScanCode)
          if (sc >= 10 && sc <= 19) {
            scene.handleSlotShortcut(sc === 19 ? 10 : (sc - 9), sendWin)
            event.accepted = true
            return
          }
          if (event.key >= Qt.Key_0 && event.key <= Qt.Key_9) {
            var num = event.key === Qt.Key_0 ? 10 : (event.key - Qt.Key_0)
            scene.handleSlotShortcut(num, sendWin)
            event.accepted = true
            return
          }
          var shiftedDigits = "!@#$%^&*()"
          var sIdx = event.text && event.text.length === 1 ? shiftedDigits.indexOf(event.text) : -1
          if (sIdx >= 0 && sendWin) {
            scene.handleSlotShortcut(sIdx + 1, true)
            event.accepted = true
            return
          }
          var digits = "1234567890"
          if (event.text && event.text.length === 1 && digits.indexOf(event.text) >= 0) {
            var dnum = event.text === "0" ? 10 : parseInt(event.text, 10)
            scene.handleSlotShortcut(dnum, sendWin)
            event.accepted = true
            return
          }
        }
      }

      // Type-to-filter printable characters
      if (event.text && event.text.length === 1 && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
        var code = event.text.charCodeAt(0)
        if (code >= 32 && code !== 127) {
          scene.filterQuery = Model.normalizeFilter(scene.filterQuery + event.text)
          event.accepted = true
        }
      }
    }

  }
}
