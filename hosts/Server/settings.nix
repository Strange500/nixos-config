{lib, ...}: {
  config = {
    qgroget = {
      server = {
        autolith.enable = true;
        domain = "qgroget.com";
        test.enable = false;
        calibre-importer.enable = true;
        grimmory.enable = true;
        comin.enable = true;
        nix-cache.enable = true;
      };
      nixos = {
        auto-update = false;
        isDesktop = false;
        theme = "wide";
        desktop = {
          desktopEnvironment = lib.mkForce "none";
          loginManager = lib.mkForce "none";
        };
        remote-access = {
          enable = true;
          tailscale = {
            enable = true;
            autoConnect = false;
          };
          sunshine.enable = false;
        };
        apps = {
          basic = false;

          dev = {
            enable = false;
          };
          media = false;
          crypto = false;
        };
        gaming = false;
      };
    };
  };
}
