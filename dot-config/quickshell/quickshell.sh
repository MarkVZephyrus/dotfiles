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

bar_running() {
  pgrep -x quickshell >/dev/null
}

wait_for_death() {
  while bar_running; do sleep 0.1; done
}

launch_bar() {
  if bar_running; then
    killall quickshell
    wait_for_death
  fi
  quickshell >/dev/null 2>&1 &
  disown
}

case "${1:-}" in
--init)
  launch_bar
  ;;
*)
  if bar_running; then
    killall quickshell
    wait_for_death
    set_layout 0 0 0
  else
    quickshell >/dev/null 2>&1 &
    disown
    set_layout 4 10 10
  fi
  ;;
esac
