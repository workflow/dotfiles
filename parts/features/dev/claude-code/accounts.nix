{...}: {
  # Extra Claude accounts, each picked by the directory claude starts in. The
  # personal account keeps ~/.claude; account <name> gets ~/.claude-<name>, which
  # shares everything but its logins (.credentials.json holds both the claude.ai
  # and the MCP OAuth tokens) and its state (.claude.json).
  flake.modules.homeManager.claude-code = {
    config,
    lib,
    pkgs,
    osConfig,
    ...
  }: let
    accounts = config.dendrix.claudeCode.accounts;
    home = config.home.homeDirectory;
    configDir = config.programs.claude-code.configDir;
    mcpServers = config.programs.claude-code.mcpServers;
    personalSettings = config.home.file."${configDir}/settings.json".source;

    sharedConfig = ["CLAUDE.md" "hooks" "skills" "plugins" "projects" "plans" "history.jsonl"];

    accountDir = name: ".claude-${name}";
    accountConfigDir = name: "${home}/${accountDir name}";
    expandHome = dir:
      if lib.hasPrefix "~/" dir
      then home + lib.removePrefix "~" dir
      else dir;

    accountSettings = pkgs.runCommand "claude-account-settings.json" {nativeBuildInputs = [pkgs.jq];} ''
      jq --argjson denied ${lib.escapeShellArg (builtins.toJSON personalMcpServerDenylist)} \
        '.deniedMcpServers = (.deniedMcpServers // []) + $denied' ${personalSettings} >$out
    '';
    personalMcpServerDenylist = lib.mapAttrsToList (_: server: {serverUrl = server.url;}) mcpServers;

    sharedConfigLinks = name:
      lib.listToAttrs (map (entry:
        lib.nameValuePair "${accountDir name}/${entry}" {
          source = config.lib.file.mkOutOfStoreSymlink "${configDir}/${entry}";
        })
      sharedConfig);

    installAccountSettings = name: ''
      run rm -f "${accountConfigDir name}/settings.json"
      run install -m644 -DT ${accountSettings} "${accountConfigDir name}/settings.json"
    '';

    # The wrapper exports CLAUDE_CONFIG_DIR to every child, so each branch sets
    # it explicitly rather than trusting what the shell inherited.
    claudeFunction = ''
      set -l repository (__claude_repository_path)
      ${lib.concatStrings (lib.mapAttrsToList accountBranch accounts)}
      CLAUDE_CONFIG_DIR=${configDir} command claude $argv
    '';
    accountBranch = name: account: ''
      if string match -q -r -- ${lib.escapeShellArg "^${lib.escapeRegex (expandHome account.directory)}(/|$)"} $repository
          CLAUDE_CONFIG_DIR=${accountConfigDir name} command claude $argv
          return
      end
    '';

    # A jj workspace can live outside its repository (herdr puts them under
    # ~/.herdr/workspaces); its .jj/repo file points back at the repository's
    # .jj/repo, relative to the workspace's .jj. Accounts follow the repository,
    # as jj's own --when.repositories scopes do.
    repositoryPathFunction = ''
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
  in {
    options.dendrix.claudeCode.accounts = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule {
        options.directory = lib.mkOption {
          type = lib.types.str;
          description = "Directory tree (absolute or ~/-relative) whose claude sessions use this account";
        };
      });
      default = {};
      description = "Claude accounts besides the personal one, keyed by name. Values are set in the secrets flake; an empty default keeps CI evaluable.";
    };

    config = lib.mkIf (accounts != {}) {
      assertions =
        lib.mapAttrsToList (name: account: {
          assertion = lib.hasPrefix "/" account.directory || lib.hasPrefix "~/" account.directory;
          message = "dendrix.claudeCode.accounts.${name}.directory must be absolute or start with ~/, got '${account.directory}'";
        })
        accounts
        ++ lib.mapAttrsToList (name: server: {
          assertion = server ? url;
          message = "programs.claude-code.mcpServers.${name} has no url, so other Claude accounts cannot deny it";
        })
        mcpServers;

      home.persistence."/persist" = lib.mkIf osConfig.dendrix.isImpermanent {
        directories = map accountDir (lib.attrNames accounts);
      };

      home.file = lib.mkMerge (map sharedConfigLinks (lib.attrNames accounts));

      home.activation.claudeCodeAccountSettings =
        lib.hm.dag.entryAfter ["writeBoundary"]
        (lib.concatMapStrings installAccountSettings (lib.attrNames accounts));

      programs.fish.functions = {
        claude = {
          wraps = "claude";
          body = claudeFunction;
        };
        __claude_repository_path = repositoryPathFunction;
      };
    };
  };
}
