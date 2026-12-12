#!/bin/bash
set -euo pipefail

usage() {
  echo "usage: ${0##*/} {full|select|window|screen}" >&2
  exit 1
}

case ${1:-} in
full)
  grim - | swappy -f -
  ;;
select)
  region=$(slurp) || exit 0 # selection cancelled
  grim -g "$region" - | swappy -f -
  ;;
window)
  region=$(hyprctl activewindow -j |
    jq -r 'select(.address != null) | "\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1])"')
  [[ -n $region ]] || {
    notify-send "Screenshot failed" "No active window." --app-name="Grim"
    exit 1
  }
  grim -g "$region" - | swappy -f -
  ;;
screen)
  output=$(hyprctl monitors -j | jq -r '.[] | select(.focused) | .name')
  grim -o "$output" - | swappy -f -
  ;;
*)
  usage
  ;;
esac
