// Pure spatial overview state, geometry projection, fuzzy search, hit-testing,
// optimistic mutations, and validated Hyprland Lua dispatch builders.
// Compatible with both Qt QML (QJSEngine) and Node.js.

var SLOTS = 10
var MAX_WORKSPACE_ID = 999
var MAX_TOOLTIP_LEN = 160
var MAX_FILTER_LEN = 80
var ADDRESS_RE = /^0x[0-9a-f]{1,32}$/i
var MONITOR_RE = /^[A-Za-z0-9._-]{1,64}$/
var SPECIAL_RE = /^special:[A-Za-z0-9_-]{1,32}$/
var MINIMIZED_WORKSPACE = "special:minimized"

function clamp(value, min, max) {
  var n = Number(value)
  if (!isFinite(n)) return min
  return Math.max(min, Math.min(max, n))
}

function isList(value) {
  return !!value && typeof value === "object" && typeof value.length === "number"
}

function toList(value) {
  if (!isList(value)) return []
  var out = []
  for (var i = 0; i < value.length; i++) out.push(value[i])
  return out
}

function normalizeAddress(addr) {
  var raw = String(addr === undefined || addr === null ? "" : addr).trim()
  if (!raw) return ""
  if (raw.slice(0, 2).toLowerCase() !== "0x") raw = "0x" + raw
  if (!ADDRESS_RE.test(raw)) return ""
  return "0x" + raw.slice(2).toLowerCase()
}

function isValidWorkspaceId(id) {
  var n = Number(id)
  return isFinite(n) && Math.floor(n) === n && n >= 1 && n <= MAX_WORKSPACE_ID
}

function isValidMonitorName(name) {
  return typeof name === "string" && MONITOR_RE.test(name)
}

function isValidSpecialWorkspace(name) {
  return typeof name === "string" && SPECIAL_RE.test(name)
}

function sanitizeTooltipText(value) {
  var s = String(value === undefined || value === null ? "" : value)
  // Remove C0/C1 control characters and BiDi/zero-width characters
  s = s.replace(/[\u0000-\u001F\u007F-\u009F\u200B-\u200D\u202A-\u202E\u2066-\u2069\uFEFF]/g, " ")
  s = s.replace(/\s+/g, " ").trim()
  // Truncate before escaping so HTML entities are never split in half
  if (s.length > MAX_TOOLTIP_LEN) s = s.slice(0, MAX_TOOLTIP_LEN - 1) + "…"
  // Neutralize markup so AutoText tooltip sinks can never parse rich text
  s = s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
  return s
}

function sanitizePlainText(value, maxLen) {
  var limit = maxLen > 0 ? maxLen : 120
  var s = String(value === undefined || value === null ? "" : value)
  s = s.replace(/[\u0000-\u001F\u007F-\u009F\u200B-\u200D\u202A-\u202E\u2066-\u2069\uFEFF]/g, " ")
  s = s.replace(/\s+/g, " ").trim()
  if (s.length > limit) s = s.slice(0, limit - 1) + "…"
  return s
}

function sanitizePreviewLine(value, maxLen) {
  var limit = maxLen > 0 ? maxLen : 120
  var s = String(value === undefined || value === null ? "" : value)
  s = s.replace(/[\u0000-\u001F\u007F-\u009F\u200B-\u200D\u202A-\u202E\u2066-\u2069\uFEFF]/g, " ")
  s = s.replace(/\s+$/, "")
  if (s.length > limit) s = s.slice(0, limit - 1) + "…"
  return s
}

function escapeLuaString(value) {
  return String(value === undefined || value === null ? "" : value)
    .replace(/\\/g, "\\\\")
    .replace(/"/g, '\\"')
    .replace(/\r/g, "\\r")
    .replace(/\n/g, "\\n")
}

// -------------------------------------------------- Omarchy workspace blocks

function parseBlocksFile(text) {
  var blocks = {}
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim()
    if (!line) continue
    var fields = lines[i].split("\t")
    if (fields.length >= 2) {
      var blockNum = parseInt(fields[0], 10)
      var connector = String(fields[1] || "").trim()
      if (isFinite(blockNum) && blockNum >= 0 && blockNum < 100 && isValidMonitorName(connector)) {
        blocks[connector] = blockNum
      }
    }
  }
  return blocks
}

function blockOf(id) {
  var n = Number(id)
  if (!isFinite(n) || n < 1) return 0
  return Math.floor((n - 1) / SLOTS)
}

function slotOf(id) {
  var n = Number(id)
  if (!isFinite(n) || n < 1) return 1
  return ((n - 1) % SLOTS) + 1
}

function slotLabel(id) {
  var slot = slotOf(id)
  return slot === SLOTS ? "0" : String(slot)
}

function nextFreeWorkspaceId(block, existingIds) {
  var b = Math.max(0, Math.floor(Number(block) || 0))
  var base = b * SLOTS
  var used = {}
  var list = existingIds || []
  for (var i = 0; i < list.length; i++) {
    var id = Number(list[i])
    if (isValidWorkspaceId(id)) used[id] = true
  }
  for (var slot = 1; slot <= SLOTS; slot++) {
    var candidate = base + slot
    if (!used[candidate] && candidate <= MAX_WORKSPACE_ID) return candidate
  }
  return -1
}

function logicalMonitorRect(monitor) {
  var m = monitor || {}
  var x = Number(m.x)
  var y = Number(m.y)
  var w = Number(m.width)
  var h = Number(m.height)
  var scale = Number(m.scale)
  var transform = Math.floor(Number(m.transform) || 0)

  if (!isFinite(x)) x = 0
  if (!isFinite(y)) y = 0
  if (!isFinite(w) || w <= 0) w = 1920
  if (!isFinite(h) || h <= 0) h = 1080
  if (!isFinite(scale) || scale <= 0) scale = 1

  var lw = w / scale
  var lh = h / scale
  if (Math.abs(transform % 2) === 1) {
    var tmp = lw
    lw = lh
    lh = tmp
  }
  var res = isList(m.reserved) && m.reserved.length >= 4 ? m.reserved : null
  var rLeft = res ? Math.max(0, Number(res[0]) || 0) : 0
  var rTop = res ? Math.max(0, Number(res[1]) || 0) : 0
  var rRight = res ? Math.max(0, Number(res[2]) || 0) : 0
  var rBottom = res ? Math.max(0, Number(res[3]) || 0) : 0
  return {
    x: x,
    y: y,
    width: Math.max(1, Math.round(lw)),
    height: Math.max(1, Math.round(lh)),
    reserved: [rLeft, rTop, rRight, rBottom],
    _logical: true
  }
}

function isHelperOrHiddenWindow(win) {
  if (!win) return true
  if (win.mapped === false || win.hidden === true) return true
  var wsName = win.workspaceName !== undefined ? String(win.workspaceName)
    : (win.workspace && win.workspace.name !== undefined ? String(win.workspace.name) : "")
  // Transient dialogs belong to their parent unless minimized to the dock
  if (win.hasParent === true && wsName !== MINIMIZED_WORKSPACE) return true
  if (isList(win.size) && win.size.length >= 2) {
    var sw = Number(win.size[0])
    var sh = Number(win.size[1])
    if (isFinite(sw) && isFinite(sh)) {
      if (sw <= 1 || sh <= 1) return true
      var rawTitle = win.title !== undefined && win.title !== null ? String(win.title).trim() : ""
      // Tiny untitled floating XWayland helper/popup windows (e.g. Steam 82x80 ghost window)
      if (win.xwayland === true && win.floating === true && !rawTitle && sw <= 160 && sh <= 160) {
        return true
      }
    }
  }
  return false
}

// -------------------------------------------------- window projection & sort

function sortWindowsForPaint(windows) {
  var list = toList(windows)
  list.sort(function(a, b) {
    var af = a && a.floating ? 1 : 0
    var bf = b && b.floating ? 1 : 0
    if (af !== bf) return af - bf
    // Higher focusHistoryID means older focus -> paint underneath newer focus
    var ah = a && isFinite(Number(a.focusHistoryID)) ? Number(a.focusHistoryID) : 0
    var bh = b && isFinite(Number(b.focusHistoryID)) ? Number(b.focusHistoryID) : 0
    if (ah !== bh) return bh - ah
    return String(a && a.address || "").localeCompare(String(b && b.address || ""))
  })
  return list
}

