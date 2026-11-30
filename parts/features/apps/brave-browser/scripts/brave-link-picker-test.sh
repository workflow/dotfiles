set -euo pipefail

main() {
  test_without_url_launches_brave_directly
  test_without_brave_windows_offers_new_window_per_profile
  test_without_brave_windows_and_menu_cancelled_drops_link
  test_without_profiles_offers_plain_new_window
  test_picking_brave_window_opens_link_there
  test_picking_brave_window_announces_url_while_picking
  test_picking_other_window_opens_new_profile_window_on_its_workspace
  test_picking_other_window_and_menu_cancelled_drops_link
  test_cancelled_pick_drops_link
  test_empty_pick_output_drops_link
  echo "all brave-link-picker tests passed"
}

test_without_url_launches_brave_directly() {
  reset
  fake_windows brave_window
  "$PICKER"
  assert_calls "brave-launch"
}

test_without_brave_windows_offers_new_window_per_profile() {
  reset
  fake_windows other_window
  fake_menu_choice 1
  "$PICKER" https://example.com
  assert_calls \
    "fuzzel --dmenu --index --prompt Open https://example.com in: " \
    "brave-launch --profile-directory=Profile 1 --new-window https://example.com"
  assert_menu "New Personal window" "New Work window"
}

test_without_brave_windows_and_menu_cancelled_drops_link() {
  reset
  fake_windows
  fake_menu_cancel
  "$PICKER" https://example.com
  assert_calls "fuzzel --dmenu --index --prompt Open https://example.com in: "
}

test_without_profiles_offers_plain_new_window() {
  reset
  fake_windows
  fake_menu_choice 0
  "$PICKER_WITHOUT_PROFILES" https://example.com
  assert_menu "New window"
  assert_call_contains "brave-launch --new-window https://example.com"
}

test_picking_brave_window_opens_link_there() {
  reset
  fake_windows brave_window other_window
  fake_pick brave_window
  "$PICKER" https://example.com
  assert_calls \
    "notify-send --print-id --expire-time=0 Pick a window for https://example.com" \
    "niri msg action open-overview" \
    "niri msg pick-window" \
    "niri msg action close-overview" \
    "gdbus close-notification 42" \
    "niri msg action focus-window --id 7" \
    "brave-launch https://example.com"
}

test_picking_brave_window_announces_url_while_picking() {
  reset
  fake_windows brave_window
  fake_pick brave_window
  "$PICKER" https://a.example https://b.example
  assert_call_contains 'notify-send --print-id --expire-time=0 Pick a window for https://a.example\nhttps://b.example'
  assert_call_contains "brave-launch https://a.example https://b.example"
}

test_picking_other_window_opens_new_profile_window_on_its_workspace() {
  reset
  fake_windows brave_window other_window
  fake_pick other_window
  fake_menu_choice 0
  "$PICKER" https://example.com
  assert_calls \
    "notify-send --print-id --expire-time=0 Pick a window for https://example.com" \
    "niri msg action open-overview" \
    "niri msg pick-window" \
    "niri msg action close-overview" \
    "gdbus close-notification 42" \
    "fuzzel --dmenu --index --prompt Open https://example.com in: " \
    "niri msg action focus-window --id 3" \
    "brave-launch --profile-directory=Default --new-window https://example.com"
}

test_picking_other_window_and_menu_cancelled_drops_link() {
  reset
  fake_windows brave_window other_window
  fake_pick other_window
  fake_menu_cancel
  "$PICKER" https://example.com
  assert_no_call_matching "focus-window"
  assert_no_call_matching "brave-launch"
}

test_cancelled_pick_drops_link() {
  reset
  fake_windows brave_window
  fake_pick_output "null"
  "$PICKER" https://example.com
  assert_calls \
    "notify-send --print-id --expire-time=0 Pick a window for https://example.com" \
    "niri msg action open-overview" \
    "niri msg pick-window" \
    "niri msg action close-overview" \
    "gdbus close-notification 42"
}

test_empty_pick_output_drops_link() {
  reset
  fake_windows brave_window
  fake_pick_output ""
  "$PICKER" https://example.com
  assert_no_call_matching "brave-launch"
  assert_call_contains "niri msg action close-overview"
}

# --- fakes -----------------------------------------------------------------

reset() {
  FAKE_DIR=$(mktemp -d)
  export FAKE_DIR
  export XDG_RUNTIME_DIR="$FAKE_DIR"
  : >"$FAKE_DIR/calls"
}

brave_window() {
  echo '{"id": 7, "app_id": "brave-browser", "title": "Linear - Brave", "workspace_id": 2}'
}

other_window() {
  echo '{"id": 3, "app_id": "slack", "title": "Slack", "workspace_id": 9}'
}

fake_windows() {
  local window
  for window in "$@"; do "$window"; done | jq -s . >"$FAKE_DIR/windows.json"
}

fake_pick() {
  "$1" >"$FAKE_DIR/pick.json"
}

fake_pick_output() {
  printf '%s' "$1" >"$FAKE_DIR/pick.json"
}

fake_menu_choice() {
  echo "$1" >"$FAKE_DIR/menu-choice"
}

fake_menu_cancel() {
  rm -f "$FAKE_DIR/menu-choice"
}

# --- assertions ------------------------------------------------------------

assert_calls() {
  local expected actual
  expected=$(printf '%s\n' "$@")
  actual=$(cat "$FAKE_DIR/calls")
  if [ "$expected" != "$actual" ]; then
    fail "${FUNCNAME[1]}: calls differ" "$expected" "$actual"
  fi
}

assert_call_contains() {
  if ! grep -qF -- "$1" "$FAKE_DIR/calls"; then
    fail "${FUNCNAME[1]}: missing call" "$1" "$(cat "$FAKE_DIR/calls")"
  fi
}

assert_no_call_matching() {
  if grep -qF -- "$1" "$FAKE_DIR/calls"; then
    fail "${FUNCNAME[1]}: unexpected call" "no call matching '$1'" "$(cat "$FAKE_DIR/calls")"
  fi
}

assert_menu() {
  local expected actual
  expected=$(printf '%s\n' "$@")
  actual=$(cat "$FAKE_DIR/menu-input")
  if [ "$expected" != "$actual" ]; then
    fail "${FUNCNAME[1]}: menu differs" "$expected" "$actual"
  fi
}

fail() {
  printf 'FAIL %s\n--- expected\n%s\n--- actual\n%s\n' "$1" "$2" "$3" >&2
  exit 1
}

main
