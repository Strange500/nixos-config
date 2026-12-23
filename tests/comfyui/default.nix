{
  pkgs,
  serverConfig,
}: let
  inherit (pkgs) lib;
  cfg = serverConfig.services.comfyui;
  unit = serverConfig.systemd.services.comfyui;
  service = serverConfig.qgroget.services.comfyui;
  router = serverConfig.qgroget.services.proxy.traefikDynamicConfig.http.routers.comfyui;
  rules = serverConfig.services.authelia.instances.qgroget.settings.access_control.rules;
in
  assert cfg.enable && cfg.listen == ["127.0.0.1"] && cfg.port == 8188;
  assert lib.elem "--cpu" cfg.extraArgs && unit.serviceConfig.MemoryMax == "4G";
  assert service.url == "http://127.0.0.1:8188" && service.type == "public";
  assert router.rule == "Host(`comfy.${serverConfig.qgroget.server.domain}`)";
  assert lib.elem "SSO" router.middlewares;
  assert (builtins.head rules)
  == {
    domain = "comfy.${serverConfig.qgroget.server.domain}";
    policy = "two_factor";
    subject = ["group:admin"];
  };
  assert lib.any (entry: (entry.directory or null) == "/var/lib/comfyui" && entry.user == "comfyui" && entry.mode == "0700") service.persistedData;
  assert !(lib.elem 8188 serverConfig.networking.firewall.allowedTCPPorts);
  assert lib.hasInfix "--dport 8188 -m owner ! --uid-owner traefik -m owner ! --uid-owner autolith -j REJECT" serverConfig.networking.firewall.extraCommands;
  assert lib.hasInfix "iptables -D OUTPUT -p tcp -d 127.0.0.1 --dport 8188 -m owner ! --uid-owner traefik -j REJECT" serverConfig.networking.firewall.extraCommands;
  assert lib.hasInfix "--dport 8188 -m owner ! --uid-owner traefik -m owner ! --uid-owner autolith -j REJECT" serverConfig.networking.firewall.extraStopCommands;
  assert lib.elem "firewall.service" unit.requires && lib.elem "firewall.service" unit.after && lib.elem "firewall.service" unit.partOf;
  assert lib.elem "/var/lib/comfyui" unit.serviceConfig.RequiresMountsFor;
    pkgs.runCommand "comfyui-config-test" {} "touch $out"