function projectWindowRect(win, monitor, canvasW, canvasH, padding) {
  var cw = Math.max(1, Number(canvasW) || 1)
  var ch = Math.max(1, Number(canvasH) || 1)
  var pad = isFinite(Number(padding)) ? Math.max(0, Number(padding)) : 3
  var innerW = Math.max(1, cw - pad * 2)
  var innerH = Math.max(1, ch - pad * 2)

  var mon = (monitor && monitor._logical === true) ? monitor : logicalMonitorRect(monitor)
  var res = isList(mon.reserved) && mon.reserved.length >= 4 ? mon.reserved : [0, 0, 0, 0]
  var areaX = mon.x + res[0]
  var areaY = mon.y + res[1]
  var areaW = Math.max(1, mon.width - res[0] - res[2])
  var areaH = Math.max(1, mon.height - res[1] - res[3])

  var at = win && isList(win.at) && win.at.length >= 2 ? win.at : [areaX, areaY]
  var size = win && isList(win.size) && win.size.length >= 2 ? win.size : [areaW, areaH]

  var wx = Number(at[0])
  var wy = Number(at[1])
  var ww = Number(size[0])
  var wh = Number(size[1])

  if (!isFinite(wx)) wx = areaX
  if (!isFinite(wy)) wy = areaY
  if (!isFinite(ww) || ww <= 0) ww = areaW
  if (!isFinite(wh) || wh <= 0) wh = areaH

  // Handle fullscreen windows spanning the whole card cleanly
  if (win && win.fullscreen) {
    return {
      x: pad,
      y: pad,
      width: innerW,
      height: innerH
    }
  }

  var relX = (wx - areaX) / areaW
  var relY = (wy - areaY) / areaH
  var relW = ww / areaW
  var relH = wh / areaH

  // Clamp coordinates into monitor bounds so off-edge floating windows stay visible
  if (relW >= 1) {
    relW = 1
    relX = 0
  }
  if (relH >= 1) {
    relH = 1
    relY = 0
  }
  relX = clamp(relX, 0, Math.max(0, 1 - relW))
  relY = clamp(relY, 0, Math.max(0, 1 - relH))

  var gap = Math.min(3, Math.max(1, pad))
  var rx = pad + relX * innerW
  var ry = pad + relY * innerH
  var rw = relW * innerW
  var rh = relH * innerH

  // Minimum readable tile footprint without inflating small floating helpers
  var minW = Math.min(innerW, Math.max(20, innerW * 0.08))
  var minH = Math.min(innerH, Math.max(16, innerH * 0.08))

  if (rw < minW) {
    var dw = minW - rw
    rw = minW
    rx = clamp(rx - dw * 0.5, pad, pad + innerW - rw)
  }
  if (rh < minH) {
    var dh = minH - rh
    rh = minH
    ry = clamp(ry - dh * 0.5, pad, pad + innerH - rh)
  }

  // Apply subtle inner inset for crisp tile separation
  var insetX = Math.min(gap * 0.5, Math.max(0, (rw - 12) * 0.5))
  var insetY = Math.min(gap * 0.5, Math.max(0, (rh - 12) * 0.5))
  rx += insetX
  ry += insetY
  rw = Math.max(12, rw - insetX * 2)
  rh = Math.max(12, rh - insetY * 2)

  return {
    x: Math.round(rx),
    y: Math.round(ry),
    width: Math.round(rw),
    height: Math.round(rh)
  }
}

// -------------------------------------------------- fuzzy search & filtering

function isSubsequence(needle, haystack) {
  var ni = 0
  var hi = 0
  while (ni < needle.length && hi < haystack.length) {
    if (needle.charAt(ni) === haystack.charAt(hi)) ni++
    hi++
  }
  return ni === needle.length
}

function matchWindowTokens(win, tokens) {
  if (!tokens || tokens.length === 0) return { matched: true, score: 0 }
  if (!win) return { matched: false, score: -1 }

  var title = String(win.title || "").toLowerCase()
  var appClass = String(win.appClass || win["class"] || "").toLowerCase()
  var appName = String(win.appName || "").toLowerCase()
  var wsSlot = String(win.workspaceSlot !== undefined ? win.workspaceSlot : "").toLowerCase()
  var wsName = String(win.workspaceName || "").toLowerCase()

  var fields = [
    { text: appClass, weight: 40 },
    { text: appName, weight: 38 },
    { text: title, weight: 30 },
    { text: wsName, weight: 18 },
    { text: wsSlot, weight: 15 }
  ]

  var totalScore = 0

  for (var t = 0; t < tokens.length; t++) {
    var tok = tokens[t]
    var best = -1

    for (var f = 0; f < fields.length; f++) {
      var hay = fields[f].text
      if (!hay) continue
      if (hay === tok) {
        best = Math.max(best, fields[f].weight + 60)
      } else if (hay.indexOf(tok) === 0) {
        best = Math.max(best, fields[f].weight + 40)
      } else if (hay.indexOf(tok) !== -1) {
        best = Math.max(best, fields[f].weight + 20)
      } else if (tok.length >= 2 && isSubsequence(tok, hay)) {
        best = Math.max(best, Math.max(1, fields[f].weight - tok.length))
      }
    }

    if (best < 0) return { matched: false, score: -1 }
    totalScore += best
  }

  return { matched: true, score: totalScore }
}

function tokenizeQuery(query) {
  var q = String(query || "").trim().toLowerCase()
  if (!q) return []
  return q.split(/\s+/).filter(function(t) { return t.length > 0 })
}

function matchWindow(win, query) {
  return matchWindowTokens(win, tokenizeQuery(query))
}

function normalizeFilter(query) {
  var q = String(query || "").replace(/[\u0000-\u001F\u007F-\u009F]/g, "")
  if (q.length > MAX_FILTER_LEN) q = q.slice(0, MAX_FILTER_LEN)
  return q
}

// -------------------------------------------------- monitor & workspace grouping

function normalizeWindow(win) {
  if (!win) return null
  if (isHelperOrHiddenWindow(win)) return null
  var address = normalizeAddress(win.address)
  if (!address) return null
  var wsId = win.workspaceId !== undefined ? Number(win.workspaceId)
    : (win.workspace && win.workspace.id !== undefined ? Number(win.workspace.id) : -1)
  var wsName = win.workspaceName !== undefined ? String(win.workspaceName)
    : (win.workspace && win.workspace.name !== undefined ? String(win.workspace.name) : "")

  var rawClass = win.appClass || win["class"] || win.initialClass || ""
  var rawTitle = win.title || rawClass || "Window"
  var rawAppName = win.appName || rawClass || ""

  return {
    address: address,
    title: sanitizePlainText(rawTitle, 140),
    appClass: sanitizePlainText(rawClass, 80),
    appName: sanitizePlainText(rawAppName, 80),
    iconSource: String(win.iconSource || ""),
    workspaceId: isFinite(wsId) ? Math.floor(wsId) : -1,
    workspaceName: sanitizePlainText(wsName, 64),
    at: isList(win.at) && win.at.length >= 2 ? [Number(win.at[0]) || 0, Number(win.at[1]) || 0] : [0, 0],
    size: isList(win.size) && win.size.length >= 2 ? [Number(win.size[0]) || 800, Number(win.size[1]) || 600] : [800, 600],
    floating: !!win.floating,
    fullscreen: !!win.fullscreen,
    pinned: !!win.pinned,
    urgent: !!win.urgent,
    focused: !!win.focused,
    focusHistoryID: isFinite(Number(win.focusHistoryID)) ? Number(win.focusHistoryID) : 0,
    wayland: win.wayland || null,
    previewKind: String(win.previewKind || ""),
    previewAccent: String(win.previewAccent || ""),
    previewImage: (function(val) {
      var s = String(val || "").trim()
      if (!s || s.length > 512) return ""
      if (s.indexOf("file://") !== 0) return ""
      if (s.indexOf("..") >= 0) return ""
      if (/[\u0000-\u001F\u007F]/.test(s)) return ""
      return s
    })(win.previewImage),
    previewSubtitle: sanitizePlainText(win.previewSubtitle || "", 80),
    previewLines: isList(win.previewLines) ? toList(win.previewLines).slice(0, 14).map(function(line) {
      return sanitizePreviewLine(line, 120)
    }) : []
  }
}

