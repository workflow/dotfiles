{
  lib,
  writeShellApplication,
  coreutils,
  jq,
  util-linux,
  niri,
  fuzzel,
  libnotify,
  glib,
  braveLauncher,
  # [{label, directory}] offered as "New <label> window"; directory is Brave's --profile-directory.
  profiles,
}:
assert lib.all (profile: lib.attrNames profile == ["directory" "label"]) profiles;
  writeShellApplication {
    name = "brave-link-picker";
    runtimeInputs = [coreutils jq util-linux niri fuzzel libnotify glib braveLauncher];
    text =
      ''
        profiles_json=${lib.escapeShellArg (builtins.toJSON profiles)}
      ''
      + builtins.readFile ./scripts/brave-link-picker.sh;
  }
