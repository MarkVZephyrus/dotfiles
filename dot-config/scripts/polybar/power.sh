#!/bin/bash

# MUX: 0 = dGPU drives the display, 1 = Optimus (set via asusctl armoury)
MUX_FILE="/sys/class/firmware-attributes/asus-armoury/attributes/gpu_mux_mode/current_value"

if [ -r "$MUX_FILE" ] && [ "$(<"$MUX_FILE")" == "0" ]; then
  GPU_MODE="AsusMuxDgpu"
else
  GPU_MODE="$(cardwire get | awk -F': *' '/^Current Mode/ {print tolower($2)}')"
fi

POWER_MODE="$(asusctl profile get | grep Active | awk '{print $NF}')"

declare -A GPU
GPU["AsusMuxDgpu"]="󰇋"
GPU["hybrid"]="󱅋"
GPU["integrated"]="󱅊"
GPU["smart"]="󰚩"
GPU["manual"]="󰒓"

declare -A POWER
POWER["Quiet"]="󰛓"
POWER["LowPower"]="󰛓"
POWER["Balanced"]="󰗑"
POWER["Performance"]="󰈸"

# Show "?" if a daemon is down or reports an unknown mode
echo "${GPU[${GPU_MODE:-unknown}]:-?} + ${POWER[${POWER_MODE:-unknown}]:-?}"

if [ "$1" == "next" ]; then
  asusctl profile next >/dev/null 2>&1
  dunstify -h string:x-dunst-stack-tag:asus_profile "AsusCTL" "Current Profile: $(asusctl profile get | grep Active | awk '{print $NF}')" -a "ASUS"
fi
