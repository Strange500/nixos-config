{
  description = "Nixos config flake";

  inputs = {
    autolith.url = "github:lambda-symbolics/autolith";
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    open-webui-letta-code = {
      url = "github:Strange500/open-webui-letta-code";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    stylix = {
      url = "github:danth/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    hyprland = {
      url = "github:hyprwm/Hyprland";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    hyprpanel = {
      url = "github:jas-singhfsu/hyprpanel";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    rose-pine-hyprcursor = {
      url = "github:ndom91/rose-pine-hyprcursor";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.hyprlang.follows = "hyprland/hyprlang";
    };
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nur = {
      url = "github:nix-community/NUR?";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    impermanence = {
      url = "github:nix-community/impermanence?rev=fa627f4c8b8e92f58f58a73d99ee4e1304e64eb2";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixos-hardware = {
      url = "github:NixOS/nixos-hardware";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    declarative-jellyfin = {
      url = "github:Sveske-Juice/declarative-jellyfin";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    jovian-nixos.url = "github:Jovian-Experiments/Jovian-NixOS";
    jovian-nixos.inputs.nixpkgs.follows = "nixpkgs";
    chaotic.url = "github:chaotic-cx/nyx/nyxpkgs-unstable";
    chaotic.inputs.nixpkgs.follows = "nixpkgs";

    quadlet-nix.url = "github:SEIAROTg/quadlet-nix";

    hermes-webui = {
      url = "github:nesquena/hermes-webui/40e09c086bef47dc91229c82ff456a9645b50c7a";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    portfolio = {
      url = "github:strange500/nextPortfolio";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Private preview instance (test-portfolio.qgroget.com, mTLS) served
    # rootless under the `hermes` user. Exact reviewed PR #41 revision;
    # the production portfolio input stays unchanged.
    portfolio-test = {
      url = "github:strange500/nextPortfolio/2e91f99c4be4a87c72e926cfcea92f34e507d177";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    dms = {
      url = "github:AvengeMedia/DankMaterialShell/stable";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nvf = {
      url = "github:NotAShelf/nvf";
      # You can override the input nixpkgs to follow your system's
      # instance of nixpkgs. This is safe to do as nvf does not depend
      # on a binary cache.
      inputs.nixpkgs.follows = "nixpkgs";
      # Optionally, you can also override individual plugins
      # for example:
      #inputs.obsidian-nvim.follows = "obsidian-nvim"; # <- this will use the obsidian-nvim from your inputs
    };

    game-installer = {
      url = "github:strange500/game-installer";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    celler = {
      url = "github:blitz/celler";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    comin = {
      url = "github:nlewo/comin/v0.14.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # devenv 2.4 bundles Nix 2.35, which still requires libgit2 1.x.
    devenv-nixpkgs.url = "github:NixOS/nixpkgs/1e69be93f90631933f1b6cb823bc985c152d2575";
    scrutiny-nixpkgs.url = "github:Samasaur1/nixpkgs/3d83e50bd8f1336dfc55c627fdf52f96512ef8f6";
  };

  outputs = {
    nixpkgs,
    declarative-jellyfin,
    home-manager,
    stylix,
    disko,
    sops-nix,
    nur,
    chaotic,
    impermanence,
    quadlet-nix,
    portfolio,
    portfolio-test,
    jovian-nixos,
    rust-overlay,
    nvf,
    game-installer,
    celler,
    comin,
    scrutiny-nixpkgs,
    ...
  } @ inputs: let
    system = "x86_64-linux";

    # Common modules used by most hosts
    commonModules = [
      game-installer.nixosModules.default
      home-manager.nixosModules.default
      stylix.nixosModules.stylix
      disko.nixosModules.disko
      sops-nix.nixosModules.sops
      chaotic.nixosModules.default
      inputs.nur.modules.nixos.default
      comin.nixosModules.comin
      ./modules/iopq-modules/xraya.nix
      ({pkgs, ...}: {
        # Add nvf neovim to all systems
        environment.systemPackages = [
          (inputs.nvf.lib.neovimConfiguration {
            inherit pkgs;
            modules = [
              ./modules/apps/nvf
            ];
          }).neovim
        ];
      })
    ];

    # Desktop-specific modules
    desktopModules = [
      impermanence.nixosModules.impermanence
      ({pkgs, ...}: {
        nixpkgs.overlays = [
          rust-overlay.overlays.default
          (final: prev: {
            my-rust = prev.rust-bin.stable.latest.default.override {
              extensions = ["rust-src"];
              targets = ["wasm32-unknown-unknown"];
            };
          })
        ];
        environment.systemPackages = [pkgs.my-rust];
      })
      protontricksTestSkip
      khalManOutputFix
    ];

    # Server-specific modules
    serverModules = [
      impermanence.nixosModules.impermanence
      declarative-jellyfin.nixosModules.default
      quadlet-nix.nixosModules.quadlet
      celler.nixosModules.cellerd
      # {
      #   nixpkgs.overlays = [
      #     (final: prev: {
      #       jellyfin =
      #         (import (builtins.fetchTarball {
      #           url = "https://github.com/NixOS/nixpkgs/archive/nixos-25.05.tar.gz";
      #           sha256 = "sha256:0bz1qwd1fw9v4hmxi6h2qfgvxpv4kwdiz7xd9p7j1msr0b8d54h3";
      #         }) {inherit system;}).jellyfin;
      #     })
      #   ];
      # }
    ];

    # Gaming-specific modules (for Steam Deck-like devices)
    gamingModules = [
      jovian-nixos.nixosModules.default
      protontricksTestSkip
      websockifyJwcryptoTestSkip
      # nixpkgs' rpcs3 lags upstream (0.0.42-unstable vs 0.0.43 release) — bump to the latest tag
      {
        nixpkgs.overlays = [
          (final: prev: {
            rpcs3 = prev.rpcs3.overrideAttrs (old: {
              version = "0.0.43";
              src = final.fetchFromGitHub {
                owner = "RPCS3";
                repo = "rpcs3";
                rev = "v0.0.43";
                postCheckout = ''
                  cd $out/3rdparty
                  git submodule update --init \
                    fusion/fusion asmjit/asmjit yaml-cpp/yaml-cpp SoundTouch/soundtouch stblib/stb \
                    feralinteractive/feralinteractive wolfssl/wolfssl
                '';
                hash = "sha256-lJE4NeIXsGA7Fb/7dL0FpDLohP21tVIWTtTpCvEFuKA=";
              };
            });
          })
        ];
      }
    ];

    # Work around upstream protontricks 1.15.0: `test_get_runtime_library_paths`
    # calls `@steamRun@ /sbin/ldconfig -XNv` (via nixpkgs' steam-run.patch),
    # which can't bring up the Steam runtime inside the nix sandbox, so the test
    # always fails and blocks every host that pulls protontricks.
    protontricksTestSkip = {
      nixpkgs.overlays = [
        (final: prev: {
          protontricks = prev.protontricks.overrideAttrs (old: {
            disabledTests = (old.disabledTests or []) ++ ["test_get_runtime_library_paths"];
          });
        })
      ];
    };

    # Work around upstream khal 0.14.1: nixpkgs declares a `man` output but
    # khal's docs no longer produce man pages, so the builder aborts with
    # "failed to produce output path for output 'man'" and every desktop
    # home-manager closure fails. Keep `out`+`doc`, drop the `man` output.
    khalManOutputFix = {
      nixpkgs.overlays = [
        (final: prev: {
          khal = prev.khal.overridePythonAttrs (old: {
            outputs = [
              "out"
              "doc"
            ];
            sphinxBuilders = ["html"];
          });
        })
      ];
    };

    # Work around upstream websockify 0.13.0 tests: two JWS cases assume a
    # 72-bit `secret` while jwcrypto now enforces the JWK key length (256
    # bits), so they always fail and block Cube's game-installer closure
    # (via noVNC). The patch also has to reach `python3.pkgs`, which noVNC
    # uses for its `replaceVars` on the websockify path — overriding
    # `python3Packages` alone leaves noVNC pointing at the unfixed set.
    websockifyJwcryptoTestSkip = {
      nixpkgs.overlays = [
        (final: prev: {
          python3Packages = prev.python3Packages.overrideScope (
            _pfinal: pprev: {
              websockify = pprev.websockify.overridePythonAttrs (old: {
                disabledTests =
                  (old.disabledTests or [])
                  ++ [
                    "test_symmetric_jws_token_plugin"
                    "test_symmetric_jws_token_plugin_with_illigal_key_exception"
                  ];
              });
            }
          );
          # Rebuild the interpreter reference from the overridden set so
          # `python3.pkgs` is the patched scope (same interpreter drv).
          python3 = final.python3Packages.python;
        })
      ];
    };

    # Helper function to create a NixOS system configuration
    mkSystem = hostname: extraModules:
      nixpkgs.lib.nixosSystem {
        specialArgs = {
          inherit inputs;
          hostname = hostname;
        };
        inherit system;
        modules =
          [
            ./hosts/${hostname}/configuration.nix
          ]
          ++ commonModules
          ++ extraModules;
      };
  in {
    checks.${system} = let
      pkgs = nixpkgs.legacyPackages.${system};
    in {
      sopsActivationTest = import ./tests/sops-activation {
        inherit pkgs nixpkgs sops-nix;
      };
      autolithTest = import ./tests/autolith {
        inherit pkgs inputs;
        server = inputs.self.nixosConfigurations.Server;
      };
      lettaTest = import ./tests/letta {
        inherit inputs system;
        serverConfig = inputs.self.nixosConfigurations.Server.config;
      };
      personnelDevTest = import ./tests/personnel-dev {inherit pkgs;};
      comfyuiTest = import ./tests/comfyui {
        inherit pkgs;
        serverConfig = inputs.self.nixosConfigurations.Server.config;
      };
      hermesWebuiTest = import ./tests/hermes-webui {
        inherit pkgs;
        serverConfig = inputs.self.nixosConfigurations.Server.config;
      };
      hermesWebuiFirewallTest = import ./tests/hermes-webui/firewall.nix {
        inherit pkgs;
        serverConfig = inputs.self.nixosConfigurations.Server.config;
      };
      cubeManagementTest = import ./tests/cube-management {
        inherit pkgs;
        cubeConfig = inputs.self.nixosConfigurations.Cube.config;
      };
      jellyfinTest = import ./tests/jellyfin {
        inherit pkgs;
        inherit declarative-jellyfin;
      };
      jellyseerrTest = import ./tests/jellyseerr {
        inherit pkgs;
      };
      dnsTest = import ./tests/dns {
        inherit pkgs;
      };
      vaultwardenTest = import ./tests/vaultwarden {
        inherit pkgs quadlet-nix;
      };
    };

    packages."x86_64-linux".personnelLab = import ./tests/letta/lab.nix {
      pkgs = nixpkgs.legacyPackages.${system};
      serverConfig = inputs.self.nixosConfigurations.Server.config;
      bridge = inputs.open-webui-letta-code;
    };

    packages."x86_64-linux".default = let
      configuredPkgs = import nixpkgs {
        system = "x86_64-linux";
        config.allowUnfree = true;
      };
    in
      (nvf.lib.neovimConfiguration {
        pkgs = configuredPkgs;
        modules = [];
      }).neovim;

    # Standalone Home Manager config for the `hermes` host user, so the agent
    # can `home-manager switch --flake .#hermes` rootlessly (touches only
    # /home/hermes, never system units or prod).
    homeConfigurations = {
      hermes = home-manager.lib.homeManagerConfiguration {
        pkgs = nixpkgs.legacyPackages.${system};
        extraSpecialArgs = {
          inherit inputs;
        };
        modules = [./home/hermes.nix];
      };

      # Standalone Home Manager config for the `misc` host user, so the rootless
      # portfolio container can be activated via `home-manager switch --flake
      # .#misc` (touches only /home/misc, never system units or prod).
      misc = home-manager.lib.homeManagerConfiguration {
        pkgs = nixpkgs.legacyPackages.${system};
        extraSpecialArgs = {
          inherit inputs;
        };
        modules = [./home/misc.nix];
      };
    };

    nixosConfigurations = {
      # Desktop workstation
      Clovis = mkSystem "Clovis" desktopModules;

      # Server configuration
      Server = mkSystem "Server" serverModules;

      # Gaming device (Steam Deck-like)
      Cube = mkSystem "Cube" gamingModules;

      # Another desktop/workstation
      Septimius = mkSystem "Septimius" desktopModules;

      Clotaire = mkSystem "Clotaire" desktopModules;

      # Installer ISO
      installer = nixpkgs.lib.nixosSystem {
        specialArgs = {
          inherit inputs;
          hostname = "installer";
        };
        inherit system;
        modules = [
          ./hosts/installer/configuration.nix
          ({pkgs, ...}: {
            # use the neovim package from the flake inputs
            environment.systemPackages = [
              (inputs.nvf.lib.neovimConfiguration {
                inherit pkgs;
                modules = [];
              }).neovim
            ];
          })
        ];
      };
    };

    # pi with system in arm
    nixosConfigurations.pi = nixpkgs.lib.nixosSystem {
      system = "aarch64-linux";

      specialArgs = {
        inherit inputs;
        hostname = "pi";
      };

      modules =
        [
          ./hosts/pi/configuration.nix
        ]
        ++ commonModules;
    };
  };
}
