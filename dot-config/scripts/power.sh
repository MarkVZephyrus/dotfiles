#!/usr/bin/env bash
set -euo pipefail

notify() {
  dunstify -h string:x-dunst-stack-tag:power "Power mode" "$1" -a "sys"
}

# Requires a Lua-based Hyprland config (hyprland.lua). If you're still on
# hyprland.conf (hyprlang), use `hyprctl keyword ...` instead -- `eval`
# only works against the Lua config provider.
optimize_hyprland() {
  local animations=$1   # "true" / "false"
  local blur=$2         # "true" / "false"
  local monitor_mode=$3 # e.g. "1920x1080@144"

  hyprctl eval "
    hl.config({
      animations = { enabled = ${animations} },
      decoration = { blur = { enabled = ${blur} } }
    });
    hl.monitor({ output = \"eDP-2\", mode = \"${monitor_mode}\", position = \"auto\", scale = 1 })
  "
  hyprctl reload
}

optimize_hardware() {
  local profile=$1
  local brightness=$2
  asusctl profile set "$profile"
  brightnessctl set "$brightness"
}

case "${1:-}" in
bat)
  echo "Entering Powersave."
  notify "Battery"
  optimize_hyprland false false "1920x1080@60"
  optimize_hardware "Quiet" "20%"
  if [ "$(supergfxctl -g)" != "Integrated" ]; then
    echo "Not in iGPU mode."
  fi
  ;;
ac)
  echo "Entering Performance."
  notify "AC"
  optimize_hyprland true true "1920x1080@144"
  optimize_hardware "Performance" "100%"
  ;;
*)
  echo "Usage: $0 {bat|ac}"
  exit 1
  ;;
esac