function buildMonitorGroups(monitors, workspaces, windows, blocks, options) {
  var opts = options || {}
  var scope = opts.scope === "all" ? "all" : "active"
  var query = normalizeFilter(opts.filter || "")
  var trimmedQuery = query.trim()
  var queryTokens = tokenizeQuery(trimmedQuery)
  var blockMap = blocks || {}

  var monList = isList(monitors) ? toList(monitors) : []
  if (monList.length === 0) {
    monList.push({
      id: 0,
      name: "DP-1",
      x: 0,
      y: 0,
      width: 1920,
      height: 1080,
      scale: 1,
      transform: 0,
      focused: true,
      activeWorkspaceId: 1
    })
  }

  // Sort focused monitor first, then by x position
  monList.sort(function(a, b) {
    var af = a && a.focused ? 0 : 1
    var bf = b && b.focused ? 0 : 1
    if (af !== bf) return af - bf
    return (Number(a && a.x) || 0) - (Number(b && b.x) || 0)
  })

  var wsById = {}
  var wsIdSeen = {}
  var allWsIds = []
  var wsList = isList(workspaces) ? toList(workspaces) : []
  for (var wi = 0; wi < wsList.length; wi++) {
    var ws = wsList[wi]
    if (!ws) continue
    var wid = Number(ws.id)
    if (isValidWorkspaceId(wid) && !wsIdSeen[wid]) {
      wsIdSeen[wid] = true
      wsById[wid] = ws
      allWsIds.push(wid)
    } else if (isValidWorkspaceId(wid)) {
      wsById[wid] = ws
    }
  }

  // Group normalized windows by regular workspaceId or special workspace name
  var regularWindowsByWs = {}
  var specialWindowsByName = {}
  var totalRegularWindows = 0
  var rawWins = isList(windows) ? windows : []
  for (var i = 0; i < rawWins.length; i++) {
    var norm = normalizeWindow(rawWins[i])
    if (!norm) continue
    if (isValidSpecialWorkspace(norm.workspaceName)) {
      if (!specialWindowsByName[norm.workspaceName]) specialWindowsByName[norm.workspaceName] = []
      specialWindowsByName[norm.workspaceName].push(norm)
    } else if (isValidWorkspaceId(norm.workspaceId)) {
      if (!regularWindowsByWs[norm.workspaceId]) regularWindowsByWs[norm.workspaceId] = []
      regularWindowsByWs[norm.workspaceId].push(norm)
      if (!wsIdSeen[norm.workspaceId]) {
        wsIdSeen[norm.workspaceId] = true
        allWsIds.push(norm.workspaceId)
      }
      totalRegularWindows++
    }
  }

  // Build monitor groups
  var groups = []
  var activeWorkspaceCount = 0
  var matchCount = 0
  var firstMatch = null
  var bestMatchScore = -1

  // Map monitor name -> unique assigned block
  var monBlocks = {}
  var usedBlocks = {}
  var monByName = {}
  var monByBlock = {}
  for (var mi = 0; mi < monList.length; mi++) {
    var mon = monList[mi]
    var mName = String(mon.name || ("MON-" + mi))
    monByName[mName] = mName
    var activeId = mon.activeWorkspaceId !== undefined ? Number(mon.activeWorkspaceId)
      : (mon.activeWorkspace && mon.activeWorkspace.id !== undefined ? Number(mon.activeWorkspace.id) : 1)
    var assigned
    if (blockMap[mName] !== undefined) {
      assigned = Number(blockMap[mName])
    } else if (isValidWorkspaceId(activeId) && !usedBlocks[blockOf(activeId)]) {
      assigned = blockOf(activeId)
    } else {
      assigned = mi
      while (usedBlocks[assigned]) assigned++
    }
    usedBlocks[assigned] = true
    monBlocks[mName] = assigned
    if (monByBlock[assigned] === undefined) monByBlock[assigned] = mName
  }

  var firstMonName = String(monList[0].name || "MON-0")

  // Decide exactly one owning monitor per workspace so visiting workspaces are never duplicated
  var wsOwnerMon = {}
  for (var oi0 = 0; oi0 < allWsIds.length; oi0++) {
    var owid = allWsIds[oi0]
    var ows = wsById[owid]
    var owsMonName = ows && ows.monitorName
      ? String(ows.monitorName)
      : (ows && ows.monitor && ows.monitor.name ? String(ows.monitor.name) : "")
    if (owsMonName && monByName[owsMonName]) {
      wsOwnerMon[owid] = owsMonName
    } else if (monByBlock[blockOf(owid)] !== undefined) {
      wsOwnerMon[owid] = monByBlock[blockOf(owid)]
    } else {
      wsOwnerMon[owid] = firstMonName
    }
  }

  // Also track every monitor's active workspace ID so nextFreeWorkspaceId never duplicates it
  var activeIdSet = {}
  var monActiveIds = []
  for (var mai = 0; mai < monList.length; mai++) {
    var maMon = monList[mai]
    var maName = String(maMon.name || ("MON-" + mai))
    var maBase = monBlocks[maName] * SLOTS
    var maId = maMon.activeWorkspaceId !== undefined ? Number(maMon.activeWorkspaceId)
      : (maMon.activeWorkspace && maMon.activeWorkspace.id !== undefined ? Number(maMon.activeWorkspace.id) : maBase + 1)
    monActiveIds.push(maId)
    if (isValidWorkspaceId(maId)) activeIdSet[maId] = true
  }

  var occupiedExisting = []
  for (var oi = 0; oi < allWsIds.length; oi++) {
    var oid = allWsIds[oi]
    if ((regularWindowsByWs[oid] || []).length > 0 || activeIdSet[oid]) {
      occupiedExisting.push(oid)
    }
  }
  for (var mk in activeIdSet) {
    if (activeIdSet.hasOwnProperty(mk) && !wsIdSeen[Number(mk)]) {
      occupiedExisting.push(Number(mk))
    }
  }

  for (var mg = 0; mg < monList.length; mg++) {
    var m = monList[mg]
    var monName = String(m.name || ("MON-" + mg))
    var rect = logicalMonitorRect(m)
    var block = monBlocks[monName]
    var base = block * SLOTS
    var monActiveId = monActiveIds[mg]

    var idSet = {}
    var ids = []
    var guestIds = []

    function pushUnique(targetArr, idVal) {
      if (!isValidWorkspaceId(idVal) || idSet[idVal]) return
      idSet[idVal] = true
      targetArr.push(idVal)
    }

    if (scope === "all") {
      for (var slot = 1; slot <= SLOTS; slot++) {
        pushUnique(ids, base + slot)
      }
    } else {
      if (isValidWorkspaceId(monActiveId)) {
        if (blockOf(monActiveId) === block) pushUnique(ids, monActiveId)
        else pushUnique(guestIds, monActiveId)
      }
    }

    // Add occupied workspaces assigned to this monitor (native block or single visiting owner)
    for (var ai = 0; ai < allWsIds.length; ai++) {
      var candidateId = allWsIds[ai]
      var candidateWins = regularWindowsByWs[candidateId] || []
      var isOccupied = candidateWins.length > 0
      if (!isOccupied && scope === "active") continue
      if (wsOwnerMon[candidateId] !== monName) continue

      if (blockOf(candidateId) === block) {
        if (isOccupied || candidateId === monActiveId) pushUnique(ids, candidateId)
      } else {
        if (isOccupied || candidateId === monActiveId) pushUnique(guestIds, candidateId)
      }
    }

    ids.sort(function(a, b) { return a - b })
    guestIds.sort(function(a, b) { return a - b })
    var orderedIds = ids.concat(guestIds)

    // Ensure at least one workspace card per monitor
    if (orderedIds.length === 0) orderedIds.push(base + 1)

    var cards = []
    for (var ci = 0; ci < orderedIds.length; ci++) {
      var cid = orderedIds[ci]
      var wsObj = wsById[cid] || null
      var cardWins = sortWindowsForPaint(regularWindowsByWs[cid] || [])
      var isGuest = blockOf(cid) !== block
      var slotNum = slotOf(cid)
      var wsLabel = wsObj && wsObj.name ? sanitizePlainText(wsObj.name, 32) : String(slotNum)
      var cardMatches = 0

      // Mutate freshly normalized window objects directly (no extra clone)
      for (var wj = 0; wj < cardWins.length; wj++) {
        var cw = cardWins[wj]
        cw.workspaceSlot = slotNum
        cw.workspaceLabel = wsLabel
        var mr = matchWindowTokens(cw, queryTokens)
        cw.matched = mr.matched
        cw.matchScore = mr.score
        if (mr.matched) {
          cardMatches++
          matchCount++
          if (trimmedQuery && mr.score > bestMatchScore) {
            bestMatchScore = mr.score
            firstMatch = {
              address: cw.address,
              workspaceId: cid,
              workspaceName: "",
              monitorName: monName,
              isSpecial: false
            }
          }
        }
      }

      if (cardWins.length > 0) activeWorkspaceCount++

      cards.push({
        id: cid,
        slot: slotNum,
        slotLabel: slotLabel(cid),
        name: wsLabel,
        monitorName: monName,
        monitorBlock: block,
        monitorRect: rect,
        isActive: cid === monActiveId,
        isGuest: isGuest,
        occupied: cardWins.length > 0,
        windowCount: cardWins.length,
        matchCount: cardMatches,
        windows: cardWins
      })
    }

    var nextFreeId = nextFreeWorkspaceId(block, occupiedExisting)

    groups.push({
      name: monName,
      block: block,
      focused: !!m.focused,
      rect: rect,
      aspectRatio: rect.width / rect.height,
      activeWorkspaceId: monActiveId,
      nextFreeId: nextFreeId,
      nextFreeSlot: nextFreeId > 0 ? slotOf(nextFreeId) : -1,
      cards: cards
    })
  }

  // Build special workspaces list (scratchpad, qconsole, minimized, etc.)
  var specials = []
  var specialNames = Object.keys(specialWindowsByName).sort()
  for (var si = 0; si < specialNames.length; si++) {
    var sName = specialNames[si]
    var sWins = sortWindowsForPaint(specialWindowsByName[sName] || [])
    var sShort = sName.replace(/^special:/, "")
    var sMatchCount = 0
    for (var sw = 0; sw < sWins.length; sw++) {
      var swObj = sWins[sw]
      swObj.workspaceSlot = sShort
      swObj.workspaceLabel = sShort
      var smr = matchWindowTokens(swObj, queryTokens)
      swObj.matched = smr.matched
      swObj.matchScore = smr.score
      if (smr.matched) {
        sMatchCount++
        matchCount++
        if (trimmedQuery && smr.score > bestMatchScore) {
          bestMatchScore = smr.score
          firstMatch = {
            address: swObj.address,
            workspaceId: -1,
            workspaceName: sName,
            monitorName: groups[0].name,
            isSpecial: true
          }
        }
      }
    }

    specials.push({
      name: sName,
      shortName: sShort,
      isMinimized: sName === MINIMIZED_WORKSPACE,
      windowCount: sWins.length,
      matchCount: sMatchCount,
      windows: sWins
    })
  }

  return {
    groups: groups,
    specials: specials,
    scope: scope,
    filter: trimmedQuery,
    totalWorkspaces: activeWorkspaceCount,
    totalWindows: totalRegularWindows,
    matchCount: matchCount,
    firstMatch: firstMatch
  }
}

