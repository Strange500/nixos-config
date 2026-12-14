{config, ...}: {
  qgroget.services = {
    adguardhome = {
      subdomain = "adguardhome";
      url = "http://127.0.0.1:3000";
      journalctl = true;
      unitName = "adguardhome.service";
    };
  };

  networking.firewall.allowedTCPPorts = [53];
  networking.firewall.allowedUDPPorts = [53];

  services.adguardhome = {
    enable = true;
    mutableSettings = false;
    settings = {
      dns = {
        bootstrap_dns = [
          "8.8.8.8"
          "8.8.4.4"
        ];
        bind_hosts = [
          "127.0.0.1"
          "::1"
          "${config.qgroget.server.network.ip}"
        ];
        upstream_dns = [
          "127.0.0.1:5335"
        ];
      };
      filtering = {
        protection_enabled = true;
        filtering_enabled = true;
        parental_enabled = false;
        safe_search = {
          enabled = false;
        };
        rewrites = [
          # {
          #   domain = "*.${config.qgroget.server.domain}";
          #   answer = "${config.qgroget.server.network.ip}";
          # }
        ];
      };
      # to not have to manually create {enabled = true; url = "";} for every filter
      filters =
        map (url: {
          enabled = true;
          url = url;
        }) [
          "https://adguardteam.github.io/HostlistsRegistry/assets/filter_9.txt" # The Big List of Hacked Malware Web Sites
          "https://adguardteam.github.io/HostlistsRegistry/assets/filter_11.txt" # malicious url blocklist
          "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/tif.txt"
          "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/pro.plus.txt"
        ];
    };
  };

  services.unbound = {
    enable = true;
    settings = {
      server = {
        interface = ["127.0.0.1" "::1"];
        port = 5335;
        access-control = ["127.0.0.1 allow" "::1 allow"];
        harden-glue = true;
        harden-dnssec-stripped = true;
        use-caps-for-id = false;
        prefetch = true;
        edns-buffer-size = 1232;

        hide-identity = true;
        hide-version = true;
      };
      forward-zone = [
        {
          name = ".";
          forward-addr = [
            "1.1.1.1#cloudflare-dns.com"
            "1.0.0.1#cloudflare-dns.com"
          ];
          forward-tls-upstream = true;
        }
      ];
    };
  };
}
