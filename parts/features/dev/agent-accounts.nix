{...}: {
  # Agents with per-directory accounts (claude-code, codex) pick the account by
  # the repository the session starts in.
  flake.modules.homeManager.agent-accounts = {...}: {
    # A jj workspace can live outside its repository (herdr puts them under
    # ~/.herdr/workspaces); its .jj/repo file points back at the repository's
    # .jj/repo, relative to the workspace's .jj. Accounts follow the repository,
    # as jj's own --when.repositories scopes do.
    programs.fish.functions.__agent_repository_path = ''
      set -l dir $PWD
      while test $dir != /
          if test -f $dir/.jj/repo
              set -l store (string trim < $dir/.jj/repo)
              string match -q -- '/*' $store; or set store $dir/.jj/$store
              path resolve $store/../..
              return
          end
          test -d $dir/.jj; and break
          set dir (path dirname $dir)
      end
      echo $PWD
    '';
  };
}