function filterSummary(groups, specials, query) {
  var q = normalizeFilter(query || "").trim()
  var tokens = tokenizeQuery(q)
  var count = 0
  var first = null
  var bestScore = -1
  var matchedMap = {}
  var gList = isList(groups) ? groups : []
  for (var gi = 0; gi < gList.length; gi++) {
    var grp = gList[gi]
    var cards = grp && isList(grp.cards) ? grp.cards : []
    for (var ci = 0; ci < cards.length; ci++) {
      var card = cards[ci]
      var wins = card && isList(card.windows) ? card.windows : []
      for (var wi = 0; wi < wins.length; wi++) {
        var win = wins[wi]
        var r = matchWindowTokens(win, tokens)
        if (r.matched) {
          count++
          if (win && win.address) matchedMap[win.address] = true
          if (r.score > bestScore) {
            bestScore = r.score
            first = {
              address: win.address,
              workspaceId: card.id,
              workspaceName: "",
              monitorName: grp.name,
              isSpecial: false
            }
          }
        }
      }
    }
  }
  var sList = isList(specials) ? specials : []
  for (var si = 0; si < sList.length; si++) {
    var spec = sList[si]
    var sws = spec && isList(spec.windows) ? spec.windows : []
    for (var swi = 0; swi < sws.length; swi++) {
      var swin = sws[swi]
      var sr = matchWindowTokens(swin, tokens)
      if (sr.matched) {
        count++
        if (swin && swin.address) matchedMap[swin.address] = true
        if (sr.score > bestScore) {
          bestScore = sr.score
          first = {
            address: swin.address,
            workspaceId: -1,
            workspaceName: spec.name,
            monitorName: gList.length > 0 && gList[0] ? gList[0].name : "",
            isSpecial: true
          }
        }
      }
    }
  }
  return { count: count, first: q ? first : null, matchedMap: matchedMap, hasQuery: q.length > 0 }
}

// -------------------------------------------------- grid layout calculator

function computeGridMetrics(cardCount, availW, availH, aspectRatio, gap, headerHeight) {
  var count = Math.max(1, Math.floor(Number(cardCount) || 1))
  var aw = Math.max(200, Number(availW) || 1000)
  var ah = Math.max(140, Number(availH) || 600)
  var aspect = isFinite(Number(aspectRatio)) && Number(aspectRatio) > 0.3 ? Number(aspectRatio) : (16 / 10)
  var g = isFinite(Number(gap)) && Number(gap) >= 0 ? Number(gap) : 16
  var hh = isFinite(Number(headerHeight)) && Number(headerHeight) >= 0 ? Number(headerHeight) : 28

  var bestCols = 1
  var bestRows = count
  var bestW = 0
  var bestH = 0
  var bestArea = -1

  var maxCols = Math.min(count, 5)
  for (var cols = 1; cols <= maxCols; cols++) {
    var rows = Math.ceil(count / cols)
    // Prefer balanced rows when count is e.g. 4 (2x2 instead of 3+1)
    var maxCellW = (aw - g * (cols - 1)) / cols
    var maxCellH = (ah - g * (rows - 1)) / rows
    var maxCanvasH = maxCellH - hh
    if (maxCellW <= 20 || maxCanvasH <= 20) continue

    var canvasW = maxCellW
    var canvasH = canvasW / aspect
    if (canvasH > maxCanvasH) {
      canvasH = maxCanvasH
      canvasW = canvasH * aspect
    }

    // Cap single/double cards so they stay elegant rather than wall-to-wall
    var softMaxW = count === 1 ? aw * 0.62 : (count === 2 ? aw * 0.48 : aw)
    if (canvasW > softMaxW) {
      canvasW = softMaxW
      canvasH = canvasW / aspect
    }

    var area = canvasW * canvasH
    // Strongly prefer clean, fully balanced rows (e.g. 5x2 for 10, 3x2 for 6, 2x2 for 4)
    var lastRowCount = count % cols === 0 ? cols : count % cols
    var balanceFactor = lastRowCount === cols
      ? (rows <= 2 ? (cols >= 4 ? 1.65 : 1.25) : 1.18)
      : ((rows > 1 && lastRowCount === 1) ? 0.85 : 1.0)
    var score = area * balanceFactor

    if (score > bestArea) {
      bestArea = score
      bestCols = cols
      bestRows = rows
      bestW = canvasW
      bestH = canvasH
    }
  }

  if (bestW <= 0 || bestH <= 0) {
    bestCols = Math.min(count, 2)
    bestRows = Math.ceil(count / bestCols)
    bestW = Math.max(140, (aw - g * (bestCols - 1)) / bestCols)
    bestH = bestW / aspect
  }

  return {
    columns: bestCols,
    rows: bestRows,
    cardWidth: Math.floor(bestW),
    canvasHeight: Math.floor(bestH),
    cardHeight: Math.floor(bestH + hh),
    gap: g
  }
}

// -------------------------------------------------- drag & drop hit testing

function findDropTarget(x, y, targets) {
  var px = Number(x)
  var py = Number(y)
  if (!isFinite(px) || !isFinite(py) || !isList(targets)) return null
  var best = null
  var bestPriority = -1

  for (var i = 0; i < targets.length; i++) {
    var t = targets[i]
    if (!t) continue
    var tx = Number(t.x)
    var ty = Number(t.y)
    var tw = Number(t.width)
    var th = Number(t.height)
    if (tw <= 0 || th <= 0) continue
    if (px >= tx && px <= tx + tw && py >= ty && py <= ty + th) {
      var priority = Number(t.priority)
      if (!isFinite(priority)) {
        if (t.kind === "close" || t.kind === "scratchpad") priority = 30
        else if (t.kind === "new-workspace") priority = 20
        else priority = 10
      }
      if (priority >= bestPriority) {
        bestPriority = priority
        best = t
      }
    }
  }
  return best
}

// -------------------------------------------------- optimistic local mutations

function cloneSnapshot(snapshot) {
  var s = snapshot || {}
  var mons = toList(s.monitors)
  var wss = toList(s.workspaces)
  var wins = toList(s.windows)
  return {
    monitors: mons.map(function(m) { return Object.assign({}, m) }),
    workspaces: wss.map(function(w) { return Object.assign({}, w) }),
    windows: wins.map(function(w) {
      return Object.assign({}, w, {
        at: isList(w.at) ? toList(w.at) : [0, 0],
        size: isList(w.size) ? toList(w.size) : [800, 600],
        previewLines: isList(w.previewLines) ? toList(w.previewLines) : []
      })
    }),
    blocks: Object.assign({}, s.blocks || {})
  }
}

function ownerMonitorForWorkspace(workspaces, monitors, blocks, wsId) {
  var targetBlock = blockOf(wsId)
  var monList = toList(monitors)
  var monName = monList.length > 0 && monList[0] ? monList[0].name : "DP-1"
  var bMap = blocks || {}
  for (var mi = 0; mi < monList.length; mi++) {
    var m = monList[mi]
    if (!m) continue
    var b = bMap[m.name] !== undefined ? bMap[m.name] : mi
    if (b === targetBlock) {
      monName = m.name
      break
    }
  }
  return monName
}

function ensureWorkspaceEntry(workspaces, monitors, blocks, wsId) {
  for (var wi = 0; wi < workspaces.length; wi++) {
    if (workspaces[wi] && Number(workspaces[wi].id) === wsId) return
  }
  workspaces.push({
    id: wsId,
    name: String(slotOf(wsId)),
    monitorName: ownerMonitorForWorkspace(workspaces, monitors, blocks, wsId)
  })
}

function applyOptimisticMove(snapshot, address, targetWorkspaceId, targetSpecialName) {
  var s = snapshot || {}
  var addr = normalizeAddress(address)
  if (!addr) return s

  var targetSpecial = targetSpecialName && isValidSpecialWorkspace(targetSpecialName) ? targetSpecialName : ""
  var targetWsId = isValidWorkspaceId(targetWorkspaceId) ? Number(targetWorkspaceId) : -1
  if (!targetSpecial && targetWsId < 1) return s

  var srcWins = toList(s.windows)
  var idx = -1
  for (var i = 0; i < srcWins.length; i++) {
    if (srcWins[i] && normalizeAddress(srcWins[i].address) === addr) {
      idx = i
      break
    }
  }
  if (idx < 0) return s

  var nextWins = srcWins.slice()
  var updated = Object.assign({}, nextWins[idx])
  var nextWorkspaces = toList(s.workspaces)

  if (targetSpecial) {
    updated.workspaceId = -99
    updated.workspaceName = targetSpecial
  } else {
    updated.workspaceId = targetWsId
    updated.workspaceName = String(slotOf(targetWsId))
    ensureWorkspaceEntry(nextWorkspaces, s.monitors, s.blocks, targetWsId)
  }
  nextWins[idx] = updated

  return {
    monitors: s.monitors || [],
    workspaces: nextWorkspaces,
    windows: nextWins,
    blocks: s.blocks || {}
  }
}

function applyOptimisticSwap(snapshot, wsIdA, wsIdB) {
  var s = snapshot || {}
  var a = Number(wsIdA)
  var b = Number(wsIdB)
  if (!isValidWorkspaceId(a) || !isValidWorkspaceId(b) || a === b) return s

  var srcWins = toList(s.windows)
  var changed = false
  var nextWins = srcWins.slice()
  for (var i = 0; i < nextWins.length; i++) {
    var w = nextWins[i]
    if (!w || isValidSpecialWorkspace(w.workspaceName)) continue
    if (Number(w.workspaceId) === a) {
      nextWins[i] = Object.assign({}, w, { workspaceId: b, workspaceName: String(slotOf(b)) })
      changed = true
    } else if (Number(w.workspaceId) === b) {
      nextWins[i] = Object.assign({}, w, { workspaceId: a, workspaceName: String(slotOf(a)) })
      changed = true
    }
  }
  if (!changed) return s

  var nextWorkspaces = toList(s.workspaces)
  ensureWorkspaceEntry(nextWorkspaces, s.monitors, s.blocks, a)
  ensureWorkspaceEntry(nextWorkspaces, s.monitors, s.blocks, b)

  return {
    monitors: s.monitors || [],
    workspaces: nextWorkspaces,
    windows: nextWins,
    blocks: s.blocks || {}
  }
}

