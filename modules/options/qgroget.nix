{
  lib,
  pkgs,
  config,
  ...
}: {
  config = {
    qgroget = {
      secretAgeKeyPath = "/persist/var/lib/sops/age/keys.txt";
      user.username = "strange";
      nixos = {
        desktop = {
          desktopEnvironment = "niri";
          loginManager = "dms";
          theme = "atelier-cave";
        };
      };
    };

    assertions = [
      {
        assertion =
          config.qgroget.nixos.desktop.desktopEnvironment
          == "hyprland"
          || config.qgroget.nixos.desktop.desktopEnvironment == "kde"
          || config.qgroget.nixos.desktop.desktopEnvironment == "gnome"
          || config.qgroget.nixos.desktop.desktopEnvironment == "niri"
          || config.qgroget.nixos.desktop.desktopEnvironment == "none";
        message = "Only Hyprland, KDE, GNOME or niri are supported as desktop environments.";
      }
      {
        assertion =
          config.qgroget.nixos.desktop.loginManager
          == "gdm"
          || config.qgroget.nixos.desktop.loginManager == "ly"
          || config.qgroget.nixos.desktop.loginManager == "dms"
          || config.qgroget.nixos.desktop.loginManager == "none";
        message = "Only gdm, ly and dms are supported as login managers.";
      }
    ];
  };

  options = {
    qgroget = {
      secretAgeKeyPath = lib.mkOption {
        type = lib.types.str;
        default = "/persist/var/lib/sops/age/keys.txt";
        description = "Path to the age key file for sops.";
      };
      user.username = lib.mkOption {
        type = lib.types.str;
        default = "strange";
        description = "The username for the qgroget user.";
      };
      backup.network = {
        ip = lib.mkOption {
          type = lib.types.str;
          default = "192.168.0.119";
          description = "The IP address of the backup server.";
        };
      };
      server = {
        network.ip = lib.mkOption {
          type = lib.types.str;
          default = "192.168.0.28";
          description = "The IP address of the qgroget server.";
        };
        domain = lib.mkOption {
          type = lib.types.str;
          default = "qgroget.com";
          description = "The domain for the qgroget server.";
        };
        test.enable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable test configurations for the qgroget server.";
        };
        containerDir = lib.mkOption {
          type = lib.types.str;
          default = "/etc/containersConfig";
          description = "Directory for container configurations.";
        };
        calibre-importer = {
          enable = lib.mkEnableOption "Headless Calibre UI";
          sourceDir = lib.mkOption {
            type = lib.types.str;
            default = "/mnt/data/media/torrents/ebook";
            description = "Directory where torrented ebooks are placed.";
          };
          libraryDir = lib.mkOption {
            type = lib.types.str;
            default = "/mnt/data/media/media/books";
            description = "Directory for the organized Calibre library.";
          };

          user = lib.mkOption {
            type = lib.types.str;
            default = "calibre-importer";
            description = "User to run the import script as.";
          };
          group = lib.mkOption {
            type = lib.types.str;
            default = "media";
            description = "Group to run the import script as.";
          };
        };
        grimmory = {
          enable = lib.mkEnableOption "Grimmory eBook and Manga Organizer/Reader";
        };
        comin = {
          enable = lib.mkEnableOption "comin GitOps deployment for the Server host";
        };
        nix-cache = {
          enable = lib.mkEnableOption "Self-hosted harmonia Nix binary cache (serves the Server's /nix/store over the tailnet)";
        };
      };
      nix-cache = {
        enable = lib.mkEnableOption "Pull Nix binaries from the self-hosted qgroget cache (Server harmonia instance)";
        host = lib.mkOption {
          type = lib.types.str;
          default = "server";
          description = "Hostname (Tailscale MagicDNS name) or IP of the binary cache server.";
        };
        port = lib.mkOption {
          type = lib.types.port;
          default = 5000;
          description = "Port of the binary cache server.";
        };
      };
      nixos = {
        auto-update = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Enable automatic updates for NixOS.";
        };
        comin = {
          enable = lib.mkEnableOption "comin GitOps auto-deploy (pulls the flake from git and runs nixos-rebuild switch)";
        };
        isDesktop = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Enable basic apps (terminal, browser, file manager, etc.).";
        };
        apps = {
          school = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Enable school-related apps.";
          };
          basic = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Enable basic apps (terminal, browser, file manager, etc.).";
          };

          dev = {
            enable = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = "Enable development apps.";
            };
            vbox.enable = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = "Enable VirtualBox support.";
            };
            opencodeHermes = {
              enable = lib.mkEnableOption "experimental OpenCode chat through the remote Hermes API";
              package = lib.mkOption {
                type = lib.types.package;
                default = pkgs.callPackage ../apps/opencode-hermes-package.nix {};
                defaultText = lib.literalExpression "pkgs.callPackage ../apps/opencode-hermes-package.nix {}";
                description = "OpenCode CLI; default pins tested 1.19.5 (x86_64-linux). Other versions/platforms require explicit validation.";
              };
              baseUrl = lib.mkOption {
                type = lib.types.str;
                default = "http://127.0.0.1:8642/v1";
                description = "Hermes API URL ending in /v1. HTTPS or loopback HTTP only; validated at launch. No credentials here.";
              };
              modelId = lib.mkOption {
                type = lib.types.str;
                default = "hermes-agent";
                description = "Remote Hermes model/profile ID; overridable at runtime with HERMES_MODEL_ID.";
              };
            };
            acp = lib.mkOption {
              type = lib.types.submodule {
                options = {
                  enable = lib.mkOption {
                    type = lib.types.bool;
                    default = true;
                    description = "Enable the VS Code ACP Client for Hermes Agent.";
                  };
                  sshHost = lib.mkOption {
                    type = lib.types.str;
                    default = "hermes.qgroget.com";
                    description = ''
                      SSH target (host or user@host) used by the ACP Client in
                      VS Code to reach the machine running the Hermes container.
                      The ACP Agent runs remotely via: ssh <host> podman exec -i
                      hermes hermes acp
                    '';
                  };
                };
              };
              default = {};
              description = "VS Code <-> Hermes Agent connection over the ACP protocol (stdio over SSH).";
            };
            rust = {
              enable = lib.mkOption {
                type = lib.types.bool;
                default = true;
                description = ''
                  Enable the Rust toolchain extras (rust-analyzer, lldb) and the
                  ready-to-use VS Code Rust setup (rust-analyzer, CodeLLDB,
                  TOML support, cargo tasks).
                '';
              };
            };
          };
          media = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Enable media apps.";
          };
          crypto = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Enable crypto apps.";
          };
        };
        theme = lib.mkOption {
          type = lib.types.str;
          default = "default";
          description = "Name of the desktop theme to use.";
        };
        desktop = {
          desktopEnvironment = lib.mkOption {
            type = lib.types.str;
            default = "niri";
            description = "The desktop environment to use.";
          };
          loginManager = lib.mkOption {
            type = lib.types.str;
            default = "gdm";
            description = "The login manager to use.";
          };
          monitors = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [", preferred, auto, 1"];
            description = "List of monitor configurations. (only for Hyprland)";
          };
          theme = lib.mkOption {
            type = lib.types.str;
            default = "atelier-cave";
            description = "The base16 theme to use";
          };
          background = lib.mkOption {
            type = lib.types.path;
            default = ../desktop/stylix/wallpaper/gemini-wallpaper.png;
            description = "Path to the wallpaper";
          };
        };
        gaming = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Enable gaming apps and configurations.";
        };
        battleye = {
          enable = lib.mkEnableOption "the opt-in BattlEye launcher and endpoint blocking";
          runtimePath = lib.mkOption {
            type = lib.types.strMatching "/.+";
            default = "/SteamLibrary/steamapps/common/Proton BattlEye Runtime";
            description = "Absolute path to the Steam-managed Proton BattlEye Runtime directory.";
          };
        };
        dictation = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable universal voice dictation (toggle agent + ydotool keyboard emulation).";
        };
        remote-access = {
          enable = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Enable remote access configurations.";
          };
          tailscale.enable = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Enable Tailscale for remote access.";
          };
          tailscale.autoConnect = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Enable automatic connection to Tailscale on network changes.";
          };
          sunshine.enable = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Enable Sunshine for game streaming.";
          };
        };
        settings = {
          confDirectory = lib.mkOption {
            type = lib.types.str;
            default = "/home/strange/nixos";
            description = "Path to the NixOS configuration directory.";
          };
          bluetooth.enable = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Enable Bluetooth support.";
          };
        };
      };
    };
  };
}
