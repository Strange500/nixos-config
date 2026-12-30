{lib, pkgs, ...}: let
  engines = ["duckduckgo" "brave" "bing" "yahoo"];
in {
  services.searx = {
    enable = true;
    openFirewall = false;
    settings = {
      use_default_settings = lib.mkForce {engines.keep_only = engines;};
      engines = map (name: {inherit name; disabled = false;}) engines;
      general.enable_metrics = false;
      server = {
        bind_address = "127.0.0.1";
        port = 8877;
        secret_key = "$PERSONNEL_SEARCH_SECRET";
        image_proxy = false;
      };
      search.formats = ["html" "json"];
    };
  };

  # searx-init renders settings with envsubst in its private run directory.
  systemd.services.searx-init.script = lib.mkBefore ''
    PERSONNEL_SEARCH_SECRET="$(${pkgs.openssl}/bin/openssl rand -hex 32)"
    export PERSONNEL_SEARCH_SECRET
  '';

  # The built-in HTTP server and upstream errors can log search terms.
  systemd.services.searx.serviceConfig = {
    StandardOutput = "null";
    StandardError = "null";
  };
}