function applyOptimisticClose(snapshot, address) {
  var s = snapshot || {}
  var addr = normalizeAddress(address)
  if (!addr) return s
  var srcWins = toList(s.windows)
  var nextWins = srcWins.filter(function(w) {
    return !w || normalizeAddress(w.address) !== addr
  })
  if (nextWins.length === srcWins.length) return s
  return {
    monitors: s.monitors || [],
    workspaces: s.workspaces || [],
    windows: nextWins,
    blocks: s.blocks || {}
  }
}

function applyOptimisticToggleFloat(snapshot, address) {
  var s = snapshot || {}
  var addr = normalizeAddress(address)
  if (!addr) return s
  var srcWins = toList(s.windows)
  var idx = -1
  for (var i = 0; i < srcWins.length; i++) {
    if (srcWins[i] && normalizeAddress(srcWins[i].address) === addr) {
      idx = i
      break
    }
  }
  if (idx < 0) return s
  var nextWins = srcWins.slice()
  nextWins[idx] = Object.assign({}, nextWins[idx], { floating: !nextWins[idx].floating })
  return {
    monitors: s.monitors || [],
    workspaces: s.workspaces || [],
    windows: nextWins,
    blocks: s.blocks || {}
  }
}

// -------------------------------------------------- validated Hyprland Lua dispatchers

function buildFocusWorkspaceDispatch(workspaceId, monitorName, monitorBlock) {
  if (!isValidWorkspaceId(workspaceId)) return null
  var wid = Number(workspaceId)
  if (monitorName && isValidMonitorName(monitorName) && isFinite(Number(monitorBlock)) && blockOf(wid) === Number(monitorBlock)) {
    return 'o.workspaces.focus(' + slotOf(wid) + ', "' + escapeLuaString(monitorName) + '")'
  }
  return 'hl.dsp.focus({ workspace = "' + wid + '" })'
}

function buildFocusWindowDispatch(address, wasMinimized, activeWorkspaceId) {
  var addr = normalizeAddress(address)
  if (!addr) return null
  var safeAddr = escapeLuaString(addr)
  if (wasMinimized) {
    if (!isValidWorkspaceId(activeWorkspaceId)) return null
    var targetWs = Number(activeWorkspaceId)
    return 'function()\n' +
      '  local w = hl.get_window("address:' + safeAddr + '")\n' +
      '  if not w then return end\n' +
      '  hl.dispatch(hl.dsp.window.move({ workspace = "' + targetWs + '", follow = false, window = w }))\n' +
      '  hl.dispatch(hl.dsp.focus({ window = w }))\n' +
      '  if w.floating then hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = w })) end\n' +
      'end'
  }
  return 'function()\n' +
    '  local w = hl.get_window("address:' + safeAddr + '")\n' +
    '  if not w then return end\n' +
    '  hl.dispatch(hl.dsp.focus({ window = w }))\n' +
    '  if w.floating then hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = w })) end\n' +
    'end'
}

function buildMoveWindowDispatch(address, targetWorkspace, follow) {
  var addr = normalizeAddress(address)
  if (!addr) return null
  var ws = ""
  if (typeof targetWorkspace === "string" && isValidSpecialWorkspace(targetWorkspace)) {
    ws = targetWorkspace
  } else if (isValidWorkspaceId(targetWorkspace)) {
    ws = String(Number(targetWorkspace))
  } else {
    return null
  }
  var shouldFollow = follow === true ? "true" : "false"
  return 'hl.dsp.window.move({ workspace = "' + escapeLuaString(ws) + '", follow = ' + shouldFollow + ', window = "address:' + escapeLuaString(addr) + '" })'
}

function buildToggleFloatDispatch(address) {
  var addr = normalizeAddress(address)
  if (!addr) return null
  return 'hl.dsp.window.float({ action = "toggle", window = "address:' + escapeLuaString(addr) + '" })'
}

function buildCloseWindowDispatch(address) {
  var addr = normalizeAddress(address)
  if (!addr) return null
  return 'function() local w = hl.get_window("address:' + escapeLuaString(addr) + '"); if w then hl.dispatch(hl.dsp.window.close({ window = w })) end end'
}

function buildSwapWorkspacesDispatch(wsIdA, wsIdB) {
  if (!isValidWorkspaceId(wsIdA) || !isValidWorkspaceId(wsIdB)) return null
  var a = Number(wsIdA)
  var b = Number(wsIdB)
  if (a === b) return null
  return 'function()\n' +
    '  local wa, wb = {}, {}\n' +
    '  for _, w in ipairs(hl.get_windows()) do\n' +
    '    if w.workspace and w.workspace.id == ' + a + ' then wa[#wa + 1] = w\n' +
    '    elseif w.workspace and w.workspace.id == ' + b + ' then wb[#wb + 1] = w end\n' +
    '  end\n' +
    '  for _, w in ipairs(wa) do hl.dispatch(hl.dsp.window.move({ workspace = "' + b + '", follow = false, window = w })) end\n' +
    '  for _, w in ipairs(wb) do hl.dispatch(hl.dsp.window.move({ workspace = "' + a + '", follow = false, window = w })) end\n' +
    'end'
}

function buildToggleSpecialDispatch(specialName) {
  if (!isValidSpecialWorkspace(specialName)) return null
  var shortName = specialName.slice("special:".length)
  return 'hl.dsp.workspace.toggle_special("' + escapeLuaString(shortName) + '")'
}

// -------------------------------------------------- desktop icon candidates

function isSafeIconName(value) {
  var s = String(value || "").trim()
  if (!s || s.length > 200) return false
  if (/[\u0000-\u001F\u007F]/.test(s)) return false
  if (s.indexOf("://") >= 0) return false
  if (s.indexOf("..") >= 0) return false
  return true
}

function iconCandidates(entryIcon, appClass) {
  var icon = String(entryIcon || "").trim()
  if (icon && isSafeIconName(icon)) return [icon]
  var id = String(appClass || "").trim()
  if (!id || !isSafeIconName(id)) return []
  var names = [id]
  var lower = id.toLowerCase()
  if (lower !== id) names.push(lower)
  if (id.indexOf("org.omarchy.") === 0) {
    var suffix = id.slice("org.omarchy.".length)
    if (suffix && suffix !== "omarchy") names.push(suffix)
    names.push("omarchy")
  }
  return names
}

// -------------------------------------------------- keybind & settings helpers

var KEYBIND_MODIFIERS = ["SUPER", "CTRL", "ALT", "SHIFT"]
var KEYBIND_SPECIAL_KEYS = [
  "TAB", "SPACE", "RETURN", "BACKSPACE", "DELETE", "GRAVE",
  "MINUS", "EQUAL", "COMMA", "PERIOD", "SLASH", "BACKSLASH",
  "SEMICOLON", "APOSTROPHE", "BRACKETLEFT", "BRACKETRIGHT",
  "LEFT", "RIGHT", "UP", "DOWN", "HOME", "END",
  "PAGE_UP", "PAGE_DOWN", "PRIOR", "NEXT", "INSERT", "PRINT",
  "F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12"
]
var MODMASK_BITS = {
  SHIFT: 1,
  CTRL: 4,
  ALT: 8,
  SUPER: 64
}
var KEY_TO_KEYCODE = {
  "1": "code:10", "2": "code:11", "3": "code:12", "4": "code:13", "5": "code:14",
  "6": "code:15", "7": "code:16", "8": "code:17", "9": "code:18", "0": "code:19",
  "GRAVE": "code:49"
}
var KEYCODE_TO_KEY = {
  "code:10": "1", "code:11": "2", "code:12": "3", "code:13": "4", "code:14": "5",
  "code:15": "6", "code:16": "7", "code:17": "8", "code:18": "9", "code:19": "0",
  "code:49": "GRAVE"
}
var LOWERCASE_XKB_KEYS = {
  COMMA: "comma",
  PERIOD: "period",
  GRAVE: "grave",
  MINUS: "minus",
  EQUAL: "equal",
  SLASH: "slash",
  BACKSLASH: "backslash",
  SEMICOLON: "semicolon",
  APOSTROPHE: "apostrophe",
  BRACKETLEFT: "bracketleft",
  BRACKETRIGHT: "bracketright",
  PAGE_UP: "Prior",
  PAGE_DOWN: "Next",
  PRIOR: "Prior",
  NEXT: "Next"
}
var QT_IGNORED_KEYS = {
  0x01000000: true, // Escape
  0x01000020: true, // Shift
  0x01000021: true, // Control
  0x01000022: true, // Meta
  0x01000023: true, // Alt
  0x01000024: true, // CapsLock
  0x01000025: true, // NumLock
  0x01000026: true, // ScrollLock
  0x01000053: true, // Super_L
  0x01000054: true, // Super_R
  0x01000055: true, // Menu
  0x01000056: true, // Hyper_L
  0x01000057: true, // Hyper_R
  0x01001103: true, // AltGr / ISO_Level3_Shift
  0x0100117E: true  // Mode_switch
}
var QT_SHIFTED_FALLBACK = {
  "!": "1", "@": "2", "#": "3", "¤": "4", "$": "4", "%": "5",
  "^": "6", "&": "7", "*": "8", "(": "9", ")": "0",
  "_": "MINUS", "+": "EQUAL", "{": "BRACKETLEFT", "}": "BRACKETRIGHT",
  "|": "BACKSLASH", ":": "SEMICOLON", "\"": "APOSTROPHE",
  "<": "COMMA", ">": "PERIOD", "?": "SLASH", "~": "GRAVE"
}
var QT_KEY_MAP = {
  0x01000001: "TAB",
  0x01000002: "TAB",
  0x20: "SPACE",
  0x01000004: "RETURN",
  0x01000005: "RETURN",
  0x01000003: "BACKSPACE",
  0x01000007: "DELETE",
  0x60: "GRAVE",
  0x7E: "GRAVE",
  0x2D: "MINUS",
  0x3D: "EQUAL",
  0x2C: "COMMA",
  0x2E: "PERIOD",
  0x2F: "SLASH",
  0x5C: "BACKSLASH",
  0x3B: "SEMICOLON",
  0x27: "APOSTROPHE",
  0x5B: "BRACKETLEFT",
  0x5D: "BRACKETRIGHT",
  0x01000012: "LEFT",
  0x01000013: "UP",
  0x01000014: "RIGHT",
  0x01000015: "DOWN",
  0x01000010: "HOME",
  0x01000011: "END",
  0x01000016: "PAGE_UP",
  0x01000017: "PAGE_DOWN",
  0x01000006: "INSERT",
  0x01000009: "PRINT"
}
var MANAGED_BLOCK_START = "-- vantage:start"
var MANAGED_BLOCK_END = "-- vantage:end"

