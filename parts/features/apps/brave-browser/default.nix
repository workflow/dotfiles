{inputs, ...}: {
  flake.modules.homeManager.brave-browser-profiles = {lib, ...}: {
    options.dendrix.brave.profiles = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule ({name, ...}: {
        options = {
          directory = lib.mkOption {
            type = lib.types.str;
            description = "Brave's --profile-directory, e.g. Default or Profile 1";
          };
          label = lib.mkOption {
            type = lib.types.str;
            default = lib.toSentenceCase name;
            description = "Name shown in the link picker's new-window menu and the keybind overlay";
          };
          key = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            description = "niri keybind opening a new window of this profile";
          };
        };
      }));
      default = {};
      description = "Brave profiles the link picker offers new windows for (in name order), keyed by name. Empty offers a plain new window. Values are set in the secrets flake.";
    };
  };

  flake.modules.homeManager.brave-browser = {
    config,
    lib,
    pkgs,
    osConfig,
    ...
  }: let
    isNvidia = osConfig.dendrix.hasNvidia;
    # TODO: back to pkgs.brave once nixos-26.05 includes cc58803 (see flake.nix)
    pinnedBrave =
      (import inputs.nixpkgs-brave {
        inherit (pkgs.stdenv.hostPlatform) system;
        config.allowUnfree = true;
      }).brave;
    # Disable VA-API video acceleration on Nvidia — causes jitter and tab crashes in Chromium
    # due to cross-GPU decode (Nvidia NVDEC) vs render (Intel iGPU) mismatch with PRIME offload.
    # Chromium 146+ enables hardware decode by default, so we also need --disable-accelerated-video-decode.
    brave =
      if isNvidia
      then
        pinnedBrave.override {
          enableVideoAcceleration = false;
          commandLineArgs = "--enable-features=${pipeWireCameraFeature}";
        }
      else lib.pipe pinnedBrave ([withPipeWireCamera] ++ lib.optional osConfig.dendrix.hasAmd withoutHardwareEncoder);
    # Chromium's direct V4L2 path skips devices that also advertise output caps,
    # which hides the exclusive_caps=0 OBS Cam (see video.nix); PipeWire lists it.
    pipeWireCameraFeature = "WebRtcPipeWireCamera";
    # Chromium honours only the last --enable-features, so splice into the wrapper's list.
    withPipeWireCamera = replaceInWrapper "--enable-features=" "--enable-features=${pipeWireCameraFeature},";
    # VA-API encode during Teams calls hangs VCN on the RX 7900; the failed ring reset escalates to a
    # full GPU reset, which niri cannot survive, so the whole session dies. Decode stays accelerated.
    withoutHardwareEncoder = replaceInWrapper ",AcceleratedVideoEncoder" "";
    replaceInWrapper = from: to: pkg:
      pkg.overrideAttrs (old: let
        preFixup = builtins.replaceStrings [from] [to] old.preFixup;
      in
        assert preFixup != old.preFixup; {inherit preFixup;});

    braveLauncher = pkgs.writeShellApplication {
      name = "brave-launch";
      runtimeInputs = [brave];
      text = ''exec brave --password-store=seahorse ${lib.optionalString isNvidia "--disable-accelerated-video-decode"} "$@"'';
    };

    profiles = config.dendrix.brave.profiles;

    linkPicker = pkgs.callPackage ./_brave-link-picker.nix {
      inherit braveLauncher;
      niri = osConfig.programs.niri.package;
      profiles = lib.mapAttrsToList (_: profile: {inherit (profile) label directory;}) profiles;
    };
    linkPickerBin = "${linkPicker}/bin/brave-link-picker";

    profileKeybinds = lib.mapAttrs' (_: profile:
      lib.nameValuePair profile.key {
        action = config.lib.niri.actions.spawn "brave-launch" "--profile-directory=${profile.directory}";
        hotkey-overlay.title = "Brave (${profile.label})";
      }) (lib.filterAttrs (_: profile: profile.key != null) profiles);
  in {
    home.persistence."/persist" = lib.mkIf osConfig.dendrix.isImpermanent {
      directories = [
        ".config/BraveSoftware"
        ".cache/BraveSoftware"
      ];
    };

    home.packages = [
      brave
      braveLauncher
    ];

    home.sessionVariables = {
      BROWSER = linkPickerBin;
      DEFAULT_BROWSER = linkPickerBin;
    };

    programs.niri.settings.binds = profileKeybinds;

    xdg.desktopEntries = {
      brave-browser = {
        exec = "${linkPickerBin} %U";
        name = "Brave Browser";
        comment = "Access the Internet";
        genericName = "Web Browser";
        categories = ["Network" "WebBrowser"];
        icon = "brave-browser";
        mimeType = ["application/pdf" "application/rdf+xml" "application/rss+xml" "application/xhtml+xml" "application/xhtml_xml" "application/xml" "image/gif" "image/jpeg" "image/png" "image/webp" "text/html" "text/xml" "x-scheme-handler/http" "x-scheme-handler/https" "x-scheme-handler/ipfs" "x-scheme-handler/ipns"];
        startupNotify = true;
        terminal = false;
        type = "Application";
      };
    };
  };

  perSystem = {pkgs, ...}: {
    checks.brave-link-picker = import ./_brave-link-picker-test.nix {inherit pkgs;};
  };
}
