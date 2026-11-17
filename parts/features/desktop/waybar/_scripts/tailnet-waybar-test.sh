set -euo pipefail

main() {
  install_fake_tailscale
  test_selected_and_running_is_connected
  test_selected_but_stopped_is_stopped
  test_other_tailnet_selected_is_inactive
  test_unknown_account_fails
  echo "all tailnet-waybar tests passed"
}

test_selected_and_running_is_connected() {
  fake_profiles "me@corp.example" "me@home.example"
  fake_backend Running 100.101.102.103
  output=$(tailnet-waybar me@corp.example Corp)
  assert_field "$output" class tailnet-connected
  assert_field "$output" tooltip "Corp tailnet connected: 100.101.102.103"
}

test_selected_but_stopped_is_stopped() {
  fake_profiles "me@corp.example" "me@home.example"
  fake_backend Stopped
  output=$(tailnet-waybar me@corp.example Corp)
  assert_field "$output" class tailnet-stopped
  assert_field "$output" tooltip "Corp tailnet down. Click to connect."
}

test_other_tailnet_selected_is_inactive() {
  fake_profiles "me@corp.example" "me@home.example"
  fake_backend Running 100.101.102.103
  output=$(tailnet-waybar me@home.example Home)
  assert_field "$output" class tailnet-inactive
  assert_field "$output" tooltip "Home tailnet inactive. Click to switch."
}

test_unknown_account_fails() {
  fake_profiles "me@corp.example" "me@home.example"
  fake_backend Running 100.101.102.103
  if tailnet-waybar nobody@nowhere.example Nowhere 2>/dev/null; then
    fail "expected an unknown account to fail"
  fi
}

install_fake_tailscale() {
  mkdir -p "$TMPDIR/bin"
  echo "#!$(command -v bash)" >"$TMPDIR/bin/tailscale"
  cat >>"$TMPDIR/bin/tailscale" <<'EOF'
case "$*" in
  "switch --list --json") cat "$TMPDIR/profiles.json" ;;
  "status --json") cat "$TMPDIR/status.json" ;;
  *) echo "fake tailscale: unexpected args: $*" >&2; exit 2 ;;
esac
EOF
  chmod +x "$TMPDIR/bin/tailscale"
  export PATH="$TMPDIR/bin:$PATH"
}

# First account is the selected one.
fake_profiles() {
  local selected=$1
  shift
  jq -n --arg selected "$selected" --args '[$selected, $ARGS.positional[]] | unique | map({account: ., selected: (. == $selected)})' "$selected" "$@" \
    >"$TMPDIR/profiles.json"
}

fake_backend() {
  local state=$1 ip=${2:-}
  jq -n --arg state "$state" --arg ip "$ip" '{BackendState: $state, Self: {TailscaleIPs: (if $ip == "" then null else [$ip] end)}}' \
    >"$TMPDIR/status.json"
}

assert_field() {
  local json=$1 field=$2 expected=$3 actual
  actual=$(jq -r --arg f "$field" '.[$f]' <<<"$json")
  [[ "$actual" == "$expected" ]] || fail "expected $field='$expected', got '$actual' in $json"
}

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

main