function isFunctionKey(keyName) {
  return /^F([1-9]|1[0-2])$/.test(String(keyName || ""))
}

function normalizeKeyName(rawKey) {
  if (rawKey === undefined || rawKey === null) return ""
  var raw = String(rawKey)
  if (raw === " ") return "SPACE"
  if (raw === "`" || raw === "~") return "GRAVE"
  if (raw === "-") return "MINUS"
  if (raw === "=") return "EQUAL"
  if (raw === ",") return "COMMA"
  if (raw === ".") return "PERIOD"
  if (raw === "/") return "SLASH"
  if (raw === "\\") return "BACKSLASH"
  if (raw === ";") return "SEMICOLON"
  if (raw === "'") return "APOSTROPHE"
  if (raw === "[") return "BRACKETLEFT"
  if (raw === "]") return "BRACKETRIGHT"

  var upper = raw.trim().toUpperCase()
  if (!upper) return ""
  if (/^CODE:[1-9][0-9]{0,2}$/.test(upper)) return "code:" + upper.slice(5)
  if (upper === "ESC" || upper === "ESCAPE") return ""
  if (upper === "ENTER") upper = "RETURN"
  if (upper === "PGUP" || upper === "PRIOR") upper = "PAGE_UP"
  if (upper === "PGDN" || upper === "PGDOWN" || upper === "NEXT") upper = "PAGE_DOWN"
  if (upper === "DEL") upper = "DELETE"
  if (upper === "BS") upper = "BACKSPACE"
  if (upper === "INS") upper = "INSERT"
  if (upper === "BACKTICK" || upper === "TILDE") upper = "GRAVE"

  if (/^[A-Z0-9]$/.test(upper)) return upper
  if (KEYBIND_SPECIAL_KEYS.indexOf(upper) >= 0) return upper
  return ""
}

function normalizeKeybindCombo(combo) {
  var raw = String(combo === undefined || combo === null ? "" : combo).trim()
  if (!raw || raw.length > 80) return ""
  if (/[\r\n"';\\]/.test(raw)) return ""

  var parts = raw.split("+")
  var modSet = {}
  var mainKey = ""

  for (var i = 0; i < parts.length; i++) {
    var tok = parts[i].trim().toUpperCase()
    if (!tok) continue
    if (tok === "META" || tok === "MOD4" || tok === "WIN") tok = "SUPER"
    else if (tok === "CONTROL") tok = "CTRL"
    else if (tok === "OPTION" || tok === "MOD1") tok = "ALT"

    if (KEYBIND_MODIFIERS.indexOf(tok) >= 0) {
      modSet[tok] = true
    } else {
      if (mainKey) return ""
      var normalized = normalizeKeyName(tok)
      if (!normalized) return ""
      mainKey = normalized
    }
  }

  if (!mainKey) return ""
  var orderedMods = []
  for (var m = 0; m < KEYBIND_MODIFIERS.length; m++) {
    if (modSet[KEYBIND_MODIFIERS[m]]) orderedMods.push(KEYBIND_MODIFIERS[m])
  }
  // Require at least one modifier for non-function keys so plain typing keys aren't hijacked
  if (orderedMods.length === 0 && !isFunctionKey(mainKey)) return ""

  orderedMods.push(mainKey)
  return orderedMods.join(" + ")
}

function toHyprlandLuaCombo(combo) {
  var parts = parseKeybindParts(combo)
  if (!parts.key) return ""
  var keyOut = LOWERCASE_XKB_KEYS[parts.key] || parts.key
  return parts.modifiers.concat([keyOut]).join(" + ")
}

function parseKeybindParts(combo) {
  var norm = normalizeKeybindCombo(combo)
  if (!norm) return { modifiers: [], key: "" }
  var tokens = norm.split(" + ")
  var key = tokens.pop()
  return { modifiers: tokens, key: key }
}

function comboToModmask(modifiers) {
  var mask = 0
  var mods = isList(modifiers) ? modifiers : []
  for (var i = 0; i < mods.length; i++) {
    var bit = MODMASK_BITS[mods[i]]
    if (bit) mask |= bit
  }
  return mask
}

function qtKeyToHyprKey(qtKey, text, nativeScanCode) {
  var k = Number(qtKey)
  if (QT_IGNORED_KEYS[k]) return ""
  // Ignore dead keys (Qt::Key_Dead_Grave .. Qt::Key_Dead_Longsolidusoverlay)
  if (k >= 0x01001250 && k <= 0x01001293) return ""

  // Layout-independent physical keys via XKB scancode (evdev + 8)
  var sc = Number(nativeScanCode)
  if (isFinite(sc) && sc > 0) {
    if (sc >= 10 && sc <= 18) return String(sc - 9) // 1..9
    if (sc === 19) return "0"
    if (sc === 49) return "code:49" // grave / § / ½
  }

  if (k >= 0x41 && k <= 0x5A) return String.fromCharCode(k) // A-Z
  if (k >= 0x30 && k <= 0x39) return String.fromCharCode(k) // 0-9
  if (k >= 0x01000030 && k <= 0x0100003B) return "F" + String(k - 0x01000030 + 1) // F1-F12
  if (k === 0x00A7 || k === 0x00BD) return "code:49" // Swedish § / ½

  if (QT_KEY_MAP[k]) return QT_KEY_MAP[k]
  if (text && QT_SHIFTED_FALLBACK[text]) return QT_SHIFTED_FALLBACK[text]
  return normalizeKeyName(text)
}

function parseManagedKeybindInfo(luaText) {
  var text = String(luaText || "").replace(/\r\n?/g, "\n")
  if (!text) return { combo: "", description: "", unbinds: [], managed: false }

  var startRe = /^-- vantage:start[ \t]*$/m
  var endRe = /^-- vantage:end[ \t]*$/m
  var sm = startRe.exec(text)
  var em = endRe.exec(text)
  if (sm && em && em.index > sm.index) {
    var block = text.slice(sm.index, em.index + em[0].length)
    var bm = block.match(/o\.(?:re)?bind\(\s*"([^"]+)"(?:\s*,\s*"([^"]*)")?/)
    var unbinds = []
    var ubRe = /hl\.unbind\(\s*"([^"]+)"\s*\)/g
    var ubm
    while ((ubm = ubRe.exec(block)) !== null) {
      var ubNorm = normalizeKeybindCombo(ubm[1])
      if (ubNorm) unbinds.push(ubNorm)
    }
    if (bm && bm[1]) {
      return {
        combo: normalizeKeybindCombo(bm[1]),
        description: bm[2] ? sanitizePlainText(bm[2], 120) : "",
        unbinds: unbinds,
        managed: true
      }
    }
  }

  // Fallback: detect any uncommented o.bind/o.rebind targeting moorgrove.vantage (read-only)
  var lines = text.split("\n")
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim()
    if (!line || line.indexOf("--") === 0) continue
    if (line.indexOf("moorgrove.vantage") === -1) continue
    var lm = line.match(/^o\.(?:re)?bind\(\s*"([^"]+)"(?:\s*,\s*"([^"]*)")?/)
    if (lm && lm[1]) {
      return {
        combo: normalizeKeybindCombo(lm[1]),
        description: lm[2] ? sanitizePlainText(lm[2], 120) : "",
        unbinds: [],
        managed: false
      }
    }
  }
  return { combo: "", description: "", unbinds: [], managed: false }
}

function parseManagedKeybind(luaText) {
  return parseManagedKeybindInfo(luaText).combo
}

