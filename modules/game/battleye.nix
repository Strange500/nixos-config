{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.qgroget.nixos.battleye;
  launcher = pkgs.writeShellApplication {
    name = "qgroget-battleye";
    runtimeInputs = [config.programs.steam.package];
    text = ''
      export PROTON_BATTLEYE_RUNTIME=${lib.escapeShellArg cfg.runtimePath}
      ${builtins.readFile ./battleye-launch.sh}
    '';
  };
in {
  config = lib.mkIf (config.qgroget.nixos.gaming && cfg.enable) {
    environment.systemPackages = [launcher];
    networking.hosts."0.0.0.0" = [
      "paradise-s1.battleye.com"
      "test-s1.battleye.com"
      "paradiseenhanced-s1.battleye.com"
    ];
  };
}
