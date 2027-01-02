{
  config,
  lib,
  pkgs,
  ...
}: let
  python = pkgs.python3.withPackages (p: [p.requests p.psycopg]);
  connection = "host=/run/postgresql port=55432 dbname=socialstats";
in {
  imports = [./dashboard];
  # Honcho already publishes 5432 on the host. Peer authentication only.
  services.postgresql = {
    enable = true;
    package = pkgs.postgresql_17;
    dataDir = "/var/lib/postgresql/socialstats-17";
    settings = {
      port = 55432;
      listen_addresses = lib.mkForce "";
    };
    ensureDatabases = ["socialstats"];
    ensureUsers = [
      {
        name = "socialstats";
        ensureDBOwnership = true;
      }
      {name = "socialreader";}
    ];
  };
  users = {
    groups.socialstats = {};
    groups.socialreader = {};
    users.socialstats = {
      isSystemUser = true;
      group = "socialstats";
    };
    users.socialreader = {
      isSystemUser = true;
      group = "socialreader";
    };
  };
  systemd = {
    tmpfiles.rules = ["d /var/lib/postgresql/socialstats-17 0700 postgres postgres -" "f /run/socialstats-refresh 0600 socialreader socialreader -"];
    paths.socialstats = {
      wantedBy = ["multi-user.target"];
      pathConfig.PathChanged = "/run/socialstats-refresh";
    };
    services.socialstats = {
      after = ["postgresql.service" "postgresql-setup.service" "sops-install-secrets.service" "network-online.target"];
      requires = ["postgresql.service" "postgresql-setup.service" "sops-install-secrets.service"];
      wants = ["network-online.target"];
      environment.SOCIAL_DB = connection;
      serviceConfig = {
        Type = "oneshot";
        User = "socialstats";
        LoadCredential = "channels:${config.sops.secrets."postiz/analytics".path}";
        ExecStart = "${python}/bin/python ${./collect.py} ${./schema.sql}";
        TimeoutStartSec = "2h";
        PrivateTmp = true;
        NoNewPrivileges = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        UMask = "0077";
      };
    };
    timers.socialstats = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnCalendar = "*-*-* 00/4:15:00";
        OnActiveSec = "45s";
        Persistent = true;
        RandomizedDelaySec = "15s";
      };
    };
  };
  environment.systemPackages = [
    (pkgs.writeShellScriptBin "social-report" ''
      export SOCIAL_DB='${connection} user=socialreader'
      exec ${python}/bin/python -I ${./report.py} "$@"
    '')
  ];
}
