#!/usr/bin/env bash
# power.sh - battery/AC mode switcher
# Arch + Hyprland (Lua config) + cardwire + asusd + power-profiles-daemon, ASUS FX507ZE
#
# Usage: power.sh {bat|ac|auto|toggle|status|measure [secs]|doctor|setup}
#        power.sh gpu {on|off|toggle|status}     use / release the dGPU without changing mode
#
# One-time setup (needs your sudo password once; re-run after editing power-helper):
#   keep power.sh and power-helper in the same directory, then:  power.sh setup
# That installs the root half to /usr/local/libexec/power-helper and ONE sudoers rule
# (fixed arguments only). The old /etc/sudoers.d/power-gpu is no longer needed.
#
# Optional per-user overrides: ~/.config/power-mode.conf (plain shell, same variable names).
# Root-side knobs (power limits, E-core-only, USB, ...): /etc/power-helper.conf.

set -uo pipefail

# ---------- config ----------
EDP="eDP-2"
EDP_MODE_BAT="1920x1080@60"
EDP_MODE_AC="1920x1080@144"
EDP_POS_BAT="0x0"
EDP_POS_AC="-1920x0" # laptop panel sits left of the external monitor

EXT="HDMI-A-1" # wired to the dGPU on this laptop
EXT_MODE="2560x1440@144"
EXT_POS="0x0"

BRIGHT_BAT="20%"
BRIGHT_AC="100%"
USE_PPD=1    # keep power-profiles-daemon in agreement with asusd
SETTLE_S=12  # seconds after `bat` before the verification report
MEASURE_S=10 # length of the averaged power reading in that report
HELPER=/usr/local/libexec/power-helper
DGPU_PCI="" # empty = auto-detect the NVIDIA display device
# ----------------------------

CONF=${XDG_CONFIG_HOME:-$HOME/.config}/power-mode.conf
# shellcheck disable=SC1090
[ -r "$CONF" ] && . "$CONF"
STATE_DIR=${XDG_STATE_HOME:-$HOME/.local/state}/power-mode
SELF=$(readlink -f "${BASH_SOURCE[0]}")

log() { echo "power: $*"; }
warn() { echo "power: WARNING: $*" >&2; }
die() {
  echo "power: $*" >&2
  exit 1
}

# Ignore a second keybind press while a run is in progress
lock() {
  exec 9>"${XDG_RUNTIME_DIR:-/tmp}/power-mode.lock"
  flock -n 9 || {
    warn "another power.sh run is in progress"
    exit 0
  }
}

# Best-effort notification in the background with a timeout (never stalls the script)
notify() {
  {
    timeout -k 1 2 notify-send -a power -h string:x-dunst-stack-tag:power "Power mode" "$1" ||
      hyprctl notify -1 4000 0 "$1" ||
      true
  } 9>&- >/dev/null 2>&1 &
}

state_get() {
  local v
  { read -r v <"$STATE_DIR/$1"; } 2>/dev/null && echo "$v" || echo "${2:-}"
}
state_set() { mkdir -p "$STATE_DIR" && echo "$2" >"$STATE_DIR/$1"; }

rd() {
  local v
  { read -r v <"$1"; } 2>/dev/null && printf '%s' "$v" || printf -- '-'
}