function extractHyprctlKey(rawKey, keycode) {
  var kc = Number(keycode)
  if (isFinite(kc) && kc > 0) return "code:" + Math.floor(kc)
  var raw = String(rawKey || "").trim()
  if (!raw) return ""
  // Hyprland 0.57 returns full chord in `key` (e.g. "SUPER + O" or "SUPER + code:20")
  var sepIdx = raw.lastIndexOf(" + ")
  var tail = sepIdx >= 0 ? raw.slice(sepIdx + 3).trim() : raw
  if (/^code:[1-9][0-9]{0,2}$/i.test(tail)) return "code:" + tail.slice(5)
  var norm = normalizeKeyName(tail)
  if (norm) return norm
  return sanitizePlainText(tail, 24).toUpperCase()
}

function formatModmaskCombo(modmask, key) {
  var mask = Number(modmask) || 0
  var parts = []
  if (mask & MODMASK_BITS.SUPER) parts.push("SUPER")
  if (mask & MODMASK_BITS.CTRL) parts.push("CTRL")
  if (mask & MODMASK_BITS.ALT) parts.push("ALT")
  if (mask & MODMASK_BITS.SHIFT) parts.push("SHIFT")
  if (key) parts.push(key)
  return parts.join(" + ")
}

function parseHyprctlBindsJson(rawJson) {
  var text = String(rawJson || "").trim()
  if (!text) return []
  var parsed
  try {
    parsed = JSON.parse(text)
  } catch (e) {
    return []
  }
  if (!isList(parsed)) return []

  var out = []
  for (var i = 0; i < parsed.length; i++) {
    var b = parsed[i]
    if (!b || typeof b !== "object") continue
    if (String(b.submap || "") !== "") continue
    if (b.mouse === true || b.catch_all === true || b.release === true) continue
    var rawKey = String(b.key || "").trim()
    var rawKeyLower = rawKey.toLowerCase()
    if (rawKeyLower.indexOf("mouse:") === 0 || rawKeyLower.indexOf("mouse_") === 0 || rawKeyLower.indexOf("switch:") === 0) continue

    var key = extractHyprctlKey(rawKey, b.keycode)
    if (!key) continue
    var modmask = (Number(b.modmask) || 0) & (MODMASK_BITS.SHIFT | MODMASK_BITS.CTRL | MODMASK_BITS.ALT | MODMASK_BITS.SUPER)
    var combo = formatModmaskCombo(modmask, key)
    out.push({
      modmask: modmask,
      key: key,
      combo: combo,
      description: sanitizePlainText(b.description || "", 120),
      dispatcher: sanitizePlainText(b.dispatcher || "", 80),
      arg: String(b.arg || ""),
      hasDescription: !!b.has_description || !!String(b.description || "").trim()
    })
  }
  return out
}

function keysMatchPhysically(draftKey, bindKey) {
  if (!draftKey || !bindKey) return { match: false, exact: false }
  var dk = String(draftKey)
  var bk = String(bindKey)
  if (dk === bk) return { match: true, exact: true }
  var dUpper = dk.toUpperCase()
  var bUpper = bk.toUpperCase()
  if (dUpper === bUpper) return { match: true, exact: true }
  // Cross-match physical keycodes (e.g. 1..0 <-> code:10..19, GRAVE <-> code:49)
  if (KEY_TO_KEYCODE[dUpper] && KEY_TO_KEYCODE[dUpper] === bk.toLowerCase()) return { match: true, exact: false }
  if (KEY_TO_KEYCODE[bUpper] && KEY_TO_KEYCODE[bUpper] === dk.toLowerCase()) return { match: true, exact: false }
  if (KEYCODE_TO_KEY[dk.toLowerCase()] && KEYCODE_TO_KEY[dk.toLowerCase()] === bUpper) return { match: true, exact: false }
  if (KEYCODE_TO_KEY[bk.toLowerCase()] && KEYCODE_TO_KEY[bk.toLowerCase()] === dUpper) return { match: true, exact: false }
  return { match: false, exact: false }
}

function findKeybindConflicts(combo, binds, currentShortcut, currentDescription) {
  var parts = parseKeybindParts(combo)
  if (!parts.key) return []
  var draftMask = comboToModmask(parts.modifiers)
  var draftKey = parts.key
  var currNorm = currentShortcut ? normalizeKeybindCombo(currentShortcut) : ""
  var currDescLower = String(currentDescription || "").trim().toLowerCase()
  var list = isList(binds) ? binds : []

  var conflicts = []
  var seen = {}
  for (var i = 0; i < list.length; i++) {
    var b = list[i]
    if (!b) continue
    var bMask = Number(b.modmask) || 0
    if (bMask !== draftMask) continue
    var km = keysMatchPhysically(draftKey, b.key)
    if (!km.match) continue

    // Exclude Vantage's own existing binding
    var argStr = String(b.arg || "")
    var descStr = String(b.description || "").trim()
    var descLower = descStr.toLowerCase()
    if (argStr.indexOf("moorgrove.vantage") >= 0) continue
    if (descLower === "vantage overview") continue
    if (currNorm && b.combo && normalizeKeybindCombo(b.combo) === currNorm) {
      if (!currDescLower || descLower === currDescLower) continue
    }

    var dedupKey = (descStr || b.dispatcher || b.combo) + "|" + b.key
    if (seen[dedupKey]) continue
    seen[dedupKey] = true

    conflicts.push({
      combo: b.combo || formatModmaskCombo(bMask, b.key),
      description: descStr,
      dispatcher: String(b.dispatcher || ""),
      exact: km.exact,
      unbindCombo: km.exact ? "" : formatModmaskCombo(bMask, b.key)
    })
  }
  return conflicts
}

function updateBindingsLua(luaText, combo, extraUnbinds) {
  var originalText = String(luaText || "")
  var rawText = originalText.replace(/\r\n?/g, "\n")
  var trimmedCombo = String(combo === undefined || combo === null ? "" : combo).trim()
  var normalized = trimmedCombo ? normalizeKeybindCombo(trimmedCombo) : ""
  if (trimmedCombo && !normalized) return null

  // Validate and strip ONLY Vantage's managed block(s); fail closed on unbalanced/nested markers.
  // Never modify or delete hand-written user bindings outside -- vantage:start / -- vantage:end.
  var allLines = rawText.split("\n")
  var kept = []
  var inBlock = false
  var hasManagedBlock = false
  var skipSeamBlank = false
  for (var i = 0; i < allLines.length; i++) {
    var line = allLines[i]
    if (/^-- vantage:start[ \t]*$/.test(line)) {
      if (inBlock) return null
      inBlock = true
      hasManagedBlock = true
      skipSeamBlank = false
      continue
    }
    if (/^-- vantage:end[ \t]*$/.test(line)) {
      if (!inBlock) return null
      inBlock = false
      skipSeamBlank = true
      continue
    }
    if (inBlock) continue
    if (skipSeamBlank) {
      skipSeamBlank = false
      if (line === "" && (kept.length === 0 || kept[kept.length - 1] === "")) {
        continue
      }
    }
    kept.push(line)
  }
  if (inBlock) return null

  // Clearing when no managed block exists is a strict no-op (preserve file verbatim)
  if (!normalized && !hasManagedBlock) {
    return originalText
  }

  while (kept.length > 0 && kept[kept.length - 1] === "") {
    kept.pop()
  }
  var cleaned = kept.join("\n")

  if (!normalized) {
    return cleaned ? (cleaned + "\n") : ""
  }

  var managedLines = [MANAGED_BLOCK_START]
  var unbindSeen = {}
  var ubList = isList(extraUnbinds) ? extraUnbinds : []
  for (var ui = 0; ui < ubList.length; ui++) {
    var ubNorm = normalizeKeybindCombo(ubList[ui])
    if (!ubNorm || ubNorm === normalized || unbindSeen[ubNorm]) continue
    unbindSeen[ubNorm] = true
    var ubLua = toHyprlandLuaCombo(ubNorm)
    if (ubLua) managedLines.push('hl.unbind("' + escapeLuaString(ubLua) + '")')
  }
  var luaCombo = toHyprlandLuaCombo(normalized)
  managedLines.push('o.rebind("' + escapeLuaString(luaCombo) + '", "Vantage overview", { panel = "moorgrove.vantage" })')
  managedLines.push(MANAGED_BLOCK_END)
  var managed = managedLines.join("\n") + "\n"

  if (!cleaned) return managed
  return cleaned + "\n\n" + managed
}

function buildEnterRecordSubmapDispatch() {
  return 'function()\n' +
    '  if not _G._vantage_record_submap then\n' +
    '    hl.define_submap("vantage_record", function()\n' +
    '      hl.bind("SUPER + CTRL + ALT + SHIFT + F12", hl.dsp.submap("reset"))\n' +
    '    end)\n' +
    '    _G._vantage_record_submap = true\n' +
    '  end\n' +
    '  hl.dispatch(hl.dsp.submap("vantage_record"))\n' +
    'end'
}

function buildResetSubmapDispatch() {
  return 'hl.dsp.submap("reset")'
}

function parseSettingsJson(raw) {
  var fallback = { defaultScope: "active" }
  var text = String(raw || "").trim()
  if (!text) return fallback
  try {
    var parsed = JSON.parse(text)
    if (!parsed || typeof parsed !== "object") return fallback
    return {
      defaultScope: parsed.defaultScope === "all" ? "all" : "active"
    }
  } catch (e) {
    return fallback
  }
}

function serializeSettingsJson(obj) {
  var src = obj || {}
  var clean = {
    defaultScope: src.defaultScope === "all" ? "all" : "active"
  }
  return JSON.stringify(clean, null, 2) + "\n"
}

// -------------------------------------------------- rich demo snapshot

