# Asks where a link should open: click a Brave window in the niri overview to open it there,
# or click any other window to open a new window of a chosen profile on that window's workspace.

readonly brave_app_id="brave-browser"

main() {
  if [ $# -eq 0 ]; then
    exec brave-launch
  fi
  wait_for_earlier_links
  if has_brave_windows; then
    open_in_picked_window "$@"
  else
    open_in_new_window "$@"
  fi
}

open_in_picked_window() {
  pick_window_announcing "$@"
  [ -n "$picked_window" ] || return 0
  local id app_id
  id=$(jq -r .id <<<"$picked_window")
  app_id=$(jq -r .app_id <<<"$picked_window")
  [[ "$id" =~ ^[0-9]+$ ]] || die "picked window has no numeric id: $picked_window"
  if [ "$app_id" = "$brave_app_id" ]; then
    # Brave hands a URL to its last active window, so focusing the window is what targets it.
    niri msg action focus-window --id "$id"
    launch_brave "$@"
  else
    open_in_new_window "$@" --beside-window "$id"
  fi
}

open_in_new_window() {
  local urls=() beside_window=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --beside-window) beside_window="$2" && shift 2 ;;
      *) urls+=("$1") && shift ;;
    esac
  done
  local directory
  directory=$(choose_profile_directory "${urls[0]}") || return 0
  if [ -n "$beside_window" ]; then
    # New windows open on the focused workspace.
    niri msg action focus-window --id "$beside_window"
  fi
  if [ -n "$directory" ]; then
    launch_brave --profile-directory="$directory" --new-window "${urls[@]}"
  else
    launch_brave --new-window "${urls[@]}"
  fi
}

pick_window_announcing() {
  local notification_id
  notification_id=$(notify-send --print-id --expire-time=0 "Pick a window for" "$(printf '%s\n' "$@")")
  niri msg action open-overview
  picked_window=$(niri msg -j pick-window || true)
  niri msg action close-overview
  close_notification "$notification_id"
  if [ "$picked_window" = null ]; then
    picked_window=""
  fi
}

# Prints the chosen profile's directory, empty for "no particular profile"; fails when cancelled.
choose_profile_directory() {
  local menu index
  # shellcheck disable=SC2154 # profiles_json ([{label, directory}]) is prepended by _brave-link-picker.nix
  menu=$(jq -c 'if length == 0 then [{label: "New window", directory: ""}] else map({label: "New \(.label) window", directory}) end' <<<"$profiles_json")
  index=$(jq -r '.[].label' <<<"$menu" | fuzzel --dmenu --index --prompt "Open $1 in: ") || return 1
  [[ "$index" =~ ^[0-9]+$ ]] || return 1
  jq -er --argjson index "$index" '.[$index].directory' <<<"$menu"
}

has_brave_windows() {
  niri msg -j windows | jq -e --arg app_id "$brave_app_id" 'any(.[]; .app_id == $app_id)' >/dev/null
}

close_notification() {
  gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
    --method org.freedesktop.Notifications.CloseNotification "$1" >/dev/null
}

# Two links clicked in quick succession would otherwise open two overviews fighting over one pick.
wait_for_earlier_links() {
  exec {lock_fd}>"${XDG_RUNTIME_DIR:?}/brave-link-picker.lock"
  flock "$lock_fd"
}

# A freshly started Brave lives on in this process, so it must not inherit the lock.
launch_brave() {
  exec brave-launch "$@" {lock_fd}>&-
}

die() {
  echo "brave-link-picker: $*" >&2
  exit 1
}

main "$@"