# ---------- Hyprland ----------
have_hypr() { [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && command -v hyprctl >/dev/null; }

# hyprctl eval prints "ok" on success and an error string otherwise
hl() {
  have_hypr || return 0
  local out
  out=$(hyprctl eval "$1" 2>&1) || true
  [ "$out" = "ok" ] || warn "hyprctl eval said: ${out:-<nothing>}"
}

# hl_set decoration:blur:enabled false  ->  hl.config({ decoration = { blur = { enabled = false } } })
# One eval per option, so a key that does not exist in your Hyprland version cannot block the rest.
hl_set() {
  local -a p
  local i expr=$2
  IFS=: read -ra p <<<"$1"
  for ((i = ${#p[@]} - 1; i >= 0; i--)); do expr="{ ${p[i]} = $expr }"; done
  hl "hl.config($expr)"
}

hl_monitor() { hl "hl.monitor({ output = \"$1\", mode = \"$2\", position = \"$3\", scale = 1 })"; }

hypr_int() { hyprctl getoption "$1" -j 2>/dev/null | tr -d '\n ' | sed -n 's/.*"int":\(-\{0,1\}[0-9]*\).*/\1/p'; }

HYPR_FANCY=(animations:enabled decoration:blur:enabled decoration:shadow:enabled)

hypr_lean() { # remember what you had, then switch the eye candy off
  have_hypr || return 0
  local o
  mkdir -p "$STATE_DIR"
  for o in "${HYPR_FANCY[@]}"; do
    [ -e "$STATE_DIR/hypr.$o" ] || hypr_int "$o" >"$STATE_DIR/hypr.$o"
    hl_set "$o" false
  done
  hl_set misc:vfr true
}

hypr_rich() { # put back exactly what you had (true if it was never recorded)
  have_hypr || return 0
  local o v
  for o in "${HYPR_FANCY[@]}"; do
    v=$(state_get "hypr.$o" 1)
    if [ "$v" = 0 ]; then hl_set "$o" false; else hl_set "$o" true; fi
    rm -f "$STATE_DIR/hypr.$o"
  done
}

disable_external() { hl "hl.monitor({ output = \"${EXT}\", disabled = true })"; }
enable_external() { hl_monitor "$EXT" "$EXT_MODE" "$EXT_POS"; }

ext_connected() {
  local s
  for s in /sys/class/drm/card*-HDMI-A-*/status; do [ -r "$s" ] && grep -qx connected "$s" && return 0; done
  return 1
}
hypr_lists_ext() { hyprctl monitors -j 2>/dev/null | grep -q "\"name\": *\"$EXT\""; }
wait_ext() {
  local i
  for ((i = 0; i < $1 * 2; i++)); do
    hypr_lists_ext && return 0
    sleep 0.5
  done
  return 1
}

aq_devices() {
  local pid
  pid=$(pgrep -x Hyprland | head -n1) || return 0
  tr '\0' '\n' <"/proc/$pid/environ" 2>/dev/null | grep '^AQ_DRM_DEVICES=' || echo "AQ_DRM_DEVICES unset"
}

# Light up the external monitor; if it is plugged in but Hyprland misses it, re-send udev events once
ext_up() {
  have_hypr || return 0
  enable_external
  ext_connected || {
    log "no external monitor connected"
    return 0
  }
  wait_ext 6 && return 0
  warn "$EXT is connected but Hyprland does not list it - re-sending DRM udev events"
  priv rescan
  enable_external
  wait_ext 6 || warn "Hyprland still ignores $EXT ($(aq_devices)); if AQ_DRM_DEVICES is set it must include the dGPU's /dev/dri/by-path/pci-0000:01:00.0-card"
}

# ---------- hardware ----------
backlight_dev() {
  local d
  for d in intel_backlight amdgpu_bl1 acpi_video0; do
    [ -d "/sys/class/backlight/$d" ] && {
      echo "$d"
      return
    }
  done
  ls /sys/class/backlight 2>/dev/null | head -n1
}

brightness() {
  local d
  d=$(backlight_dev)
  if [ -n "$d" ]; then brightnessctl -d "$d" set "$1" >/dev/null; else brightnessctl set "$1" >/dev/null; fi ||
    warn "brightnessctl set $1 failed"
}

# Saves the current level only if the backlight is on, so running 'bat' twice
# never overwrites the saved value with 0
kbd_backlight_off() {
  local cur
  cur=$(brightnessctl -d '*kbd_backlight' get 2>/dev/null) || return 0
  if [ "${cur:-0}" -gt 0 ]; then
    brightnessctl -d '*kbd_backlight' -s set 0 >/dev/null 2>&1 || true
  fi
  return 0
}
kbd_backlight_restore() { brightnessctl -d '*kbd_backlight' -r >/dev/null 2>&1 || true; }

# asusd and power-profiles-daemon both write the platform profile: set both, in agreement
profile_set() { # profile_set <asusctl profile> <ppd profile>
  command -v asusctl >/dev/null && { asusctl profile set "$1" >/dev/null || warn "asusctl profile set $1 failed"; }
  if [ "$USE_PPD" = 1 ] && command -v powerprofilesctl >/dev/null; then
    powerprofilesctl set "$2" 2>/dev/null || warn "powerprofilesctl set $2 failed"
  fi
  return 0
}

# ---------- dGPU ----------
cardwire_set() {
  command -v cardwire >/dev/null || {
    warn "cardwire not installed"
    return 1
  }
  cardwire set "$1" || warn "cardwire set $1 failed"
}

priv() {
  [ -x "$HELPER" ] || {
    warn "$HELPER missing - run: power.sh setup"
    return 1
  }
  sudo -n "$HELPER" "$@" || {
    warn "power-helper $* failed (sudoers rule missing? run: power.sh setup)"
    return 1
  }
}

check_helper() {
  local src
  src=$(dirname "$SELF")/power-helper
  if [ -x "$HELPER" ] && [ -r "$src" ] && ! cmp -s "$src" "$HELPER"; then
    warn "installed power-helper differs from $src - run: power.sh setup"
  fi
}

dgpu_dir() { # path of the NVIDIA display device in sysfs
  local d
  if [ -n "$DGPU_PCI" ]; then
    echo "/sys/bus/pci/devices/$DGPU_PCI"
    return
  fi
  for d in /sys/bus/pci/devices/*; do
    [ "$(rd "$d/vendor")" = 0x10de ] && [[ $(rd "$d/class") == 0x03* ]] && {
      echo "$d"
      return
    }
  done
  return 1
}

dgpu_line() {
  local d
  d=$(dgpu_dir) || {
    echo "none found"
    return
  }
  printf '%s (%s) usage=%s control=%s' "$(rd "$d/power/runtime_status")" "$(rd "$d/power_state")" \
    "$(rd "$d/power/runtime_usage")" "$(rd "$d/power/control")"
}

# ---------- power draw ----------
bat_dir() {
  local b
  for b in /sys/class/power_supply/BAT*; do [ -d "$b" ] && {
    echo "$b"
    return 0
  }; done
  return 1
}

battery_uw() { # instantaneous draw in microwatts
  local b p
  b=$(bat_dir) || return 1
  if [ -r "$b/power_now" ]; then
    p=$(<"$b/power_now")
  elif [ -r "$b/current_now" ] && [ -r "$b/voltage_now" ]; then
    p=$(($(<"$b/current_now") * $(<"$b/voltage_now") / 1000000))
  else
    return 1
  fi
  echo "${p#-}"
}

on_ac() {
  local f
  for f in /sys/class/power_supply/{AC,ADP,ACAD}*/online; do
    [ -r "$f" ] && {
      [ "$(<"$f")" = 1 ]
      return
    }
  done
  return 1
}

# measure <secs> -> "avg min max" in W (one sample per second); "n/a" if there is no battery
measure() {
  local n=${1:-10} i s sum=0 cnt=0 min=999999999 max=0
  for ((i = 0; i < n; i++)); do
    s=$(battery_uw) || break
    sum=$((sum + s)) cnt=$((cnt + 1))
    [ "$s" -lt "$min" ] && min=$s
    [ "$s" -gt "$max" ] && max=$s
    sleep 1
  done
  [ "$cnt" -gt 0 ] || {
    echo "n/a"
    return
  }
  awk -v s="$sum" -v c="$cnt" -v a="$min" -v b="$max" 'BEGIN { printf "%.1f %.1f %.1f", s / c / 1e6, a / 1e6, b / 1e6 }'
}

# runs in the background after `bat`; tells you whether the switch really paid off
report_bat() {
  local m avg lo hi st msg
  sleep "$SETTLE_S"
  m=$(measure "$MEASURE_S")
  st=$(dgpu_line)
  if [ "$m" = "n/a" ]; then
    msg="Battery mode - dGPU $st"
  else
    read -r avg lo hi <<<"$m"
    msg="Battery mode: ${avg} W avg (${lo}-${hi}) - dGPU ${st%% *}"
    if on_ac; then msg="$msg [on AC: reading is meaningless]"; fi
    if awk -v a="$avg" 'BEGIN { exit !(a > 9) }'; then msg="$msg - above 9 W, run: power.sh doctor"; fi
  fi
  [ "${st%% *}" = suspended ] || msg="$msg - dGPU NOT suspended"
  echo "power: $msg"
  notify "$msg"
}

# ---------- modes ----------
cmd_bat() {
  lock
  check_helper
  log "Entering battery mode."
  disable_external
  sleep 0.5
  hypr_lean
  hl_monitor "$EDP" "$EDP_MODE_BAT" "$EDP_POS_BAT"
  profile_set Quiet power-saver
  brightness "$BRIGHT_BAT"
  kbd_backlight_off
  cardwire_set integrated
  priv bat
  priv gpu-off # stops nvidia daemons, unloads the driver, waits for D3cold
  state_set mode bat
  state_set gpu off
  notify "Battery mode"
  (report_bat) 9>&- >/dev/null 2>&1 &
  disown 2>/dev/null || true
}

cmd_ac() {
  lock
  check_helper
  log "Entering performance mode."
  cardwire_set hybrid
  priv ac
  priv gpu-on
  profile_set Performance performance
  brightness "$BRIGHT_AC"
  kbd_backlight_restore
  hypr_rich
  hl_monitor "$EDP" "$EDP_MODE_AC" "$EDP_POS_AC"
  ext_up
  state_set mode ac
  state_set gpu on
  notify "Performance mode - dGPU $(dgpu_line | cut -d' ' -f1)"
}

cmd_gpu() {
  case ${1:-status} in
  on)
    lock
    gpu_up
    ;;
  off)
    lock
    gpu_down
    ;;
  toggle) if [ "$(state_get gpu off)" = on ]; then
    lock
    gpu_down
  else
    lock
    gpu_up
  fi ;;
  status)
    echo "dGPU: $(dgpu_line)"
    echo "cardwire: $(cardwire get 2>/dev/null || echo '?')"
    ;;
  *) die "usage: power.sh gpu {on|off|toggle|status}" ;;
  esac
}

