{
  lib,
  config,
  inputs,
  pkgs,
  secretPaths,
  ...
}: let
  # Voice dictation toggle agent (issue #48). Pure user-space: toggles a
  # background `pw-record`, then transcribes (whisper-cpp) and types the result
  # into the focused window. Because `ydotool type` assumes a US-QWERTY keymap
  # regardless of the real layout, the text is first passed through `azerty-remap`
  # so French AZERTY output is reproduced correctly. No root/sudo at runtime —
  # the ydotool daemon + uinput access are provisioned by modules/system/dictation.nix.
  azertyRemap = pkgs.writeShellApplication {
    name = "azerty-remap";
    runtimeInputs = [ pkgs.python3 ];
    text = ''exec python3 ${./home/scripts/azerty_remap.py} "$@"'';
  };
  dictationAgent = pkgs.writeShellApplication {
    name = "dictation";
    runtimeInputs = with pkgs; [
      whisper-cpp
      pipewire # pw-record
      ydotool
      libnotify # notify-send for user feedback
      coreutils # sed, tr, grep, sleep
      azertyRemap
    ];
    text = builtins.readFile ./home/scripts/dictation.sh;
  };
in {
  imports = [
    ./settings.nix
    ./hosts/setting.nix
    ./modules/desktop/hyprDesktop.nix
    ./modules/apps/desktopsApps.nix
    ./modules/shared
    ./home/modules/traefik-router.nix
    inputs.dms.homeModules.dank-material-shell
  ];

  home = {
    username = "${config.qgroget.user.username}";
    homeDirectory = "/home/${config.qgroget.user.username}";
    sessionVariables = {
      GH_TOKEN = "$(cat ${secretPaths."github_token"})";
    };
    stateVersion = "25.11";
    packages = lib.mkIf (config.qgroget.nixos.isDesktop) (
      [
        pkgs.discord
        pkgs.moonlight-qt
        pkgs.nautilus
        pkgs.dejavu_fonts
        pkgs.nerd-fonts.jetbrains-mono
        # OpenAI Codex CLI, available on all desktop and gaming PCs.
        pkgs.codex
      ]
      ++ lib.optionals config.qgroget.nixos.dictation [dictationAgent]
    );
    file = {
      # Niri keybind for dictation. Always present (empty when disabled) so the
      # `include "dms/dictation.kdl"` in config.kdl never references a missing
      # file; generated (not static) so it can point at the toggle agent's
      # exact nix-store path. Mod+V is already the clipboard manager, so
      # dictation uses Mod+D.
      ".config/niri/dms/dictation.kdl" = {
        text =
          if config.qgroget.nixos.dictation
          then ''
            binds {
              Mod+D hotkey-overlay-title="Dictée vocale" { spawn "${lib.getExe dictationAgent}"; }
            }
          ''
          else "";
      };
      ".config" = {
        source = ./home/.config;
        recursive = true;
      };
      ".local" = {
        source = ./home/.local;
        recursive = true;
      };
      "wallpaper/${config.qgroget.nixos.theme}" = {
        source = ./home/wallpapers/${config.qgroget.nixos.theme};
        recursive = true;
      };
      ".ssh/config".text = "Host *\n          User ${config.qgroget.user.username}\n          IdentityFile '${secretPaths."git/ssh/private"}'\n          ";
    };
  };

  # Issue #64: home-manager sops has been REMOVED. The plaintext secret paths used
  # above (GH_TOKEN session var, .ssh/config IdentityFile) are the SYSTEM sops
  # secrets declared in modules/system/sops.nix (same file secrets/secrets.yaml,
  # paths /run/secrets/<name>), injected via `secretPaths` (extraSpecialArgs). The
  # user never touches the age master key anymore, so it can stay root-only.

  programs.gh = {
    enable = true;
    settings.git_protocol = "ssh";
  };

  programs.home-manager.enable = true;
}
