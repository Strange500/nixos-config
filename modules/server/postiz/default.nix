{
  config,
  lib,
  pkgs,
  ...
}: let
  images = import ../images.nix {inherit pkgs lib;};
  root = "${config.qgroget.server.containerDir}/postiz";
  url = "https://postiz.${config.qgroget.server.domain}";
  inherit (config.virtualisation.quadlet) pods;
  inherit (config.sops) placeholder templates;
  deps = ["postiz-db.service" "postiz-redis.service" "postiz-temporal.service"];
  init = pkgs.writeText "postiz.sql" ''
    \getenv password POSTIZ_PASSWORD
    CREATE ROLE postiz LOGIN PASSWORD :'password';
    CREATE DATABASE postiz OWNER postiz;
    REVOKE CONNECT ON DATABASE postiz FROM PUBLIC;
  '';
in {
  imports = [./analytics.nix];

  sops.secrets = let
    fields = file: names:
      lib.genAttrs (map (key: "postiz/${key}") names) (name: {
        sopsFile = file;
        key = lib.removePrefix "postiz/" name;
      });
  in
    fields ../../../secrets/postiz.yaml ["jwt" "database" "temporal" "providers" "analytics"]
    // fields ../../../secrets/postiz-youtube.yaml ["youtube_client_id" "youtube_client_secret"];
  sops.templates = {
    "postiz-db.env".content = ''
      POSTGRES_PASSWORD=${placeholder."postiz/temporal"}
      POSTIZ_PASSWORD=${placeholder."postiz/database"}
    '';
    "postiz-temporal.env".content = ''
      POSTGRES_PWD=${placeholder."postiz/temporal"}
    '';
    "postiz.env" = {
      restartUnits = ["postiz.service"];
      content = ''
        JWT_SECRET=${placeholder."postiz/jwt"}
        DATABASE_URL=postgresql://postiz:${placeholder."postiz/database"}@127.0.0.1:5432/postiz
        ${placeholder."postiz/providers"}
        YOUTUBE_CLIENT_ID=${placeholder."postiz/youtube_client_id"}
        YOUTUBE_CLIENT_SECRET=${placeholder."postiz/youtube_client_secret"}
      '';
    };
  };
  qgroget.services.postiz = {
    subdomain = "postiz";
    url = "http://127.0.0.1:4007";
    type = "public";
    # Meta and Threads fetch media without a browser session.
    traefikDynamicConfig.http.routers.postiz-media = {
      rule = "Host(`postiz.${config.qgroget.server.domain}`) && PathPrefix(`/uploads/`) && (Method(`GET`) || Method(`HEAD`))";
      entryPoints = ["websecure"];
      service = "postiz";
      middlewares = ["googlenoindex"];
      tls.certResolver =
        if config.qgroget.server.test.enable
        then "staging"
        else "production";
    };
    journalctl = true;
    unitName = "postiz.service";
  };
  services.authelia.instances.qgroget.settings.access_control.rules = lib.mkBefore [
    {
      domain = "postiz.${config.qgroget.server.domain}";
      policy = "two_factor";
      subject = ["group:admin"];
    }
  ];
  systemd.tmpfiles.rules = [
    "d ${root} 0700 root root -"
    # The entrypoint drops to postgres before opening pgdata (0700).
    # Allow traversal of the bind mount, keeping its host parent root-only.
    "d ${root}/db 0711 root root -"
    # The pinned Redis image runs as 999:999 and creates temporary RDB files
    # directly in /data. Keep it writable across tmpfiles reactivation.
    "d ${root}/redis 0700 999 999 -"
    "d ${root}/uploads 0755 root root -"
    "d ${root}/config 0755 root root -"
  ];
  qgroget.backups.postiz = {
    paths = [root];
    systemdUnits = ["postiz.service" "postiz-temporal.service" "postiz-redis.service" "postiz-db.service"];
    preBackup = ''
      for unit in postiz postiz-temporal postiz-redis postiz-db; do
        if ${pkgs.systemd}/bin/systemctl is-active --quiet "$unit"; then exit 1; fi
      done
    '';
  };
  virtualisation.quadlet = {
    pods.postiz-stack = {
      autoStart = true;
      podConfig = {
        name = "postiz-stack";
        publishPorts = ["127.0.0.1:4007:5000"];
      };
    };
    containers = lib.mapAttrs (name: spec:
      lib.recursiveUpdate {
        autoStart = true;
        containerConfig = {
          inherit name;
          pod = pods.postiz-stack.ref;
        };
        serviceConfig = {
          Restart = "always";
          RestartSec = "10s";
          TimeoutStartSec = 900;
        };
        unitConfig = {
          After = ["sops-install-secrets.service"];
          Requires = ["sops-install-secrets.service"];
        };
      }
      spec) {
      postiz-db.containerConfig = {
        image = "docker-archive:${images.postgres}";
        exec = "postgres -c listen_addresses=127.0.0.1";
        environments = {
          POSTGRES_USER = "temporal";
          POSTGRES_DB = "temporal";
          PGDATA = "/var/lib/postgresql/data/pgdata";
        };
        environmentFiles = [templates."postiz-db.env".path];
        volumes = ["${root}/db:/var/lib/postgresql/data:Z" "${init}:/docker-entrypoint-initdb.d/postiz.sql:ro"];
        healthCmd = "pg_isready -h 127.0.0.1 -U temporal -d postgres";
        healthInterval = "5s";
        notify = "healthy";
      };
      postiz-redis.containerConfig = {
        image = "docker-archive:${images.redis}";
        exec = "redis-server --bind 127.0.0.1 --appendonly yes";
        volumes = ["${root}/redis:/data:Z"];
        healthCmd = "redis-cli ping";
        healthInterval = "5s";
        notify = "healthy";
      };
      postiz-temporal = {
        unitConfig = {
          After = ["postiz-db.service" "sops-install-secrets.service"];
          Requires = ["postiz-db.service" "sops-install-secrets.service"];
        };
        containerConfig = {
          image = "docker-archive:${images.postiz-temporal}";
          environmentFiles = [templates."postiz-temporal.env".path];
          environments = {
            DB = "postgres12";
            DB_PORT = "5432";
            POSTGRES_USER = "temporal";
            POSTGRES_SEEDS = "127.0.0.1";
            BIND_ON_IP = "127.0.0.1";
            TEMPORAL_ADDRESS = "127.0.0.1:7233";
            DEFAULT_NAMESPACE = "default";
            # SQL visibility has three Text slots. Postiz needs two for
            # organizationId and postId, and the sample attributes take two.
            SKIP_ADD_CUSTOM_SEARCH_ATTRIBUTES = "true";
            ENABLE_ES = "false";
          };
          healthCmd = "temporal operator namespace describe --namespace default --address 127.0.0.1:7233";
          healthInterval = "10s";
          notify = "healthy";
        };
      };
      postiz = {
        unitConfig = {
          Requires = deps ++ ["sops-install-secrets.service"];
          After = deps ++ ["sops-install-secrets.service"];
        };
        containerConfig = {
          image = "docker-archive:${images.postiz}";
          environmentFiles = [templates."postiz.env".path];
          environments = {
            MAIN_URL = url;
            FRONTEND_URL = url;
            NEXT_PUBLIC_BACKEND_URL = "${url}/api";
            BACKEND_INTERNAL_URL = "http://localhost:3000";
            TEMPORAL_ADDRESS = "127.0.0.1:7233";
            REDIS_URL = "redis://127.0.0.1:6379";
            IS_GENERAL = "true";
            DISABLE_REGISTRATION = "true";
            STORAGE_PROVIDER = "local";
            UPLOAD_DIRECTORY = "/uploads";
            NEXT_PUBLIC_UPLOAD_DIRECTORY = "/uploads";
            X_OAUTH_VERSION = "2";
          };
          volumes = ["${root}/config:/config:Z" "${root}/uploads:/uploads:Z"];
        };
      };
    };
  };
}