gpu_up() {
  log "dGPU on."
  cardwire_set hybrid
  priv gpu-on
  ext_up
  state_set gpu on
  notify "dGPU on (costs battery) - $(dgpu_line | cut -d' ' -f1)"
}

gpu_down() {
  log "dGPU off."
  disable_external
  cardwire_set integrated
  priv gpu-off
  state_set gpu off
  notify "dGPU off - $(dgpu_line | cut -d' ' -f1)"
}

cmd_auto() { if on_ac; then cmd_ac; else cmd_bat; fi; }
cmd_toggle() { if [ "$(state_get mode ac)" = bat ]; then cmd_ac; else cmd_bat; fi; }

# ---------- status / doctor ----------
show_status() {
  local d b
  d=$(backlight_dev)
  printf 'mode:      %s (dGPU %s), AC %s\n' "$(state_get mode unknown)" "$(state_get gpu unknown)" "$(on_ac && echo yes || echo no)"
  b=$(battery_uw) && printf 'draw:      %s W (instant; use "power.sh measure" for an average)\n' "$(awk -v p="$b" 'BEGIN { printf "%.1f", p / 1e6 }')" ||
    printf 'draw:      n/a\n'
  printf 'dGPU:      %s\n' "$(dgpu_line)"
  printf 'cardwire:  %s\n' "$(cardwire get 2>/dev/null | head -n1 || echo '?')"
  printf 'profile:   asusctl=%s ppd=%s platform=%s\n' "$(asusctl profile get 2>/dev/null | head -n1 | tr -s ' ')" \
    "$(powerprofilesctl get 2>/dev/null || echo '?')" "$(rd /sys/firmware/acpi/platform_profile)"
  printf 'cpu:       %s/%s threads online, no_turbo=%s, epp=%s, hwp_dynamic_boost=%s\n' "$(nproc)" "$(nproc --all)" \
    "$(rd /sys/devices/system/cpu/intel_pstate/no_turbo)" \
    "$(rd /sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference)" \
    "$(rd /sys/devices/system/cpu/intel_pstate/hwp_dynamic_boost)"
  printf 'rapl:      PL1=%s uW  PL2=%s uW\n' "$(rd /sys/class/powercap/intel-rapl:0/constraint_0_power_limit_uw)" \
    "$(rd /sys/class/powercap/intel-rapl:0/constraint_1_power_limit_uw)"
  printf 'aspm:      %s\n' "$(rd /sys/module/pcie_aspm/parameters/policy)"
  [ -n "$d" ] && printf 'backlight: %s %s\n' "$d" "$(brightnessctl -d "$d" -m 2>/dev/null | cut -d, -f4)"
  have_hypr && hyprctl monitors 2>/dev/null | awk '/^Monitor/ { m = $2 } /^[ \t]+[0-9]+x[0-9]+@/ { printf "display:   %s %s\n", m, $1 }'
  return 0
}

