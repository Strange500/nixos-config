{
  config,
  lib,
  ...
}: {
  services.comfyui = {
    enable = true;
    listen = ["127.0.0.1"];
    extraArgs = ["--cpu"];
  };

  # Bound CPU inference and allow only Traefik and Autolith to reach the backend.
  systemd.services.comfyui = {
    requires = ["firewall.service"];
    after = ["firewall.service"];
    partOf = ["firewall.service"];
    serviceConfig.MemoryMax = "4G";
    serviceConfig.RequiresMountsFor = ["/var/lib/comfyui"];
  };
  networking.firewall.extraCommands = ''
    iptables -I OUTPUT 1 -p tcp -d 127.0.0.1 --dport 8188 -m owner ! --uid-owner traefik -m owner ! --uid-owner autolith -j REJECT --reject-with tcp-reset
    # Remove the previous guard after inserting its replacement, including on firewall reload.
    iptables -D OUTPUT -p tcp -d 127.0.0.1 --dport 8188 -m owner ! --uid-owner traefik -j REJECT --reject-with tcp-reset 2>/dev/null || true
  '';
  networking.firewall.extraStopCommands = ''
    iptables -D OUTPUT -p tcp -d 127.0.0.1 --dport 8188 -m owner ! --uid-owner traefik -m owner ! --uid-owner autolith -j REJECT --reject-with tcp-reset 2>/dev/null || true
  '';
  assertions = [
    {
      assertion = config.networking.firewall.enable && !config.networking.nftables.enable;
      message = "ComfyUI requires the iptables firewall to restrict local access.";
    }
    {
      assertion = config.services.comfyui.listen == ["127.0.0.1"] && config.services.comfyui.port == 8188 && !(lib.elem 8188 config.networking.firewall.allowedTCPPorts);
      message = "ComfyUI's firewall guard requires a loopback-only backend on port 8188.";
    }
  ];

  qgroget.services.comfyui = {
    subdomain = "comfy";
    url = "http://127.0.0.1:8188";
    type = "public";
    middlewares = ["SSO"];
    persistedData = [
      {
        directory = "/var/lib/comfyui";
        user = "comfyui";
        group = "comfyui";
        mode = "0700";
      }
    ];
    journalctl = true;
    unitName = "comfyui.service";
  };

  services.authelia.instances.qgroget.settings.access_control.rules = lib.mkBefore [
    {
      domain = "comfy.${config.qgroget.server.domain}";
      policy = "two_factor";
      subject = ["group:admin"];
    }
  ];
}
