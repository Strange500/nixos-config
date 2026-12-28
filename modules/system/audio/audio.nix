{
  pkgs,
  lib,
  config,
  ...
}: {
  config = lib.mkIf (config.qgroget.nixos.isDesktop) {
    security.rtkit.enable = true;
    # Use pw-jack for JACK clients without changing LD_LIBRARY_PATH globally.
    environment.systemPackages = [config.services.pipewire.package.jack];
    services.pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
    };

    systemd.user.services.mpris-proxy = {
      # allow heaset button to control
      description = "Mpris proxy";
      after = ["network.target" "sound.target"];
      wantedBy = ["default.target"];
      serviceConfig.ExecStart = "${pkgs.bluez}/bin/mpris-proxy";
    };

    # audio
    services.pulseaudio.enable = false;
  };
}
