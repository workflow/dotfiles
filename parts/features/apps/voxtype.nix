{inputs, ...}: {
  # Dictation: speech to text at the cursor. Only the program and its
  # host-independent settings live here; nixos-secrets enables it and points it
  # at a transcription backend and a post-process (Cleanup) command.
  flake.modules.homeManager.voxtype = {
    osConfig,
    config,
    lib,
    pkgs,
    ...
  }: {
    imports = [inputs.voxtype.homeManagerModules.default];

    home.persistence."/persist" = lib.mkIf (osConfig.dendrix.isImpermanent && config.programs.voxtype.enable) {
      directories = [
        # failed-audio/ and undelivered/: dictations that could be retried or recovered
        ".local/state/voxtype"
      ];
    };

    programs.voxtype = {
      package = inputs.voxtype.packages.${pkgs.stdenv.hostPlatform.system}.default;
      service.enable = true;
      settings = {
        # Dictate in English or German; the backend detects which
        whisper.language = "auto";
        # Cleanup does this post-process, and with these on the raw profile
        # would no longer type the literal transcript
        text = {
          filter_filler_words = false;
          repair_sentence_breaks = false;
          format_numbers = false;
        };
        profiles.raw.post_process_command = "cat";
        # The package ships no OSD frontend; the waybar tray icon shows the
        # recording state instead
        osd.enabled = false;
      };
    };
  };
}
