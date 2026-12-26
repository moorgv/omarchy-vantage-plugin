import QtQuick
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "OverviewModel.js" as Model

BarWidget {
  id: root
  moduleName: "moorgrove.vantage"
  readonly property int resolvedBarSize: root.barSize > 0
    ? root.barSize
    : (root.vertical ? Style.bar.sizeVertical : Style.bar.sizeHorizontal)

  implicitWidth: root.vertical ? root.resolvedBarSize : button.implicitWidth
  implicitHeight: root.vertical ? button.implicitHeight : root.resolvedBarSize

  // Optional preview hooks for `omarchy agent look plugin --set ...`
  property bool previewOpen: false
  property int previewWindowCount: -1
  property int previewWorkspaceCount: -1

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  readonly property bool overviewOpen: previewOpen
    || !!(root.bar && root.bar.shell && typeof root.bar.shell.isPluginOpen === "function" && root.bar.shell.isPluginOpen("moorgrove.vantage"))

  readonly property bool needsCounts: button.tooltipHovered || previewWindowCount >= 0 || previewWorkspaceCount >= 0

  readonly property var liveCounts: {
    if (!button.tooltipHovered) return { workspaces: 0, windows: 0 }
    var wsSet = {}
    var wsCount = 0
    var winCount = 0
    var toplevels = Hyprland.toplevels ? Hyprland.toplevels.values : []
    for (var i = 0; i < toplevels.length; i++) {
      var tl = toplevels[i]
      if (!tl || !tl.workspace) continue
      var wid = Number(tl.workspace.id)
      if (!Model.isValidWorkspaceId(wid)) continue
      var tipc = tl.lastIpcObject || {}
      var wtl = tl.wayland || null
      if (Model.isHelperOrHiddenWindow({
        mapped: tipc.mapped,
        hidden: tipc.hidden,
        xwayland: tipc.xwayland,
        floating: tipc.floating,
        title: tl.title !== undefined && tl.title !== null ? tl.title : tipc.title,
        size: tipc.size,
        hasParent: !!(wtl && wtl.parent),
        workspaceName: tl.workspace.name
      })) continue
      winCount++
      if (!wsSet[wid]) {
        wsSet[wid] = true
        wsCount++
      }
    }
    return { workspaces: wsCount, windows: winCount }
  }

  readonly property int displayWorkspaceCount: previewWorkspaceCount >= 0 ? previewWorkspaceCount : liveCounts.workspaces
  readonly property int displayWindowCount: previewWindowCount >= 0 ? previewWindowCount : liveCounts.windows

  readonly property string safeTooltip: needsCounts
    ? Model.sanitizeTooltipText(
        strings.t("bar.tooltip")
          .arg(strings.tn("workspaceCount", displayWorkspaceCount).arg(Commons.I18n.formatNumber(displayWorkspaceCount)))
          .arg(strings.tn("windowCount", displayWindowCount).arg(Commons.I18n.formatNumber(displayWindowCount)))
      )
    : ""

  property real wheelAccumulator: 0

  function toggleOverview(scope) {
    var payload = scope === "all" ? '{"scope":"all"}' : "{}"
    if (root.bar && root.bar.shell && typeof root.bar.shell.toggle === "function") {
      if (root.bar.shell.toggle("moorgrove.vantage", payload)) return
    }
    if (root.bar && typeof root.bar.run === "function") {
      root.bar.run("omarchy-shell shell toggle moorgrove.vantage " + Util.shellQuote(payload))
    }
  }

  function stepWorkspace(delta) {
    var dir = delta > 0 ? "m-1" : "m+1"
    Hyprland.dispatch('hl.dsp.focus({ workspace = "' + dir + '" })')
  }

  BarIconButton {
    id: button
    x: root.vertical ? 0 : (root.fixedEdge === "start" ? 0 : (root.fixedEdge === "end" ? root.width - width : (root.width - width) / 2))
    y: !root.vertical ? 0 : (root.fixedEdge === "start" ? 0 : (root.fixedEdge === "end" ? root.height - height : (root.height - height) / 2))
    width: root.vertical ? root.resolvedBarSize : implicitWidth
    height: root.vertical ? implicitHeight : root.resolvedBarSize
    bar: root.bar
    text: "\u{F056E}"
    active: root.overviewOpen
    tooltipText: root.safeTooltip
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.toggleOverview("all")
      } else {
        root.toggleOverview("active")
      }
    }
    onWheelMoved: function(delta) {
      var res = Util.wheelSteps(root.wheelAccumulator, delta)
      var steps = res && res.steps !== undefined ? res.steps : 0
      if (res && res.remainder !== undefined) root.wheelAccumulator = res.remainder
      if (steps !== 0) root.stepWorkspace(steps)
    }
  }
}
