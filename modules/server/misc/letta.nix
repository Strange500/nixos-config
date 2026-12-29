{
  inputs,
  lib,
  pkgs,
  ...
}: let
  images = import ../images.nix {inherit pkgs lib;};
  home = "/persist/letta";
  # A Pipe-only update need not change the container mount.
  worker = pkgs.writeText "personnel-research.md" (
    builtins.readFile "${inputs.open-webui-letta-code}/personnel-research.md"
  );
in {
  systemd.tmpfiles.rules = [
    "d ${home} 0700 10001 10001 -"
    "d ${home}/.letta 0700 10001 10001 -"
    "d ${home}/.letta/agents 0700 10001 10001 -"
    "d ${home}/workspace 0700 10001 10001 -"
  ];

  virtualisation.quadlet.containers.letta = {
    autoStart = true;
    containerConfig = {
      name = "letta";
      image = "docker-archive:${images.letta}";
      user = "10001:10001";
      publishPorts = ["127.0.0.1:4500:4500"];
      volumes = [
        "${home}:/data:Z"
        "/persist/letta-keys/token:/run/letta-token:ro,Z"
        "${worker}:/data/.letta/agents/personnel-research.md:ro"
      ];
    };
    serviceConfig = {
      Restart = "always";
      RestartSec = "5s";
    };
    unitConfig = {
      RequiresMountsFor = [home];
      Requires = ["letta-keys.service"];
      After = ["letta-keys.service"];
    };
  };

  qgroget.backups.letta = {
    paths = [home];
    systemdUnits = ["letta.service"];
  };
}