function createDemoSnapshot() {
  var monitors = [
    {
      id: 0,
      name: "DP-1",
      x: 0,
      y: 0,
      width: 1920,
      height: 1200,
      scale: 1,
      transform: 0,
      focused: true,
      activeWorkspaceId: 1
    }
  ]

  var workspaces = [
    { id: 1, name: "1", monitorName: "DP-1" },
    { id: 2, name: "2", monitorName: "DP-1" },
    { id: 3, name: "3", monitorName: "DP-1" },
    { id: 4, name: "4", monitorName: "DP-1" }
  ]

  var windows = [
    // Workspace 1 — Fastfetch terminal, Folio file browser, Neovim
    {
      address: "0x1003",
      title: "foot — fastfetch",
      appClass: "foot",
      appName: "Foot",
      workspaceId: 1,
      workspaceName: "1",
      at: [18, 44],
      size: [1100, 1138],
      floating: false,
      fullscreen: false,
      pinned: false,
      urgent: false,
      focused: true,
      focusHistoryID: 0,
      previewKind: "terminal",
      previewAccent: "#c9c2b4",
      previewSubtitle: "",
      previewLines: []
    },
    {
      address: "0x1002",
      title: "Folio — omarchy-vantage-plugin",
      appClass: "folio",
      appName: "Folio",
      workspaceId: 1,
      workspaceName: "1",
      at: [1134, 44],
      size: [768, 560],
      floating: false,
      fullscreen: false,
      pinned: false,
      urgent: false,
      focused: false,
      focusHistoryID: 2,
      previewKind: "files",
      previewAccent: "#798186",
      previewSubtitle: "",
      previewLines: []
    },
    {
      address: "0x1001",
      title: "nvim OverviewScene.qml",
      appClass: "foot",
      appName: "Neovim",
      workspaceId: 1,
      workspaceName: "1",
      at: [1134, 618],
      size: [768, 564],
      floating: false,
      fullscreen: false,
      pinned: false,
      urgent: false,
      focused: false,
      focusHistoryID: 3,
      previewKind: "editor",
      previewAccent: "#9fa5a9",
      previewSubtitle: "",
      previewLines: []
    },

    // Workspace 2 — Folio Projects + clean terminal
    {
      address: "0x2001",
      title: "Folio — Projects",
      appClass: "folio",
      appName: "Folio",
      workspaceId: 2,
      workspaceName: "2",
      at: [18, 44],
      size: [1100, 1138],
      floating: false,
      fullscreen: false,
      pinned: false,
      urgent: false,
      focused: false,
      focusHistoryID: 4,
      previewKind: "files",
      previewAccent: "#a5aeb4",
      previewSubtitle: "",
      previewLines: []
    },
    {
      address: "0x2002",
      title: "foot",
      appClass: "foot",
      appName: "Foot",
      workspaceId: 2,
      workspaceName: "2",
      at: [1134, 44],
      size: [780, 1138],
      floating: false,
      fullscreen: false,
      pinned: false,
      urgent: false,
      focused: false,
      focusHistoryID: 5,
      previewKind: "terminal",
      previewAccent: "#798186",
      previewSubtitle: "",
      previewLines: []
    },

    // Workspace 3 — Dual clean terminals
    {
      address: "0x3001",
      title: "foot",
      appClass: "foot",
      appName: "Foot",
      workspaceId: 3,
      workspaceName: "3",
      at: [18, 44],
      size: [940, 1138],
      floating: false,
      fullscreen: false,
      pinned: false,
      urgent: false,
      focused: false,
      focusHistoryID: 6,
      previewKind: "terminal",
      previewAccent: "#a5aeb4",
      previewSubtitle: "",
      previewLines: []
    },
    {
      address: "0x3002",
      title: "foot",
      appClass: "foot",
      appName: "Foot",
      workspaceId: 3,
      workspaceName: "3",
      at: [974, 44],
      size: [940, 1138],
      floating: false,
      fullscreen: false,
      pinned: false,
      urgent: false,
      focused: false,
      focusHistoryID: 7,
      previewKind: "terminal",
      previewAccent: "#9fa5a9",
      previewSubtitle: "",
      previewLines: []
    },

    // Workspace 4 — Tiled + floating clean terminals
    {
      address: "0x4001",
      title: "foot",
      appClass: "foot",
      appName: "Foot",
      workspaceId: 4,
      workspaceName: "4",
      at: [18, 44],
      size: [1080, 1138],
      floating: false,
      fullscreen: false,
      pinned: false,
      urgent: false,
      focused: false,
      focusHistoryID: 8,
      previewKind: "terminal",
      previewAccent: "#798186",
      previewSubtitle: "",
      previewLines: []
    },
    {
      address: "0x4002",
      title: "foot",
      appClass: "foot",
      appName: "Foot",
      workspaceId: 4,
      workspaceName: "4",
      at: [1150, 260],
      size: [620, 480],
      floating: true,
      fullscreen: false,
      pinned: false,
      urgent: false,
      focused: false,
      focusHistoryID: 1,
      previewKind: "terminal",
      previewAccent: "#c9c2b4",
      previewSubtitle: "",
      previewLines: []
    },

    // Special workspace — Scratchpad
    {
      address: "0x9001",
      title: "foot",
      appClass: "foot",
      appName: "Foot",
      workspaceId: -99,
      workspaceName: "special:scratchpad",
      at: [360, 180],
      size: [1200, 820],
      floating: true,
      fullscreen: false,
      pinned: false,
      urgent: false,
      focused: false,
      focusHistoryID: 9,
      previewKind: "terminal",
      previewAccent: "#c9c2b4",
      previewSubtitle: "",
      previewLines: []
    },
    {
      address: "0x9002",
      title: "foot",
      appClass: "foot",
      appName: "Foot",
      workspaceId: -99,
      workspaceName: "special:scratchpad",
      at: [420, 240],
      size: [900, 620],
      floating: true,
      fullscreen: false,
      pinned: false,
      urgent: false,
      focused: false,
      focusHistoryID: 10,
      previewKind: "terminal",
      previewAccent: "#9fa5a9",
      previewSubtitle: "",
      previewLines: []
    }
  ]

  return {
    monitors: monitors,
    workspaces: workspaces,
    windows: windows,
    blocks: { "DP-1": 0 }
  }
}

if (typeof module !== "undefined") {
  module.exports = {
    SLOTS: SLOTS,
    MINIMIZED_WORKSPACE: MINIMIZED_WORKSPACE,
    clamp: clamp,
    normalizeAddress: normalizeAddress,
    isValidWorkspaceId: isValidWorkspaceId,
    isValidMonitorName: isValidMonitorName,
    isValidSpecialWorkspace: isValidSpecialWorkspace,
    sanitizeTooltipText: sanitizeTooltipText,
    sanitizePlainText: sanitizePlainText,
    escapeLuaString: escapeLuaString,
    parseBlocksFile: parseBlocksFile,
    blockOf: blockOf,
    slotOf: slotOf,
    slotLabel: slotLabel,
    nextFreeWorkspaceId: nextFreeWorkspaceId,
    logicalMonitorRect: logicalMonitorRect,
    isHelperOrHiddenWindow: isHelperOrHiddenWindow,
    sortWindowsForPaint: sortWindowsForPaint,
    projectWindowRect: projectWindowRect,
    matchWindow: matchWindow,
    normalizeFilter: normalizeFilter,
    buildMonitorGroups: buildMonitorGroups,
    filterSummary: filterSummary,
    computeGridMetrics: computeGridMetrics,
    findDropTarget: findDropTarget,
    cloneSnapshot: cloneSnapshot,
    applyOptimisticMove: applyOptimisticMove,
    applyOptimisticSwap: applyOptimisticSwap,
    applyOptimisticClose: applyOptimisticClose,
    applyOptimisticToggleFloat: applyOptimisticToggleFloat,
    buildFocusWorkspaceDispatch: buildFocusWorkspaceDispatch,
    buildFocusWindowDispatch: buildFocusWindowDispatch,
    buildMoveWindowDispatch: buildMoveWindowDispatch,
    buildToggleFloatDispatch: buildToggleFloatDispatch,
    buildCloseWindowDispatch: buildCloseWindowDispatch,
    buildSwapWorkspacesDispatch: buildSwapWorkspacesDispatch,
    buildToggleSpecialDispatch: buildToggleSpecialDispatch,
    iconCandidates: iconCandidates,
    KEYBIND_MODIFIERS: KEYBIND_MODIFIERS,
    KEYBIND_SPECIAL_KEYS: KEYBIND_SPECIAL_KEYS,
    normalizeKeyName: normalizeKeyName,
    normalizeKeybindCombo: normalizeKeybindCombo,
    toHyprlandLuaCombo: toHyprlandLuaCombo,
    parseKeybindParts: parseKeybindParts,
    qtKeyToHyprKey: qtKeyToHyprKey,
    parseManagedKeybindInfo: parseManagedKeybindInfo,
    parseManagedKeybind: parseManagedKeybind,
    parseHyprctlBindsJson: parseHyprctlBindsJson,
    findKeybindConflicts: findKeybindConflicts,
    updateBindingsLua: updateBindingsLua,
    buildEnterRecordSubmapDispatch: buildEnterRecordSubmapDispatch,
    buildResetSubmapDispatch: buildResetSubmapDispatch,
    parseSettingsJson: parseSettingsJson,
    serializeSettingsJson: serializeSettingsJson,
    createDemoSnapshot: createDemoSnapshot
  }
}
