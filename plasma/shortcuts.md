# Arch shortcuts in native KDE Plasma 6

Authoritative Arch source: `hypr/.config/hypr/bindings.lua`.
Configurator: `plasma/shortcuts.sh`. These are **desired** mappings, not verified
live registrations; KGlobalAccel on Plasma 6 Wayland can ignore file-only
updates until logout/login or explicit assignment in KDE System Settings.

| Shortcut | Behavior | Provider |
| --- | --- | --- |
| Meta+Return | Alacritty terminal | KDE application shortcut (needs live check) |
| Meta+B | Brave | KDE application shortcut (needs live check) |
| Meta+E | Dolphin | KDE application shortcut (needs live check) |
| Meta+Space | KRunner | KDE default; do not overwrite |
| Meta+Q | Close | KWin |
| Meta+F | Maximize/restore (KDE panel stays visible) | KWin |
| Meta+Shift+F | True fullscreen (hides KDE panel) | KWin |
| Meta+H/J/K/L | Not installed | Former tiling-script shortcuts |
| Meta+Shift+H/J/K/L | Not installed | Former tiling-script shortcuts |
| Meta+Ctrl+H/J/K/L | Not installed | Former tiling-script shortcuts |
| Meta+Shift+Space | Not installed | Former tiling-script shortcut |
| Meta+1..0 | Switch to desktops 1..10 | KWin |
| Meta+Shift+1..0 | Send window to desktop 1..10 | KWin |
| Calculator (hardware key) | Qalculate! Qt (user Flathub) | KDE application shortcut (needs live check) |
| Meta+M | Power menu | KDE application shortcut (needs live check) |
| Meta+R | Hyprland modal resize | Not available by default in native KWin |
| Print and Shift+Print | Screenshot/region | KDE Spectacle defaults; inspect GUI |

Kubuntu_Config does not install an automatic tiling script. Plasma's
built-in quick tiling (typically Meta+Left/Right) and native tiling editor
(typically Meta+T) can be configured in System Settings. No additional
H/J/K/L assignments are made, to preserve current working KDE shortcuts.

**After login:** In `System Settings > Keyboard > Shortcuts`, inspect
KWin and application launchers. A written `kglobalshortcutsrc` mapping
does not prove it is activated in the live Wayland session.

## Borderless Alacritty: moving, resizing and maximizing

`dotfiles/alacritty/.config/alacritty/alacritty.toml` intentionally
sets `decorations = "None"`. To manipulate the window without restoring
a titlebar, hold **Meta + left mouse button** and drag to move it, or
**Meta + right mouse button** and drag to resize it. These actions
are provided by KWin; inspect `System Settings > Window Management >
Window Behavior > Window Actions` if the mouse bindings are different.

`Meta+F` now uses **Maximize Window** rather than fullscreen, so the
normal bottom panel remains available. `Meta+Shift+F` provides true
fullscreen for occasional immersive use. Changing `kglobalshortcutsrc`
from a script may not update an already running Plasma 6 session:
assign the two actions in `System Settings > Keyboard > Shortcuts > KWin`,
or sign out and back in and verify with real keypresses.

## Alacritty Meta+Enter: live activation

`Meta+Return` (Windows/Super + Enter) is a **Plasma global shortcut**,
not an Alacritty TOML key binding. The repository creates
`~/.local/share/applications/kubuntu-alacritty.desktop` and stores the requested
shortcut in `kglobalshortcutsrc`, but this alone **does not prove**
the running Wayland KGlobalAccel registered it.

After logging out and in, press **Meta+Enter**. If Alacritty does not open:
1. Open **System Settings → Keyboard → Shortcuts**.
2. Search for **Kubuntu Alacritty**. If absent, use **Add New → Application**
   and choose **Kubuntu Alacritty** (or Alacritty).
3. Assign **Meta+Enter** to the **Launch** action, and resolve any conflict
   with Konsole or another application in the GUI. Click **Apply**.
4. Press **Meta+Enter** again to test the real binding.

`bash scripts/check-shell-terminal.sh` checks the on-disk launcher and
shortcut setting; the live keyboard shortcut must still be exercised in the GUI.
Do not kill/restart KGlobalAccel or overwrite unrelated bindings.

## Qalculate! Calculator key

Full bootstrap (unless `--skip-plasma`) requests the Calculator hardware
key for the user Flatpak's exported desktop ID
`io.github.Qalculate.qalculate-qt.desktop`. The same native desktop ID can survive
an APT migration or private menu restore with an obsolete Exec command.
Existing custom launchers and conflicting shortcuts are not overwritten.

On an existing installation, without changing other shortcuts:

```bash
bash plasma/shortcuts.sh --check-calculator
bash plasma/shortcuts.sh --calculator-only
```

The second command backs up the existing shortcut configuration privately
and requests the mapping if the Flatpak desktop entry exists and no recorded
conflict or custom assignment is found. No daemon restart is performed.
Sign out and back in and press the physical Calculator key.

If it does not open Qalculate!, use **System Settings > Keyboard > Shortcuts**.
Remove the Calculator assignment from the obsolete launcher (or another
calculator only if desired), add the Qalculate! Flatpak application, then
assign the Calculator key to Launch and Apply. If a restored local desktop
entry shadows the Flatpak, inspect it in KMenuEdit first; keep a private
backup before changing its command to
`/usr/bin/flatpak run io.github.Qalculate.qalculate-qt`.
Alternatively add that command via Add New > Command or Script.
The GUI may register shortcuts that are not yet reflected in the file;
resolve conflicts there rather than restarting KGlobalAccel. On-disk
verification is advisory and does not prove physical key activation.
