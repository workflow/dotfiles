{
  pkgs,
  jujutsu,
  jjWorkspaceDirenvTrust,
}:
pkgs.runCommand "jj-workspace-direnv-trust-test" {
  # git: `jj workspace add` creates a git worktree since jj 0.46.
  nativeBuildInputs = [jjWorkspaceDirenvTrust jujutsu pkgs.git pkgs.direnv pkgs.jq];
} ''
  bash ${./scripts/jj-workspace-direnv-trust-test.sh}
  touch "$out"
''
