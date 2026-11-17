{
  writeShellApplication,
  coreutils,
  gawk,
  jq,
}:
# tailscale is deliberately taken from PATH so the CLI matches the running daemon.
writeShellApplication {
  name = "tailnet-waybar";
  runtimeInputs = [coreutils gawk jq];
  text = builtins.readFile ./_scripts/tailnet-waybar.sh;
}
