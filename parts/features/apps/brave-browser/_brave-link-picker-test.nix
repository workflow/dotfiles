{pkgs}: let
  # Each stub appends its invocation to $FAKE_DIR/calls, newlines escaped so one call stays one line.
  record = ''printf '%s\n' "''${CALL//$'\n'/\\n}" >>"$FAKE_DIR/calls"'';

  niri = pkgs.writeShellScriptBin "niri" ''
    set -euo pipefail
    [ "$1" = msg ] || { echo "fake niri: unexpected $*" >&2; exit 1; }
    shift
    if [ "$1" = -j ] || [ "$1" = --json ]; then shift; fi
    case "$1" in
      windows) cat "$FAKE_DIR/windows.json" ;;
      pick-window) CALL="niri msg pick-window"; ${record}; cat "$FAKE_DIR/pick.json" ;;
      action) CALL="niri msg $*"; ${record} ;;
      *) echo "fake niri: unexpected msg $*" >&2; exit 1 ;;
    esac
  '';

  fuzzel = pkgs.writeShellScriptBin "fuzzel" ''
    set -euo pipefail
    CALL="fuzzel $*"; ${record}
    cat >"$FAKE_DIR/menu-input"
    [ -f "$FAKE_DIR/menu-choice" ] || exit 1
    cat "$FAKE_DIR/menu-choice"
  '';

  libnotify = pkgs.writeShellScriptBin "notify-send" ''
    set -euo pipefail
    CALL="notify-send $*"; ${record}
    echo 42
  '';

  glib = pkgs.writeShellScriptBin "gdbus" ''
    set -euo pipefail
    [[ "$*" == *org.freedesktop.Notifications.CloseNotification* ]] || { echo "fake gdbus: unexpected $*" >&2; exit 1; }
    CALL="gdbus close-notification ''${*: -1}"; ${record}
  '';

  braveLauncher = pkgs.writeShellScriptBin "brave-launch" ''
    set -euo pipefail
    CALL="brave-launch''${*:+ $*}"; ${record}
  '';

  linkPickerWith = profiles:
    pkgs.callPackage ./_brave-link-picker.nix {
      inherit niri fuzzel libnotify glib braveLauncher profiles;
    };

  linkPicker = linkPickerWith [
    {
      label = "Personal";
      directory = "Default";
    }
    {
      label = "Work";
      directory = "Profile 1";
    }
  ];
  linkPickerWithoutProfiles = linkPickerWith [];
in
  pkgs.runCommand "brave-link-picker-test" {
    nativeBuildInputs = [pkgs.jq];
    PICKER = "${linkPicker}/bin/brave-link-picker";
    PICKER_WITHOUT_PROFILES = "${linkPickerWithoutProfiles}/bin/brave-link-picker";
  } ''
    bash ${./scripts/brave-link-picker-test.sh}
    touch "$out"
  ''