cmd_measure() {
  local m avg lo hi
  m=$(measure "${1:-15}")
  [ "$m" = "n/a" ] && die "no battery power reading available"
  read -r avg lo hi <<<"$m"
  on_ac && warn "AC is connected: the reading includes charging, not system draw"
  echo "average ${avg} W (min ${lo}, max ${hi}) over ${1:-15}s"
}

cmd_doctor() {
  local u a d
  echo "### power.sh doctor $(date -Is)"
  echo "## machine"
  echo "$(rd /sys/class/dmi/id/product_name) / BIOS $(rd /sys/class/dmi/id/bios_version) / kernel $(uname -r)"
  echo "cmdline: $(cat /proc/cmdline)"
  grep -m1 'model name' /proc/cpuinfo
  command -v pacman >/dev/null && pacman -Q 2>/dev/null | grep -E '^(linux|linux-zen|linux-g14|nvidia|nvidia-open|nvidia-dkms|nvidia-open-dkms|nvidia-utils|cardwire|asusctl|supergfxctl|power-profiles-daemon|hyprland|aquamarine|tlp|tuned|thermald|powertop|auto-cpufreq|brightnessctl|iw) '
  echo "## status"
  show_status
  echo "## helper (root view)"
  priv status 2>&1
  echo "## services (enabled/active)"
  for u in asusd power-profiles-daemon cardwired cardwire supergfxd nvidia-persistenced nvidia-powerd tlp tuned thermald powertop auto-cpufreq; do
    a=$(systemctl is-enabled "$u" 2>/dev/null)
    d=$(systemctl is-active "$u" 2>/dev/null)
    printf '%-24s %s / %s\n' "$u" "${a:--}" "${d:--}"
  done
  echo "## CPU"
  echo "hybrid: P=$(rd /sys/devices/cpu_core/cpus) E=$(rd /sys/devices/cpu_atom/cpus) online=$(rd /sys/devices/system/cpu/online)"
  echo "driver=$(rd /sys/devices/system/cpu/cpu0/cpufreq/scaling_driver) governor=$(rd /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor) pstate=$(rd /sys/devices/system/cpu/intel_pstate/status)"
  for d in /sys/class/powercap/intel-rapl*:0; do
    [ -d "$d" ] && echo "$(basename "$d"): PL1=$(rd "$d/constraint_0_power_limit_uw") win=$(rd "$d/constraint_0_time_window_us") PL2=$(rd "$d/constraint_1_power_limit_uw")"
  done
  echo "idle states (s0ix counters, usec): cpu=$(rd /sys/devices/system/cpu/cpuidle/low_power_idle_cpu_residency_us) system=$(rd /sys/devices/system/cpu/cpuidle/low_power_idle_system_residency_us)"
  echo "## peripherals"
  for a in /sys/class/net/*/wireless; do
    [ -d "$a" ] && {
      a=${a%/wireless}
      echo "wifi ${a##*/}: $(iw dev "${a##*/}" get power_save 2>/dev/null)"
    }
  done
  echo "audio power_save: $(rd /sys/module/snd_hda_intel/parameters/power_save)"
  for d in /sys/bus/usb/devices/*; do
    [[ ${d##*/} == *:* ]] && continue
    [ -e "$d/power/control" ] && printf 'usb %-8s %-28s control=%-5s status=%s\n' "${d##*/}" "$(rd "$d/product")" "$(rd "$d/power/control")" "$(rd "$d/power/runtime_status")"
  done
  echo "autosuspend rules on disk:"
  grep -rIl 'autosuspend\|power/control' /etc/udev/rules.d /usr/lib/udev/rules.d /etc/tlp.d /etc/systemd/system 2>/dev/null | head -n 10
  echo "## Hyprland"
  aq_devices
  have_hypr && hyprctl monitors all 2>/dev/null | grep -E '^Monitor|@'
  echo "## battery"
  if d=$(bat_dir); then
    echo "$(rd "$d/status") $(rd "$d/capacity")% energy_full=$(rd "$d/energy_full") design=$(rd "$d/energy_full_design") cycles=$(rd "$d/cycle_count")"
  fi
}

