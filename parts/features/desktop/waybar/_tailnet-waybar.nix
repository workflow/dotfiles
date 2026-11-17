{
  writeShellApplication,
  jq,
}:
# tailscale is deliberately taken from PATH so the CLI matches the running daemon.
writeShellApplication {
  name = "tailnet-waybar";
  runtimeInputs = [jq];
  text = builtins.readFile ./_scripts/tailnet-waybar.sh;
}
