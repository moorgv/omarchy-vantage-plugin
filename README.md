<div align="center">

# Vantage

**Spatial live workspace & window overview for Omarchy**

Drag and drop windows across workspaces, swap entire workspaces in one gesture, fuzzy-filter live windows, and jump anywhere without leaving the keyboard.

<br />

<img src="assets/preview.gif" alt="Vantage animated preview showing drag-and-drop, live search, and Active/All workspace views" width="900" />

</div>

---

## Features

- **Live Proportional Spatial Layout** — Every workspace renders over your current wallpaper with windows placed at their real Hyprland geometry (multi-monitor, HiDPI scale, and rotation aware). Live `ScreencopyView` captures run only while the overview is open.
- **Drag & Drop Everywhere**
  - Grab any window and drop it onto another **workspace card** (occupied or empty) to move it silently.
  - Drop onto **`+ New workspace`** to create and populate the next free slot in your monitor's Omarchy block.
  - Drop onto the **bottom action dock** to send a window to **Scratchpad** or **Close** it immediately.
  - Drag a workspace's **swap handle (`󰓡`)** onto another workspace card to atomically swap all windows between both workspaces.
- **Active vs All Scope (`Tab`)** — Focus on occupied workspaces by default for maximum card size, or toggle **All** to view your full 1–10 per-monitor slot grid (plus any visiting guest workspaces).
- **Zero-Latency Type-to-Filter** — Start typing anywhere to fuzzy-match titles, app classes, and workspace numbers without tearing down live `ScreencopyView` captures. Matching windows highlight while others dim; press `Enter` to jump straight to the top match.
- **Built-in Shortcut Recorder with Conflict Detection** — Record or edit your global keybind directly in Vantage (`󰌌` or `Ctrl+,`). Conflicting Hyprland bindings trigger an inline warning banner and confirmation popup before replacing them.
- **Special Workspaces Strip** — Surfaces active `scratchpad`, `minimized`, and `qconsole` workspaces along the bottom bar.
- **Native Omarchy Integration** — Follows your live theme colors, sharp or rounded corner radius (`Style.cornerRadius`), spacing, animation toggle (`Style.duration`), RTL mirroring, and language catalog (`en`, `sv`, `da`, `de`, `no`).
- **Zero Idle Cost** — No background timers, polling, or live frame captures run while Vantage is closed, and the Settings dialog is lazy-loaded only when opened.

---

## Dependencies

No external packages are required beyond a standard Omarchy installation (`Hyprland` / `hyprctl`, `Quickshell`, `omarchy-shell`, and `omarchy-restart-hyprctl` when saving custom keybindings).

---

## Install & Enable

Install and enable directly with Omarchy:

```bash
omarchy plugin install https://github.com/moorgv/omarchy-vantage-plugin.git --enable
```

> `omarchy plugin add` works identically (`omarchy plugin install` is its alias).
> To install first and enable separately:
> ```bash
> omarchy plugin install https://github.com/moorgv/omarchy-vantage-plugin.git
> omarchy plugin enable moorgrove.vantage --section left
> ```

---

## Uninstall

```bash
omarchy plugin remove moorgrove.vantage
```

If you configured a custom keybinding, click **Clear** in Vantage Settings (`󰌌` or `Ctrl+,`) before uninstalling, or remove the `-- vantage:start` / `-- vantage:end` block from `~/.config/hypr/bindings.lua` and reload Hyprland:

```bash
omarchy-restart-hyprctl
```

---

## Keybinding

Open Vantage and click the **keyboard icon (`󰌌`)** in the top bar (or press `Ctrl+,`) to configure any custom shortcut directly inside the app — press **Record**, toggle modifiers (`SUPER`, `CTRL`, `ALT`, `SHIFT`), type a key, or pick a preset.

If the chosen combo is already bound in Hyprland (including physical keycode equivalents such as `1`–`0` ↔ `code:10`–`code:19` or `GRAVE` ↔ `code:49`), Vantage shows an **inline warning banner** and an **extra confirmation popup** listing every binding that will be disabled and overridden. Click **Clear** anytime to remove Vantage's managed block and restore the previous binding. Changes are written to a managed `-- vantage:start` / `-- vantage:end` block in `~/.config/hypr/bindings.lua` and reloaded live via `omarchy-restart-hyprctl`.

Or add it manually to `~/.config/hypr/bindings.lua` (using a conflict-free Omarchy default):

```lua
o.bind("SUPER + ALT + O", "Vantage overview", { panel = "moorgrove.vantage" })
```

You can also summon Vantage from anywhere via IPC:

```bash
omarchy-shell shell toggle moorgrove.vantage
omarchy-shell moorgrove.vantage openAll     # open directly in All (1–10) mode
omarchy-shell moorgrove.vantage openDemo    # open with sample workspaces
```

---

## Controls & Shortcuts

| Action | Input |
| :--- | :--- |
| Toggle overview | Click bar icon / `SUPER + ALT + O` (configurable) |
| Open settings & shortcut recorder | Click `󰌌` or `Ctrl+,` |
| Open in All (1–10) mode | Right-click bar icon / `Tab` |
| Move window to workspace | Drag window → drop on card |
| Send to Scratchpad / Close | Drag window → bottom action dock |
| Swap entire workspaces | Drag workspace `󰓡` handle → drop on card |
| Focus window / workspace | Left-click or `Enter` |
| Toggle floating on window | Middle-click, hover `󰹘`, or press `f` |
| Close window | Right-click, hover `󰅖`, or press `Shift+X` / `Delete` |
| Jump to workspace 1–10 | `1`–`9`, `0` |
| Send selected window to 1–10 | `Shift` + `1`–`9`, `0` |
| Live filter windows | Just type (`Backspace` / `Ctrl+U` to clear) |
| Navigate selection | Arrows or `hjkl` (RTL-aware) |
| Cancel drag / clear / close | `Esc` |

---

## Static Preview

<div align="center">
  <img src="preview.png" alt="Vantage static screenshot showing 4 active workspaces" width="900" />
</div>

---

## Development & Testing

```bash
omarchy plugin validate .
omarchy agent look plugin .
```

## License

MIT — see [LICENSE](LICENSE).
