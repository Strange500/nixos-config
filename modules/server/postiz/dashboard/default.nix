{
  config,
  lib,
  pkgs,
  ...
}: let
  domain = "analytics.${config.qgroget.server.domain}";
  python = pkgs.python3.withPackages (p: [p.aiohttp p.psycopg p.tzdata p.requests]);
  guard = "-p tcp -d 127.0.0.1 --dport 8794 -m owner ! --uid-owner traefik -j REJECT --reject-with tcp-reset";
  package = pkgs.runCommand "social-dashboard" {} ''
    cp -r ${./.} "$out"
    cd "$out"
    ${python}/bin/python -B test.py
    ${pkgs.nodejs}/bin/node test.cjs
    export PATH=${pkgs.postgresql_17}/bin:$PATH
    export PGHOST="$TMPDIR" PGUSER=postgres
    initdb -D "$TMPDIR/db" -U postgres --locale=C --encoding=UTF8
    pg_ctl -D "$TMPDIR/db" -o "-c listen_addresses= -k $TMPDIR" -l "$TMPDIR/log" -w start
    trap 'pg_ctl -D "$TMPDIR/db" -m immediate stop' EXIT
    createuser socialreader
    createuser socialstats
    createdb -O socialstats socialstats
    mkdir -p "$TMPDIR/src/"{tests/postiz,modules/server/postiz/dashboard}
    cp ${../../../../tests/postiz/test_collect.py} "$TMPDIR/src/tests/postiz/test_collect.py"
    cp ${../schema.sql} "$TMPDIR/src/modules/server/postiz/schema.sql"
    cp ${../collect.py} "$TMPDIR/src/modules/server/postiz/collect.py"
    cp data.py "$TMPDIR/src/modules/server/postiz/dashboard/"
    TEST_DB='dbname=socialstats user=socialstats' ${python}/bin/python -B "$TMPDIR/src/tests/postiz/test_collect.py"
  '';
in {
  networking.firewall.extraCommands = ''
    iptables -I OUTPUT 1 ${guard}
  '';
  networking.firewall.extraStopCommands = ''
    iptables -D OUTPUT ${guard} 2>/dev/null || true
  '';
  assertions = [{
    assertion = config.networking.firewall.enable && !config.networking.nftables.enable;
    message = "Analytics requires the Traefik-only iptables guard.";
  }];
  systemd.services.social-dashboard-schema = {
    after = ["postgresql.service" "postgresql-setup.service"];
    requires = ["postgresql.service" "postgresql-setup.service"];
    before = ["socialstats.service"];
    serviceConfig = {
      User = "socialstats";
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${config.services.postgresql.package}/bin/psql -X -1 -v ON_ERROR_STOP=1 -h /run/postgresql -p 55432 -d socialstats -f ${../schema.sql}";
    };
  };
  systemd.services.social-dashboard = {
    wantedBy = ["multi-user.target"];
    after = ["postgresql.service" "postgresql-setup.service" "firewall.service" "social-dashboard-schema.service"];
    requires = ["postgresql.service" "firewall.service" "social-dashboard-schema.service"];
    environment = {
      GRANTS_DB = "/var/lib/social-dashboard/grants.sqlite";
      OWNER = config.qgroget.user.username;
      ORIGIN = "https://${domain}";
    };
    serviceConfig = {
      User = "socialreader";
      StateDirectory = "social-dashboard";
      StateDirectoryMode = "0700";
      UMask = "0077";
      ExecStart = "${python}/bin/python -B ${package}/server.py";
      Restart = "on-failure";
      ProtectSystem = "strict";
      ReadWritePaths = ["/run/socialstats-refresh"];
      ProtectHome = true;
      NoNewPrivileges = true;
      PrivateTmp = true;
      RestrictAddressFamilies = ["AF_UNIX" "AF_INET"];
      IPAddressDeny = "any";
      IPAddressAllow = "localhost";
      MemoryMax = "512M";
    };
  };
  services.authelia.instances.qgroget.settings.access_control.rules = lib.mkOrder 550 [{
    inherit domain;
    policy = "two_factor";
    subject = ["user:${config.qgroget.user.username}"];
  }];
  qgroget.services.analytics = {
    subdomain = "analytics";
    persistedData = [{
      directory = "/var/lib/social-dashboard";
      user = "socialreader";
      group = "socialreader";
      mode = "0700";
    }];
    url = "http://127.0.0.1:8794";
    type = "public";
    middlewares = ["analytics-strip" "SSO"];
    journalctl = true;
    unitName = "social-dashboard.service";
    traefikDynamicConfig.http = {
      middlewares.analytics-strip.headers.customRequestHeaders.Remote-User = "";
      routers.analytics-machine = {
        rule = "Host(`${domain}`) && (Path(`/mcp`) || Path(`/token`) || Path(`/register`) || PathPrefix(`/.well-known/oauth-`))";
        entryPoints = ["websecure"];
        service = "analytics";
        middlewares = ["analytics-strip" "googlenoindex"];
        tls.certResolver =
          if config.qgroget.server.test.enable
          then "staging"
          else "production";
      };
    };
  };
}