# ---------- setup ----------
cmd_setup() {
  local src tmp user=${SUDO_USER:-${USER:-$(id -un)}}
  src=${POWER_HELPER_SRC:-$(dirname "$SELF")/power-helper}
  [ -r "$src" ] || die "power-helper not found next to this script ($src)"
  bash -n "$src" || die "power-helper has syntax errors"
  tmp=$(mktemp)
  {
    echo "# managed by power.sh setup - fixed arguments only"
    local first=1 c
    printf '%s ALL=(root) NOPASSWD: ' "$user"
    for c in bat ac gpu-off gpu-on rescan status; do
      [ "$first" = 1 ] || printf ', '
      printf '%s %s' "$HELPER" "$c"
      first=0
    done
    echo
  } >"$tmp"
  sudo visudo -cf "$tmp" >/dev/null || {
    rm -f "$tmp"
    die "generated sudoers rule failed validation"
  }
  log "installing $HELPER and /etc/sudoers.d/power-mode (sudo asks for your password)"
  if ! { sudo install -d -m 0755 "$(dirname "$HELPER")" &&
    sudo install -m 0755 -o root -g root "$src" "$HELPER" &&
    sudo install -m 0440 -o root -g root "$tmp" /etc/sudoers.d/power-mode; }; then
    rm -f "$tmp"
    die "install failed"
  fi
  rm -f "$tmp"
  log "done. /etc/sudoers.d/power-gpu (old rules) can be removed: sudo rm /etc/sudoers.d/power-gpu"
}

# ---------- main (skipped when the file is sourced, e.g. by tests) ----------
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
  bat) cmd_bat ;;
  ac) cmd_ac ;;
  auto) cmd_auto ;;
  toggle) cmd_toggle ;;
  gpu)
    shift
    cmd_gpu "${1:-status}"
    ;;
  status) show_status ;;
  measure) cmd_measure "${2:-15}" ;;
  doctor) cmd_doctor ;;
  setup) cmd_setup ;;
  *)
    echo "Usage: $0 {bat|ac|auto|toggle|status|measure [secs]|doctor|setup|gpu {on|off|toggle|status}}"
    exit 1
    ;;
  esac
fi
