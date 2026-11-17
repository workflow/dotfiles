# Usage: tailnet-waybar <tailscale account> <label>
# Prints waybar custom-module JSON describing that tailnet's state.

main() {
  [[ $# -eq 2 ]] || die "usage: tailnet-waybar <account> <label>"
  local account=$1 label=$2

  local selected
  selected=$(is_selected "$account")
  if [[ "$selected" != "true" ]]; then
    emit inactive "$label tailnet inactive. Click to switch."
  elif [[ "$(backend_state)" == "Running" ]]; then
    emit connected "$label tailnet connected: $(tailscale_ip)"
  else
    emit stopped "$label tailnet down. Click to connect."
  fi
}

is_selected() {
  local account=$1 selected
  selected=$(tailscale switch --list --json | jq -r --arg a "$1" '.[] | select(.account == $a) | .selected')
  [[ -n "$selected" ]] || die "no tailscale profile for account '$account'"
  echo "$selected"
}

backend_state() {
  tailscale status --json | jq -r '.BackendState'
}

tailscale_ip() {
  tailscale status --json | jq -r '.Self.TailscaleIPs[0] // ""'
}

emit() {
  local state=$1 tooltip=$2
  jq -cn --arg state "$state" --arg tooltip "$tooltip" '{alt: $state, class: "tailnet-\($state)", tooltip: $tooltip}'
}

die() {
  echo "tailnet-waybar: $*" >&2
  exit 1
}

main "$@"
