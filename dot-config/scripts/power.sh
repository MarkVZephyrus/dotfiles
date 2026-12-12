#!/usr/bin/env bash
set -euo pipefail

ARMOURY="/sys/class/firmware-attributes/asus-armoury/attributes"
DGPU="0000:01:00.0"
PCI="/sys/bus/pci/devices"
NVPROC="/proc/driver/nvidia/gpus"
SUPPLY="/sys/class/power_supply"
DRM="/sys/class/drm"

# Extra arguments are passed to dunstify
notify() {
  # timeout: dunstify can hang if the notification daemon doesn't answer
  timeout 2 dunstify -a "sys" "$@" >/dev/null 2>&1 ||
    echo "Notification failed, check your notification daemon" >&2
}

# Same tag every time, so a new mode replaces the old popup
notify_mode() {
  notify -h string:x-dunst-stack-tag:power "Power mode" "$1"
}

warn() {
  echo "Warning: $1" >&2
  notify "Power warning" "$1"
}

# --- GPU (cardwire) ----------------------------------------------------------

gpu_mode() {
  cardwire get 2>/dev/null | awk -F': *' '/^Current Mode/ {print tolower($2)}'
}

# HDMI is wired to the dGPU, so don't block it while a monitor is plugged in
external_connected() {
  local f
  for f in "$DRM"/card*-{HDMI,DP}-*/status; do
    [[ -r $f && $(<"$f") == "connected" ]] && return 0
  done
  return 1
}

set_gpu() {
  local mode=$1 # "integrated" / "hybrid"

  if [[ $mode == "integrated" ]] && external_connected; then
    warn "External monitor connected, not blocking the dGPU"
    return 1
  fi

  cardwire set "$mode" >/dev/null || true
  # Read the mode back instead of trusting the exit code
  if [[ $(gpu_mode || true) != "$mode" ]]; then
    warn "cardwire did not switch to $mode"
    return 1
  fi
}

toggle_gpu() {
  local current
  current=$(gpu_mode) || current=""

  case $current in
  "")
    warn "Can't read GPU mode, is cardwired running?"
    return 1
    ;;
  integrated)
    set_gpu hybrid && notify_mode "dGPU available"
    ;;
  *)
    set_gpu integrated && notify_mode "dGPU blocked"
    ;;
  esac
}

# cardwire hides the dGPU's sysfs files while it is blocked, so also print
# the NVIDIA driver's own report from /proc.
dgpu_state() {
  local sys="$PCI/$DGPU" proc="$NVPROC/$DGPU/power" state runtime

  if state=$(cat "$sys/power_state" 2>/dev/null) &&
    runtime=$(cat "$sys/power/runtime_status" 2>/dev/null); then
    echo "dGPU: $state, $runtime"
  else
    echo "dGPU: sysfs state not readable"
  fi

  if [[ -r $proc ]]; then
    grep -E 'Runtime D3 status:|Video Memory:' "$proc" || true
  fi
}

battery_draw() {
  local b
  for b in "$SUPPLY"/BAT*; do
    [[ -r $b/status && $(<"$b/status") == "Discharging" ]] || continue
    if [[ -r $b/power_now ]]; then
      awk '{printf "Battery draw: %.1f W\n", $1 / 1e6}' "$b/power_now"
    elif [[ -r $b/current_now && -r $b/voltage_now ]]; then
      paste "$b/current_now" "$b/voltage_now" |
        awk '{printf "Battery draw: %.1f W\n", $1 * $2 / 1e12}'
    fi
  done
}

status() {
  asusctl profile get || warn "Can't read power profile"
  echo "GPU mode: $(gpu_mode || echo unknown)"
  dgpu_state
  battery_draw
}

# --- Display and hardware ----------------------------------------------------

# Requires a Lua-based Hyprland config (hyprland.lua).
# No `hyprctl reload` here: it re-reads the config and undoes these changes.
optimize_hyprland() {
  local animations=$1   # "true" / "false"
  local blur=$2         # "true" / "false"
  local monitor_mode=$3 # e.g. "1920x1080@144"

  hyprctl eval "
    hl.config({
      animations = { enabled = ${animations} },
      decoration = { blur = { enabled = ${blur} } }
    });
    hl.monitor({ output = \"eDP-2\", mode = \"${monitor_mode}\", position = \"-1920x0\", scale = 1 })
  " || warn "Hyprland settings not applied"
}

# The attribute name differs between driver versions
set_overdrive() {
  local attr
  for attr in panel_overdrive panel_od; do
    [[ -e $ARMOURY/$attr ]] || continue
    asusctl armoury set "$attr" "$1" >/dev/null || warn "Panel overdrive not changed"
    return 0
  done
}

optimize_hardware() {
  local profile=$1
  local brightness=$2
  local overdrive=$3 # 0 / 1

  asusctl profile set "$profile" || warn "Power profile not changed"
  brightnessctl set "$brightness" >/dev/null || warn "Brightness not changed"
  set_overdrive "$overdrive"
}

# --- Entry point -------------------------------------------------------------

case "${1:-}" in
bat)
  echo "Entering Powersave."
  optimize_hyprland false false "1920x1080@60"
  optimize_hardware Quiet "20%" 0
  set_gpu integrated || true
  notify_mode "Battery (GPU: $(gpu_mode || echo unknown))"
  status
  ;;
ac)
  echo "Entering Performance."
  set_gpu hybrid || true
  optimize_hardware Performance "100%" 1
  optimize_hyprland true true "1920x1080@144"
  notify_mode "AC (GPU: $(gpu_mode || echo unknown))"
  status
  ;;
gpu)
  toggle_gpu || true
  status
  ;;
status)
  status
  ;;
*)
  echo "Usage: $0 {bat|ac|gpu|status}"
  exit 1
  ;;
esac
