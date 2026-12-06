#!/usr/bin/env bash
set -Eeuo pipefail
# Prefer the user's current Firefox browser rather than resetting defaults to Brave.
# Different Ubuntu package channels export different Firefox desktop IDs.
browser=''
for candidate in firefox.desktop firefox_firefox.desktop org.mozilla.firefox.desktop; do
  for dir in "$HOME/.local/share/applications" /usr/share/applications /var/lib/snapd/desktop/applications /usr/local/share/applications; do
    if [[ -f "$dir/$candidate" ]]; then browser="$candidate"; break 2; fi
  done
done
if [[ -n "$browser" ]]; then
  if command -v xdg-mime >/dev/null; then
    for mime in x-scheme-handler/http x-scheme-handler/https text/html; do
      xdg-mime default "$browser" "$mime" || true
    done
  fi
  if command -v kwriteconfig6 >/dev/null; then
    kwriteconfig6 --file kdeglobals --group General --key BrowserApplication "$browser"
  fi
  echo "[OK] Firefox is the preferred browser ($browser)"
else
  echo '[WARN] Firefox desktop entry not found; browser default left unchanged.' >&2
fi
if command -v xdg-mime >/dev/null; then
  xdg-mime default org.kde.dolphin.desktop inode/directory || true
  xdg-mime default org.kde.okular.desktop application/pdf || true
  xdg-mime default vlc.desktop video/mp4 || true
fi
if command -v kwriteconfig6 >/dev/null; then
  kwriteconfig6 --file kdeglobals --group General --key TerminalApplication alacritty
fi

# Betterbird is the preferred mail client; do not import or edit mail profiles.
if command -v flatpak >/dev/null && flatpak info --user eu.betterbird.Betterbird >/dev/null 2>&1; then
  if command -v xdg-mime >/dev/null; then
    for mime in x-scheme-handler/mailto message/rfc822; do
      xdg-mime default eu.betterbird.Betterbird.desktop "$mime"
    done
  fi
  autostart_dir="${XDG_CONFIG_HOME:-$HOME/.config}/autostart"
  autostart="$autostart_dir/betterbird.desktop"
  mkdir -p -- "$autostart_dir"
  if [[ ! -e "$autostart" && ! -L "$autostart" ]]; then
    (
      set -o noclobber
      cat > "$autostart" <<'EOF'
[Desktop Entry]
Type=Application
Name=Betterbird
Exec=/usr/bin/flatpak run eu.betterbird.Betterbird
Icon=eu.betterbird.Betterbird
Terminal=false
StartupNotify=false
EOF
    )
    echo '[OK] Betterbird autostart created'
  else
    echo '[INFO] Existing Betterbird autostart preserved; review if customized'
  fi
  if [[ -e "$autostart_dir/thunderbird.desktop" || -L "$autostart_dir/thunderbird.desktop" ]]; then
    echo '[WARN] Legacy Thunderbird autostart exists; review and remove it manually if no longer needed.' >&2
  fi
  echo '[INFO] Set Betterbird tray, notifications and Vertical View in its own UI; see docs/workstation-reference.md.'
else
  echo '[WARN] Betterbird user Flatpak not found; mail defaults unchanged.' >&2
fi
