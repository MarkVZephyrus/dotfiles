#!/bin/bash
set -euo pipefail

# Requires Hyprland's Lua config provider (hyprland.lua). `keyword` doesn't
# work there -- only `eval` does. If you're still on hyprland.conf, swap
# set_layout's body back to individual `hyprctl keyword ...` calls.
set_layout() {
  local gaps=$1
  local rounding=$2
  local rounding_power=$3
  hyprctl eval "
    hl.config({
      general = { gaps_in = ${gaps}, gaps_out = ${gaps} },
      decoration = { rounding = ${rounding}, rounding_power = ${rounding_power} }
    })
  "
}

waybar_running() {
  pidof waybar >/dev/null
}

wait_for_death() {
  while waybar_running; do sleep 0.1; done
}

launch_waybar() {
  if waybar_running; then
    killall waybar
    wait_for_death
  fi
  waybar &
  disown
}

case "${1:-}" in
--init)
  launch_waybar
  ;;
*)
  if waybar_running; then
    killall waybar
    wait_for_death
    set_layout 0 0 0
  else
    waybar &
    disown
    set_layout 4 10 10
  fi
  ;;
esac
