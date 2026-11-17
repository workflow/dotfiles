{
  pkgs,
  tailnetWaybar,
}:
pkgs.runCommand "tailnet-waybar-test" {
  nativeBuildInputs = [tailnetWaybar pkgs.jq];
} ''
  bash ${./_scripts/tailnet-waybar-test.sh}
  touch "$out"
''
