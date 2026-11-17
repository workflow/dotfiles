set -euo pipefail

main() {
  install_fake_tailscale
  write_config
  test_status_shows_selected_tailnet_connected
  test_status_shows_selected_tailnet_stopped
  test_status_falls_back_for_unconfigured_profile
  test_status_reports_unreadable_profiles_without_failing
  test_status_hides_bandwidth_by_default
  test_status_shows_bandwidth_once_toggled
  test_toggle_bandwidth_twice_hides_it_again
  test_next_switches_to_following_tailnet
  test_next_wraps_around
  test_next_skips_tailnets_not_logged_in
  test_next_reconnects_stopped_tailnet_instead_of_switching
  echo "all tailnet-waybar tests passed"
}

test_status_shows_selected_tailnet_connected() {
  reset
  fake_profiles corp corp home
  fake_backend Running 100.101.102.103
  output=$(tailnet-waybar status "$CONFIG")
  assert_field "$output" class tailnet-connected
  assert_field "$output" text C
  assert_field "$output" tooltip "Corp tailnet connected: 100.101.102.103"
}

test_status_shows_selected_tailnet_stopped() {
  reset
  fake_profiles corp corp home
  fake_backend Stopped
  output=$(tailnet-waybar status "$CONFIG")
  assert_field "$output" class tailnet-stopped
  assert_field "$output" text C
  assert_field "$output" tooltip "Corp tailnet down. Right-click to connect."
}

test_status_falls_back_for_unconfigured_profile() {
  reset
  fake_profiles stranger corp stranger
  fake_backend Running 100.101.102.103
  output=$(tailnet-waybar status "$CONFIG")
  assert_field "$output" class tailnet-unknown
  assert_field "$output" text F
  assert_field "$output" tooltip "me@stranger.example: no icon configured. Right-click for the next tailnet."
}

test_status_reports_unreadable_profiles_without_failing() {
  reset
  touch "$TMPDIR/deny-profiles"
  output=$(tailnet-waybar status "$CONFIG")
  assert_field "$output" class tailnet-error
  assert_field "$output" text F
  assert_field "$output" tooltip "Tailscale unavailable: Access denied: profiles access denied"
}

test_status_hides_bandwidth_by_default() {
  reset
  fake_profiles corp corp
  fake_backend Running 100.101.102.103
  fake_traffic 0 0 0
  tailnet-waybar status "$CONFIG" >/dev/null
  fake_traffic 1000000 1024 512
  output=$(tailnet-waybar status "$CONFIG")
  assert_field "$output" text C
}

test_status_shows_bandwidth_once_toggled() {
  reset
  fake_profiles corp corp
  fake_backend Running 100.101.102.103
  tailnet-waybar toggle-bandwidth
  fake_traffic 0 0 0
  tailnet-waybar status "$CONFIG" >/dev/null
  fake_traffic 1000000 1024 512
  output=$(tailnet-waybar status "$CONFIG")
  assert_field "$output" text "$(jq -rn '"C " + "1.0kB/s " + "512.0B/s"')"
}

test_toggle_bandwidth_twice_hides_it_again() {
  reset
  fake_profiles corp corp
  fake_backend Running 100.101.102.103
  tailnet-waybar toggle-bandwidth
  tailnet-waybar toggle-bandwidth
  fake_traffic 0 0 0
  output=$(tailnet-waybar status "$CONFIG")
  assert_field "$output" text C
}

test_next_switches_to_following_tailnet() {
  reset
  fake_profiles corp corp home spare
  fake_backend Running 100.101.102.103
  tailnet-waybar next "$CONFIG"
  assert_calls "switch me@home.example" "up"
}

test_next_wraps_around() {
  reset
  fake_profiles spare corp home spare
  fake_backend Running 100.101.102.103
  tailnet-waybar next "$CONFIG"
  assert_calls "switch me@corp.example" "up"
}

test_next_skips_tailnets_not_logged_in() {
  reset
  fake_profiles corp corp spare
  fake_backend Running 100.101.102.103
  tailnet-waybar next "$CONFIG"
  assert_calls "switch me@spare.example" "up"
}

test_next_reconnects_stopped_tailnet_instead_of_switching() {
  reset
  fake_profiles corp corp home
  fake_backend Stopped
  tailnet-waybar next "$CONFIG"
  assert_calls "up"
}

write_config() {
  CONFIG=$TMPDIR/tailnets.json
  cat >"$CONFIG" <<'EOF'
{
  "fallbackIcon": "F",
  "tailnets": [
    {"account": "me@corp.example", "icon": "C", "label": "Corp"},
    {"account": "me@home.example", "icon": "H", "label": "Home"},
    {"account": "me@spare.example", "icon": "S", "label": "Spare"}
  ]
}
EOF
}

reset() {
  rm -rf "$TMPDIR/run" "$TMPDIR/deny-profiles" "$TMPDIR/calls" "$TMPDIR/stats"
  mkdir -p "$TMPDIR/run" "$TMPDIR/stats"
  touch "$TMPDIR/calls"
  export XDG_RUNTIME_DIR=$TMPDIR/run
  export TAILNET_WAYBAR_STATS_DIR=$TMPDIR/stats
  fake_traffic 0 0 0
}

install_fake_tailscale() {
  mkdir -p "$TMPDIR/bin"
  echo "#!$(command -v bash)" >"$TMPDIR/bin/tailscale"
  cat >>"$TMPDIR/bin/tailscale" <<'EOF'
case "$*" in
  "switch --list --json")
    if [[ -e "$TMPDIR/deny-profiles" ]]; then
      echo "Access denied: profiles access denied" >&2
      echo "" >&2
      echo "Use 'sudo tailscale switch --list --json'." >&2
      exit 1
    fi
    cat "$TMPDIR/profiles.json" ;;
  "status --json") cat "$TMPDIR/status.json" ;;
  "switch "* | up | down) echo "$*" >>"$TMPDIR/calls" ;;
  *) echo "fake tailscale: unexpected args: $*" >&2; exit 2 ;;
esac
EOF
  chmod +x "$TMPDIR/bin/tailscale"
  export PATH="$TMPDIR/bin:$PATH"
}

# fake_profiles <selected> <logged-in>... using short names for me@<name>.example
fake_profiles() {
  local selected=$1
  shift
  jq -n --arg selected "$selected" '$ARGS.positional | map({account: "me@\(.).example", selected: (. == $selected)})' --args "$@" \
    >"$TMPDIR/profiles.json"
}

fake_backend() {
  local state=$1 ip=${2:-}
  jq -n --arg state "$state" --arg ip "$ip" '{BackendState: $state, Self: {TailscaleIPs: (if $ip == "" then null else [$ip] end)}}' \
    >"$TMPDIR/status.json"
}

fake_traffic() {
  local now_us=$1 rx=$2 tx=$3
  export TAILNET_WAYBAR_NOW_US=$now_us
  echo "$rx" >"$TMPDIR/stats/rx_bytes"
  echo "$tx" >"$TMPDIR/stats/tx_bytes"
}

assert_field() {
  local json=$1 field=$2 expected=$3 actual
  actual=$(jq -r --arg f "$field" '.[$f]' <<<"$json")
  [[ "$actual" == "$expected" ]] || fail "expected $field='$expected', got '$actual' in $json"
}

assert_calls() {
  local expected actual
  expected=$(printf '%s\n' "$@")
  actual=$(cat "$TMPDIR/calls")
  [[ "$actual" == "$expected" ]] || fail "expected tailscale calls [$expected], got [$actual]"
}

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

main
