{lib, ...}: {
  config = {
    # Reuse signed CI builds, including Autolith's custom SBCL runtime.
    nix.settings = {
      substituters = ["https://strange500.cachix.org"];
      trusted-public-keys = [
        "strange500.cachix.org-1:+SKOjD2jz0xYZENELY8/bPSENmKy6SeHiFnwV0dLp0I="
      ];
    };

    qgroget = {
      server = {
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
