import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "OverviewModel.js" as Model

Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false
  property bool demoMode: false
  property string initialScope: "active"
  property string wallpaperPath: ""
  property var blocksMap: ({})
  property string currentShortcut: ""
  property string defaultScope: "active"
  property bool inRecordSubmap: false
  property bool pendingBindingsReload: false
  property string pendingSavedCombo: ""
  property string pendingSavedText: ""
  property var optimisticSnapshot: null
  readonly property var emptySnapshot: ({ monitors: [], workspaces: [], windows: [], blocks: ({}) })
  readonly property string homeDir: Quickshell.env("HOME")
  readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (homeDir + "/.config")
  readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || (homeDir + "/.local/state")
  readonly property string currentBackgroundLink: stateHome + "/omarchy/current/background"
  readonly property string monitorWorkspacesFile: stateHome + "/omarchy/monitors/workspaces"
  readonly property string bindingsFilePath: configHome + "/hypr/bindings.lua"
  readonly property string settingsFilePath: stateHome + "/omarchy/vantage-settings.json"

  property bool bindingsFileReady: false
  property bool bindingsFileMissing: false
  property bool bindingsFileLoadError: false
  property string currentShortcutDescription: ""
  property var _demoSnapshot: null
  property var _appMetaCache: ({})
  property int _appMetaCount: -1
  property bool _dirtyMonitors: false
  property bool _dirtyWorkspaces: false
  property bool _dirtyToplevels: false
  property bool _refreshDeferred: false

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // Omarchy per-monitor workspace blocks
  FileView {
    path: root.monitorWorkspacesFile
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.blocksMap = Model.parseBlocksFile(text())
    onLoadFailed: root.blocksMap = ({})
  }

  // Persisted global keybind in $XDG_CONFIG_HOME/hypr/bindings.lua
  FileView {
    id: bindingsFile
    path: root.bindingsFilePath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.bindingsFileReady = true
      root.bindingsFileMissing = false
      root.bindingsFileLoadError = false
      var info = Model.parseManagedKeybindInfo(text())
      root.currentShortcut = info.combo
      root.currentShortcutDescription = info.description
    }
    onLoadFailed: function(err) {
      root.bindingsFileReady = true
      // FileViewError.FileNotFound === 2
      root.bindingsFileMissing = (err === 2)
      root.bindingsFileLoadError = (err !== 2)
      root.currentShortcut = ""
      root.currentShortcutDescription = ""
    }
    onSaved: {
      if (root.pendingBindingsReload) {
        var saved = root.pendingSavedCombo
        var savedText = root.pendingSavedText
        root.pendingBindingsReload = false
        root.pendingSavedCombo = ""
        root.pendingSavedText = ""
        var info = Model.parseManagedKeybindInfo(savedText)
        root.currentShortcut = info.combo
        root.currentShortcutDescription = info.description
        Util.execArgv(["omarchy-restart-hyprctl"])
        scene.notifySaveSuccess(saved)
      }
    }
    onSaveFailed: function(err) {
      root.pendingBindingsReload = false
      root.pendingSavedCombo = ""
      root.pendingSavedText = ""
      console.warn("Vantage bindings.lua save failed: " + err)
      scene.notifySaveError(String(err))
    }
  }

  // Persisted Vantage preferences (default scope)
  FileView {
    id: settingsFile
    path: root.settingsFilePath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var parsed = Model.parseSettingsJson(text())
      root.defaultScope = parsed.defaultScope
    }
    onLoadFailed: root.defaultScope = "active"
    onSaveFailed: function(err) {
      console.warn("Vantage settings save failed: " + err)
    }
  }

  // Fetch active Hyprland binds only when Settings opens (zero idle cost)
  Process {
    id: bindsProc
    command: ["hyprctl", "binds", "-j"]
    stdout: StdioCollector {
      onStreamFinished: {
        scene.existingBinds = Model.parseHyprctlBindsJson(text)
      }
    }
  }

  function fetchBinds() {
    if (root.demoMode) return
    if (bindsProc.running) bindsProc.running = false
    bindsProc.running = true
  }

  Timer {
    id: recordFailsafeTimer
    interval: 12000
    repeat: false
    onTriggered: {
      scene.recordingShortcut = false
      root.exitRecordSubmap()
    }
  }

  function enterRecordSubmap() {
    if (root.demoMode || root.inRecordSubmap) return
    root.inRecordSubmap = true
    recordFailsafeTimer.restart()
    Hyprland.dispatch(Model.buildEnterRecordSubmapDispatch())
  }

  function exitRecordSubmap() {
    recordFailsafeTimer.stop()
    if (!root.inRecordSubmap) return
    root.inRecordSubmap = false
    Hyprland.dispatch(Model.buildResetSubmapDispatch())
  }

  Component.onDestruction: root.exitRecordSubmap()

  function saveShortcutCombo(combo, extraUnbinds) {
    var trimmed = String(combo || "").trim()
    var normalized = trimmed ? Model.normalizeKeybindCombo(trimmed) : ""
    if (trimmed && !normalized) {
      scene.notifySaveError("invalid combo")
      return
    }
    if (root.demoMode) {
      root.currentShortcut = normalized
      root.currentShortcutDescription = normalized ? "Vantage overview" : ""
      scene.notifySaveSuccess(normalized)
      return
    }
    // Fail closed if bindings.lua has not finished loading or failed to read (non-missing error)
    if (!root.bindingsFileReady) {
      scene.notifySaveError("bindings.lua not loaded")
      return
    }
    if (root.bindingsFileLoadError) {
      scene.notifySaveError("bindings.lua unreadable")
      return
    }
    var baseText = root.bindingsFileMissing ? "" : (bindingsFile.text() || "")
    var updated = Model.updateBindingsLua(baseText, normalized, extraUnbinds)
    if (updated === null) {
      scene.notifySaveError("invalid markers or combo")
      return
    }
    // If file already holds identical text, skip unnecessary write/reload
    if (baseText === updated) {
      var existing = Model.parseManagedKeybindInfo(baseText)
      root.currentShortcut = existing.combo
      root.currentShortcutDescription = existing.description
      if (normalized) {
        Util.execArgv(["omarchy-restart-hyprctl"])
        scene.notifySaveSuccess(normalized)
      } else if (existing.combo && !existing.managed) {
        scene.notifyManualShortcutNotice()
      } else {
        scene.notifySaveSuccess("")
      }
      return
    }
    root.pendingBindingsReload = true
    root.pendingSavedCombo = normalized
    root.pendingSavedText = updated
    bindingsFile.setText(updated)
  }

  function saveDefaultScope(scope) {
    var clean = scope === "all" ? "all" : "active"
    root.defaultScope = clean
    if (root.demoMode) return
    settingsFile.setText(Model.serializeSettingsJson({ defaultScope: clean }))
  }

  // Resolve current wallpaper only when opened (zero idle processes)
  Process {
    id: wallpaperProc
    command: ["readlink", "-f", root.currentBackgroundLink]
    stdout: StdioCollector {
      onStreamFinished: {
        var resolved = String(text || "").trim()
        if (resolved && !Util.isVideoPath(resolved)) {
          root.wallpaperPath = resolved
        } else {
          root.wallpaperPath = ""
        }
      }
    }
  }

  Timer {
    id: optimisticResetTimer
    interval: 250
    repeat: false
    onTriggered: root.optimisticSnapshot = null
  }

  function resolveAppMeta(appClass) {
    var cls = String(appClass || "").trim()
    if (!cls) return { name: "", icon: "" }
    var apps = DesktopEntries.applications ? DesktopEntries.applications.values : []
    var count = apps ? apps.length : 0
    if (count !== root._appMetaCount) {
      root._appMetaCache = ({})
      root._appMetaCount = count
    }
    if (root._appMetaCache.hasOwnProperty(cls)) return root._appMetaCache[cls]

    var entry = DesktopEntries.heuristicLookup(cls)
    var icon = ""
    var candidates = Model.iconCandidates(entry ? entry.icon : "", cls)
    for (var i = 0; i < candidates.length; i++) {
      var found = Quickshell.iconPath(candidates[i], true)
      if (found && found.length > 0) { icon = found; break }
    }
    var meta = { name: entry && entry.name ? String(entry.name) : cls, icon: icon }
    root._appMetaCache[cls] = meta
    return meta
  }

  // Reactive live snapshot: short-circuits while closed (zero idle cost),
  // automatically updates the instant async Hyprland.refresh*() populates lastIpcObject.
  readonly property var hyprlandSnapshot: {
    if (!root.opened || root.demoMode) return root.emptySnapshot

    var monitorsOut = []
    var monitors = Hyprland.monitors ? Hyprland.monitors.values : []
    for (var mi = 0; mi < monitors.length; mi++) {
      var m = monitors[mi]
      var ipc = m.lastIpcObject || {}
      var activeId = m.activeWorkspace ? m.activeWorkspace.id : 1
      monitorsOut.push({
        id: m.id !== undefined ? m.id : mi,
        name: String(m.name || ("MON-" + mi)),
        x: ipc.x !== undefined ? ipc.x : 0,
        y: ipc.y !== undefined ? ipc.y : 0,
        width: ipc.width !== undefined ? ipc.width : (m.width || 1920),
        height: ipc.height !== undefined ? ipc.height : (m.height || 1080),
        scale: m.scale !== undefined ? m.scale : (ipc.scale || 1),
        transform: ipc.transform !== undefined ? ipc.transform : 0,
        reserved: Model.toList(ipc.reserved),
        focused: !!m.focused,
        activeWorkspaceId: activeId
      })
    }

    var workspacesOut = []
    var workspaces = Hyprland.workspaces ? Hyprland.workspaces.values : []
    for (var wi = 0; wi < workspaces.length; wi++) {
      var ws = workspaces[wi]
      workspacesOut.push({
        id: ws.id,
        name: String(ws.name || ws.id),
        monitorName: ws.monitor ? String(ws.monitor.name || "") : ""
      })
    }

    var windowsOut = []
    var toplevels = Hyprland.toplevels ? Hyprland.toplevels.values : []
    for (var ti = 0; ti < toplevels.length; ti++) {
      var tl = toplevels[ti]
      var tipc = tl.lastIpcObject || {}
      var wtl = tl.wayland || null
      var addr = Model.normalizeAddress(tl.address || tipc.address || "")
      if (!addr) continue

      var appClass = String(tipc["class"] || (wtl && wtl.appId) || tipc.initialClass || "")
      var title = String(tl.title !== undefined && tl.title !== null ? tl.title : (tipc.title !== undefined && tipc.title !== null ? tipc.title : (wtl && wtl.title ? wtl.title : "")))
      var wsId = tl.workspace ? tl.workspace.id : (tipc.workspace ? tipc.workspace.id : -1)
      var wsName = tl.workspace ? String(tl.workspace.name || "") : (tipc.workspace ? String(tipc.workspace.name || "") : "")
      var meta = root.resolveAppMeta(appClass)
      var atList = Model.toList(tipc.at)
      var sizeList = Model.toList(tipc.size)

      windowsOut.push({
        address: addr,
        title: title,
        appClass: appClass,
        appName: meta.name || appClass,
        iconSource: meta.icon,
        workspaceId: wsId,
        workspaceName: wsName,
        at: atList.length >= 2 ? atList : [0, 0],
        size: sizeList.length >= 2 ? sizeList : [800, 600],
        floating: !!tipc.floating,
        fullscreen: !!(tipc.fullscreen && Number(tipc.fullscreen) !== 0),
        pinned: !!tipc.pinned,
        urgent: !!tipc.urgent,
        mapped: tipc.mapped !== false,
        hidden: !!tipc.hidden,
        xwayland: !!tipc.xwayland,
        hasParent: !!(wtl && wtl.parent),
        focused: !!tl.activated || (wtl ? !!wtl.activated : false),
        focusHistoryID: tipc.focusHistoryID !== undefined ? Number(tipc.focusHistoryID) : 0,
        wayland: wtl
      })
    }

    return {
      monitors: monitorsOut,
      workspaces: workspacesOut,
      windows: windowsOut,
      blocks: root.blocksMap
    }
  }

  readonly property var activeSnapshot: root.optimisticSnapshot
    || (root.demoMode ? (root._demoSnapshot || root.emptySnapshot) : root.hyprlandSnapshot)

  Timer {
    id: hyprRefreshTimer
    interval: 40
    repeat: false
    onTriggered: {
      if (scene.isDragging) {
        root._refreshDeferred = true
        return
      }
      root._refreshDeferred = false
      if (root._dirtyMonitors) { root._dirtyMonitors = false; Hyprland.refreshMonitors() }
      if (root._dirtyWorkspaces) { root._dirtyWorkspaces = false; Hyprland.refreshWorkspaces() }
      if (root._dirtyToplevels) { root._dirtyToplevels = false; Hyprland.refreshToplevels() }
    }
  }

  function scheduleRefresh(monitors, workspaces, toplevels) {
    if (monitors) root._dirtyMonitors = true
    if (workspaces) root._dirtyWorkspaces = true
    if (toplevels) root._dirtyToplevels = true
    if (!hyprRefreshTimer.running) hyprRefreshTimer.start()
  }

  function refreshFromHyprland() {
    root._dirtyMonitors = false
    root._dirtyWorkspaces = false
    root._dirtyToplevels = false
    Hyprland.refreshMonitors()
    Hyprland.refreshWorkspaces()
    Hyprland.refreshToplevels()
  }

  function applyOptimistic(nextSnapshot) {
    root.optimisticSnapshot = nextSnapshot
    if (!root.demoMode) optimisticResetTimer.restart()
  }

  // Only watch Hyprland events while the overview is open
  Connections {
    target: root.opened && !root.demoMode ? Hyprland : null
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "submap") {
        var sub = event && event.data !== undefined ? String(event.data) : ""
        if (sub !== "vantage_record" && root.inRecordSubmap) {
          root.inRecordSubmap = false
          recordFailsafeTimer.stop()
          scene.recordingShortcut = false
        }
        return
      }
      if (name === "configreloaded") {
        if (scene.settingsOpen) root.fetchBinds()
        return
      }
      if (name === "openwindow" || name === "closewindow") {
        root.scheduleRefresh(false, true, true)
      } else if (name === "movewindowv2" || name === "workspacev2") {
        root.scheduleRefresh(true, true, true)
      } else if (name === "changefloatingmode" || name === "windowtitlev2"
          || name === "fullscreen" || name === "activewindowv2") {
        root.scheduleRefresh(false, false, true)
      }
    }
  }

  Connections {
    target: scene
    function onIsDraggingChanged() {
      if (!scene.isDragging && root._refreshDeferred && root.opened && !root.demoMode) {
        root._refreshDeferred = false
        hyprRefreshTimer.restart()
      }
    }
  }

  function open(payloadJson) {
    var payload = {}
    if (payloadJson) {
      try {
        var parsed = JSON.parse(String(payloadJson))
        if (Util.isPlainObject(parsed)) payload = parsed
      } catch (e) {}
    }

    root.demoMode = payload.demo === true
    if (root.demoMode && !root._demoSnapshot) {
      root._demoSnapshot = Model.createDemoSnapshot()
    }
    root.initialScope = (payload.scope === "all" || payload.scope === "active")
      ? payload.scope
      : root.defaultScope
    root.optimisticSnapshot = null
    root._refreshDeferred = false
    optimisticResetTimer.stop()

    if (!root.demoMode) {
      if (!wallpaperProc.running) wallpaperProc.running = true
      root.refreshFromHyprland()
    }

    root.opened = true
    scene.prepareOpen(root.initialScope)
  }

  function close() {
    root.exitRecordSubmap()
    hyprRefreshTimer.stop()
    root._refreshDeferred = false
    root.opened = false
    root.optimisticSnapshot = null
    optimisticResetTimer.stop()
    scene.cancelDrag()
  }

  function dismiss() {
    if (root.shell && typeof root.shell.hide === "function") {
      root.shell.hide("moorgrove.vantage")
    }
    root.close()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open("{}")
  }

  ShellIpc {
    target: "moorgrove.vantage"

    function toggle(): void { root.toggle() }
    function open(): void { root.open("{}") }
    function close(): void { root.close() }
    function openAll(): void { root.open('{"scope":"all"}') }
    function openDemo(): void { root.open('{"demo":true}') }
  }

  OverlayWindow {
    id: overlayWin
    shown: root.opened

    OverviewScene {
      id: scene
      anchors.fill: parent
      shown: root.opened
      wallpaperUrl: (!root.demoMode && root.wallpaperPath) ? Util.fileUrl(root.wallpaperPath) : ""
      liveCaptureEnabled: root.opened && !root.demoMode
      snapshot: root.activeSnapshot
      currentShortcut: root.currentShortcut
      currentShortcutDescription: root.currentShortcutDescription
      defaultScope: root.defaultScope
      strings: strings

      onCloseRequested: root.dismiss()
      onSettingsOpened: root.fetchBinds()
      onRecordingChanged: function(active) {
        if (active) root.enterRecordSubmap()
        else root.exitRecordSubmap()
      }
      onSaveShortcutRequested: function(combo, extraUnbinds) { root.saveShortcutCombo(combo, extraUnbinds) }
      onClearShortcutRequested: root.saveShortcutCombo("", [])
      onSaveDefaultScopeRequested: function(scope) { root.saveDefaultScope(scope) }

      onFocusWorkspaceRequested: function(workspaceId, monitorName, monitorBlock) {
        if (!root.demoMode) {
          var cmd = Model.buildFocusWorkspaceDispatch(workspaceId, monitorName, monitorBlock)
          if (cmd) Hyprland.dispatch(cmd)
        }
        root.dismiss()
      }

      onFocusWindowRequested: function(windowData) {
        if (!root.demoMode && windowData) {
          var wasMin = windowData.workspaceName === Model.MINIMIZED_WORKSPACE
          var mon = Hyprland.focusedMonitor
          var activeWs = mon && mon.activeWorkspace ? mon.activeWorkspace.id : 1
          var cmd = Model.buildFocusWindowDispatch(windowData.address, wasMin, activeWs)
          if (cmd) Hyprland.dispatch(cmd)
        }
        root.dismiss()
      }

      onMoveWindowRequested: function(address, targetWorkspaceId, targetSpecialName) {
        var next = Model.applyOptimisticMove(root.activeSnapshot, address, targetWorkspaceId, targetSpecialName)
        if (root.demoMode) {
          root.optimisticSnapshot = next
        } else {
          root.applyOptimistic(next)
          var target = targetSpecialName ? targetSpecialName : targetWorkspaceId
          var cmd = Model.buildMoveWindowDispatch(address, target, false)
          if (cmd) {
            Hyprland.dispatch(cmd)
            root.scheduleRefresh(true, true, true)
          }
        }
      }

      onSwapWorkspacesRequested: function(wsIdA, wsIdB) {
        var next = Model.applyOptimisticSwap(root.activeSnapshot, wsIdA, wsIdB)
        if (root.demoMode) {
          root.optimisticSnapshot = next
        } else {
          root.applyOptimistic(next)
          var cmd = Model.buildSwapWorkspacesDispatch(wsIdA, wsIdB)
          if (cmd) {
            Hyprland.dispatch(cmd)
            root.scheduleRefresh(true, true, true)
          }
        }
      }

      onToggleFloatRequested: function(windowData) {
        if (!windowData) return
        var next = Model.applyOptimisticToggleFloat(root.activeSnapshot, windowData.address)
        if (root.demoMode) {
          root.optimisticSnapshot = next
        } else {
          root.applyOptimistic(next)
          var cmd = Model.buildToggleFloatDispatch(windowData.address)
          if (cmd) {
            Hyprland.dispatch(cmd)
            root.scheduleRefresh(false, false, true)
          }
        }
      }

      onCloseWindowRequested: function(windowData) {
        if (!windowData) return
        var next = Model.applyOptimisticClose(root.activeSnapshot, windowData.address)
        if (root.demoMode) {
          root.optimisticSnapshot = next
        } else {
          root.applyOptimistic(next)
          if (windowData.wayland && typeof windowData.wayland.close === "function") {
            windowData.wayland.close()
          } else {
            var cmd = Model.buildCloseWindowDispatch(windowData.address)
            if (cmd) Hyprland.dispatch(cmd)
          }
          root.scheduleRefresh(false, true, true)
        }
      }

      onToggleSpecialRequested: function(specialName) {
        if (!root.demoMode) {
          var cmd = Model.buildToggleSpecialDispatch(specialName)
          if (cmd) Hyprland.dispatch(cmd)
        }
        root.dismiss()
      }
    }
  }
}
