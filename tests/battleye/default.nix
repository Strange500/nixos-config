# Focused evaluation against the flake's locked nixpkgs, without host overlays.
let
  flake = builtins.getFlake (toString ../..);
  evaluate = gaming: enabled: let
    system = import (flake.inputs.nixpkgs + "/nixos/lib/eval-config.nix") {
      system = "x86_64-linux";
      modules = [
        ../../modules/options/qgroget.nix
        ../../modules/game/battleye.nix
        ({
          pkgs,
          lib,
          ...
        }: {
          qgroget.nixos = {
            inherit gaming;
            battleye.enable = enabled;
          };
          # Keep this focused build small; Steam execution is covered by the shell tests.
          programs.steam.package = lib.makeOverridable (_: pkgs.hello) {};
          system.stateVersion = "25.11";
        })
      ];
    };
    cfg = system.config;
  in {
    hosts = cfg.networking.hosts."0.0.0.0" or [];
    packages = builtins.filter (p: (p.name or "") == "qgroget-battleye") cfg.environment.systemPackages;
    defaultEnable = system.options.qgroget.nixos.battleye.enable.default;
    runtimePath = cfg.qgroget.nixos.battleye.runtimePath;
  };
  enabled = evaluate true true;
  disabled = evaluate true false;
  nongaming = evaluate false true;
in
  assert enabled.hosts == ["paradise-s1.battleye.com" "test-s1.battleye.com" "paradiseenhanced-s1.battleye.com"];
  assert builtins.length enabled.packages == 1;
  assert enabled.defaultEnable == false;
  assert enabled.runtimePath == "/SteamLibrary/steamapps/common/Proton BattlEye Runtime";
  assert disabled.hosts == [] && disabled.packages == [];
  assert nongaming.hosts == [] && nongaming.packages == [];
    builtins.head enabled.packages
