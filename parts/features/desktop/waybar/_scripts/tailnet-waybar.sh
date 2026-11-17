# Usage: tailnet-waybar status <config.json>     print waybar custom-module JSON
#        tailnet-waybar next <config.json>       switch to the next configured tailnet (or reconnect a stopped one)
#        tailnet-waybar toggle-bandwidth
# config.json: {"fallbackIcon": "...", "tailnets": [{"account": "...", "icon": "...", "label": "..."}]}

STATE_DIR=${XDG_RUNTIME_DIR:?XDG_RUNTIME_DIR must be set}/tailnet-waybar
STATS_DIR=${TAILNET_WAYBAR_STATS_DIR:-/sys/class/net/tailscale0/statistics}

main() {
  mkdir -p "$STATE_DIR"
  case "${1:-} $#" in
    "status 2") print_status "$2" ;;
    "next 2") switch_to_next "$2" ;;
    "toggle-bandwidth 1") toggle_bandwidth ;;
    *) die "usage: tailnet-waybar status|next <config.json> | toggle-bandwidth" ;;
  esac
}

print_status() {
  local config=$1 profiles selected tailnet
  if ! profiles=$(tailscale switch --list --json 2>&1); then
    emit error "$(fallback_icon "$config")" "Tailscale unavailable: $(head -n1 <<<"$profiles")"
    return
  fi
  selected=$(selected_account "$profiles")
  tailnet=$(configured_tailnet "$config" "$selected")
  if [[ -z "$tailnet" ]]; then
    emit unknown "$(fallback_icon "$config")" "$selected: no icon configured. Right-click for the next tailnet."
    return
  fi
  print_tailnet_status "$(jq -r .icon <<<"$tailnet")" "$(jq -r .label <<<"$tailnet")"
}

print_tailnet_status() {
  local icon=$1 label=$2
  if [[ "$(backend_state)" == "Running" ]]; then
    local rates
    read -r -a rates <<<"$(shown_bandwidth)"
    emit connected "$icon" "$label tailnet connected: $(tailscale_ip)" "${rates[@]}"
  else
    emit stopped "$icon" "$label tailnet down. Right-click to connect."
  fi
}

switch_to_next() {
  local config=$1 profiles selected next
  profiles=$(tailscale switch --list --json)
  selected=$(selected_account "$profiles")
  if [[ "$(backend_state)" != "Running" && -n "$(configured_tailnet "$config" "$selected")" ]]; then
    tailscale up
    return
  fi
  next=$(next_account "$config" "$profiles" "$selected")
  [[ -n "$next" && "$next" != "$selected" ]] || return 0
  tailscale switch "$next"
  tailscale up
}

toggle_bandwidth() {
  if [[ -e "$STATE_DIR/show-bandwidth" ]]; then
    rm "$STATE_DIR/show-bandwidth"
  else
    touch "$STATE_DIR/show-bandwidth"
  fi
}

selected_account() {
  jq -r 'map(select(.selected)) | first | .account // ""' <<<"$1"
}

configured_tailnet() {
  jq -c --arg a "$2" '.tailnets[] | select(.account == $a)' "$1"
}

fallback_icon() {
  jq -r .fallbackIcon "$1"
}

# Next configured tailnet after <selected> that is logged in, in config order, wrapping around.
next_account() {
  jq -r --argjson profiles "$2" --arg selected "$3" '
    ($profiles | map(.account)) as $loggedIn
    | [.tailnets[].account | select(. as $a | $loggedIn | index($a))] as $candidates
    | if ($candidates | length) == 0 then ""
      else $candidates[((($candidates | index($selected)) // -1) + 1) % ($candidates | length)]
      end
  ' "$1"
}

backend_state() {
  tailscale status --json | jq -r '.BackendState'
}

tailscale_ip() {
  tailscale status --json | jq -r '.Self.TailscaleIPs[0] // ""'
}

# Prints "<down> <up>" when the readout is toggled on. Samples on every call
# so a rate is ready the moment it is.
shown_bandwidth() {
  local rates
  rates=$(sample_bandwidth)
  if [[ -e "$STATE_DIR/show-bandwidth" ]]; then
    echo "$rates"
  fi
}

sample_bandwidth() {
  [[ -r "$STATS_DIR/rx_bytes" && -r "$STATS_DIR/tx_bytes" ]] || return 0
  local now rx tx previous_now previous_rx previous_tx
  now=${TAILNET_WAYBAR_NOW_US:-${EPOCHREALTIME/./}}
  rx=$(<"$STATS_DIR/rx_bytes")
  tx=$(<"$STATS_DIR/tx_bytes")
  if [[ -r "$STATE_DIR/sample" ]]; then
    read -r previous_now previous_rx previous_tx <"$STATE_DIR/sample"
  fi
  echo "$now $rx $tx" >"$STATE_DIR/sample"
  [[ -n "${previous_now:-}" ]] && ((now > previous_now)) || return 0
  echo "$(rate "$rx" "$previous_rx" "$now" "$previous_now") $(rate "$tx" "$previous_tx" "$now" "$previous_now")"
}

# Counters reset when the interface is recreated on a profile switch; report 0 then.
rate() {
  local bytes=$1 previous_bytes=$2 now=$3 previous_now=$4 per_second=0
  if ((bytes >= previous_bytes)); then
    per_second=$(((bytes - previous_bytes) * 1000000 / (now - previous_now)))
  fi
  waybar_pow_format "$per_second"
}

# Mirrors waybar's {bandwidthDownBytes}: decimal prefixes, one decimal place.
waybar_pow_format() {
  awk -v value="$1" 'BEGIN {
    split(",k,M,G,T,P", prefixes, ",")
    for (i = 1; value >= 1000 && i < 6; i++) value /= 1000
    printf "%.1f%sB/s\n", value, prefixes[i]
  }'
}

# emit <state> <icon> <tooltip> [<down> <up>]
emit() {
  local state=$1 icon=$2 tooltip=$3 down=${4:-} up=${5:-}
  # Chevrons U+F078 / U+F077, as in the network modules' format-alt.
  jq -cn --arg state "$state" --arg icon "$icon" --arg tooltip "$tooltip" --arg down "$down" --arg up "$up" '
  ([61560] | implode) as $chevronDown
  | ([61559] | implode) as $chevronUp
  | {
    text: (if $down == "" then $icon else "\($icon) \($chevronDown)\($down) \($chevronUp)\($up)" end),
    alt: $state,
    class: "tailnet-\($state)",
    tooltip: $tooltip
  }'
}

die() {
  echo "tailnet-waybar: $*" >&2
  exit 1
}

main "$@"
