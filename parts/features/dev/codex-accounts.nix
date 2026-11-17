{...}: {
  # Extra Codex accounts, each picked by the repository codex starts in. The
  # personal account keeps ~/.codex; account <name> gets ~/.codex-<name>, which
  # shares instructions, rules, skills and history but keeps its own login
  # (auth.json), user config layer (config.toml: project trust) and the SQLite
  # thread index. The Nix-managed system layer /etc/codex/config.toml applies
  # to every account.
  flake.modules.homeManager.codex = {
    config,
    lib,
    osConfig,
    ...
  }: let
    accounts = config.dendrix.codex.accounts;
    home = config.home.homeDirectory;
    personalHome = "${home}/.codex";

    sharedState = ["AGENTS.md" "rules" "skills" "sessions" "history.jsonl" "memories"];

    accountDir = name: ".codex-${name}";
    accountHome = name: "${home}/${accountDir name}";
    expandHome = dir:
      if lib.hasPrefix "~/" dir
      then home + lib.removePrefix "~" dir
      else dir;

    sharedStateLinks = name:
      lib.listToAttrs (map (entry:
        lib.nameValuePair "${accountDir name}/${entry}" {
          source = config.lib.file.mkOutOfStoreSymlink "${personalHome}/${entry}";
        })
      sharedState);

    # Codex exports CODEX_HOME to its tool shells, so each branch sets it
    # explicitly rather than trusting what the shell inherited.
    codexFunction = ''
      set -l repository (__agent_repository_path)
      ${lib.concatStrings (lib.mapAttrsToList accountBranch accounts)}
      CODEX_HOME=${personalHome} command codex $argv
    '';
    accountBranch = name: account: ''
      if string match -q -r -- ${lib.escapeShellArg "^${lib.escapeRegex (expandHome account.directory)}(/|$)"} $repository
          CODEX_HOME=${accountHome name} command codex $argv
          return
      end
    '';
  in {
    options.dendrix.codex.accounts = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule {
        options.directory = lib.mkOption {
          type = lib.types.str;
          description = "Directory tree (absolute or ~/-relative) whose codex sessions use this account";
        };
      });
      default = {};
      description = "Codex accounts besides the personal one, keyed by name. Values are set in the secrets flake; an empty default keeps CI evaluable.";
    };

    config = lib.mkIf (accounts != {}) {
      assertions =
        lib.mapAttrsToList (name: account: {
          assertion = lib.hasPrefix "/" account.directory || lib.hasPrefix "~/" account.directory;
          message = "dendrix.codex.accounts.${name}.directory must be absolute or start with ~/, got '${account.directory}'";
        })
        accounts;

      home.persistence."/persist" = lib.mkIf osConfig.dendrix.isImpermanent {
        directories = map accountDir (lib.attrNames accounts);
      };

      home.file = lib.mkMerge (map sharedStateLinks (lib.attrNames accounts));

      programs.fish.functions.codex = {
        wraps = "codex";
        body = codexFunction;
      };
    };
  };
}
