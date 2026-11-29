#!/usr/bin/env bash
set -Eeuo pipefail

id=org.kde.plasma.kvitals
version=3.4.0
metadata="${XDG_DATA_HOME:-$HOME/.local/share}/plasma/plasmoids/$id/metadata.json"
config="${XDG_CONFIG_HOME:-$HOME/.config}/plasma-org.kde.plasma.desktop-appletsrc"

if [[ "${1:-}" != --check || $# != 1 ]]; then
  echo 'Usage: bash plasma/kvitals.sh --check' >&2
  exit 2
fi
if ! command -v jq >/dev/null || [[ ! -r "$metadata" ]]; then
  echo '[WARN] User KVitals package or jq missing; see plasma/kvitals.md.'
  exit 1
fi
if ! jq -e --arg id "$id" --arg version "$version" '
  .KPlugin.Id == $id and .KPlugin.Version == $version and
  .KPlugin.License == "GPL-3.0" and .KPackageStructure == "Plasma/Applet"
' "$metadata" >/dev/null 2>&1; then
  echo '[WARN] KVitals metadata differs from the reviewed version; review manually.'
  exit 1
fi
if [[ ! -r "$config" ]]; then
  echo '[WARN] Plasma stored layout unavailable.'
  exit 1
fi
# Inspect only exact containment and applet groups; never print host IDs or settings.
if ! awk -v id="$id" '
  /^\[/ {
    panel = ""; applet = ""
    if ($0 ~ /^\[Containments\]\[[0-9]+\]$/) {
      panel = $0
    } else if ($0 ~ /^\[Containments\]\[[0-9]+\]\[Applets\]\[[0-9]+\]$/) {
      applet = $0
    }
    next
  }
  panel != "" && $0 == "plugin=org.kde.panel" { panels[panel] = 1 }
  applet != "" && $0 == "plugin=" id {
    parent = applet
    sub(/\[Applets\].*$/, "", parent)
    instances[applet] = parent
  }
  END {
    count = 0; in_panel = 0
    for (a in instances) {
      count++
      if (instances[a] in panels) in_panel++
    }
    exit !(count == 1 && in_panel == 1)
  }
' "$config"; then
  echo '[WARN] Expected one stored KVitals panel instance; inspect in Plasma.'
  exit 1
fi
echo '[OK] KVitals 3.4.0 metadata and one stored panel instance; verify position and live sensors manually.'
