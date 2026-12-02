{lib, ...}: {
  config = {
    qgroget.nixos = {
      desktop = {
        monitors = [
          "HDMI-A-1, 1920x1080, 0x0, 1"
          "DP-2, 2560x1440@144, 1920x0, 1"
        ];
      };
      auto-update = false;
      comin.enable = true;
      remote-access = {
        enable = true;
        tailscale.enable = false;
        sunshine.enable = true;
      };
      apps = {
        dev = {
          enable = false;
        };
        media = true;
        crypto = false;
      };
      gaming = true;
      battleye.enable = true;
      desktop.loginManager = lib.mkForce "none";
      desktop.desktopEnvironment = lib.mkForce "gnome";
      settings.bluetooth.enable = false;
    };
  };
}
