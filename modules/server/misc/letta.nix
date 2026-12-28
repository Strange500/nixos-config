{
  config,
  lib,
  pkgs,
  ...
}: let
  images = import ../images.nix {inherit pkgs lib;};
  home = "/persist/letta";
in {
  systemd.tmpfiles.rules = ["d ${home} 0700 10001 10001 -"];

  virtualisation.quadlet.containers.letta = {
    autoStart = true;
    containerConfig = {
      name = "letta";
      image = "docker-archive:${images.letta}";
      user = "10001:10001";
      publishPorts = ["127.0.0.1:4500:4500"];
      volumes = ["${home}:/data:Z" "/persist/letta-keys/token:/run/letta-token:ro,Z"];
      # Only forward Honcho's OpenRouter key from the host service environment.
      podmanArgs = ["--env=OPENAI_API_KEY"];
    };
    serviceConfig = {
      EnvironmentFile = config.sops.secrets."server/honcho/env".path;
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
