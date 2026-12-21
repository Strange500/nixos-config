{
  config,
  lib,
  pkgs,
  ...
}: let
  traefikLib = import ../../../lib/traefik.nix {inherit lib;};

  services = config.qgroget.services;

  mergedTraefikConfig =
    lib.foldl'
    lib.recursiveUpdate
    {}
    (map (svc: svc.traefikDynamicConfig) (lib.attrValues services));
  tomlFmt = pkgs.formats.toml {};
  traefikDynamicConfigFile = tomlFmt.generate "traefik-dynamic.toml" mergedTraefikConfig;
  notFoundPage = pkgs.writeTextDir "404.html" ''
    <!doctype html>
    <html lang="fr">
      <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>404 — Page introuvable | QGroget</title>
        <style>
          :root { color-scheme: dark; font-family: system-ui, sans-serif; }
          body { min-height: 100vh; margin: 0; display: grid; place-items: center; background: #10131c; color: #f3f4f6; }
          main { max-width: 34rem; padding: 2rem; text-align: center; }
          strong { color: #a78bfa; font-size: clamp(5rem, 18vw, 9rem); line-height: 1; }
          h1 { margin: 1rem 0; font-size: 1.8rem; }
          p { color: #b7bac7; line-height: 1.6; }
          a { display: inline-block; margin-top: 1rem; padding: .75rem 1rem; border-radius: .6rem; background: #8b5cf6; color: white; text-decoration: none; }
          a:hover { background: #7c3aed; }
        </style>
      </head>
      <body>
        <main>
          <strong>404</strong>
          <h1>Page introuvable</h1>
          <p>Cette adresse n’existe pas ou n’est plus disponible.</p>
          <a href="https://qgroget.com/">Retour à l’accueil</a>
        </main>
      </body>
    </html>
  '';
in {
  config = {
    services.nginx = {
      enable = true;
      virtualHosts."not-found.local" = {
        listen = [{addr = "127.0.0.1"; port = 8089;}];
        root = "${notFoundPage}";
        locations."= /404.html".tryFiles = "/404.html =404";
        locations."/".extraConfig = "return 404;";
      };
    };

    systemd.services.qgroget.serviceConfig.WorkingDirectory = "/var/lib/traefik";

    systemd.tmpfiles.rules = [
      "d /plugins-storage 0755 traefik traefik -"
      "d /var/lib/traefik 0710 traefik traefik-users -"
      "d /var/lib/traefik/dynamic 2770 traefik traefik-users -"
      "Z /var/lib/traefik/dynamic 2770 traefik traefik-users -"
      "L+ /var/lib/traefik/dynamic/nix-routes.toml - - - - ${traefikDynamicConfigFile}"
    ];

    # Rootless users declare their own Traefik routes via Home Manager (written
    # to /var/lib/traefik/dynamic/<username>.toml). The `traefik-users` group
    # gates write access to that directory (mode 2770, setgid so newly created
    # files stay in the group); Traefik reads them through the `users` file
    # provider below.
    users.groups.traefik-users = {};
    users.users.traefik.extraGroups = ["traefik-users"];
    users.users.${config.qgroget.user.username}.extraGroups = ["traefik-users"];

    sops = {
      secrets."server/traefik/clientCaCert" = {
        owner = "traefik";
        group = "traefik";
      };
    };

    qgroget.services = {
      proxy = {
        subdomain = "proxy";
        url = "http://127.0.0.1:8080";
        type = "private";
        persistedData = [
          {
            directory = "${config.services.traefik.dataDir}";
            user = "traefik";
            group = "traefik-users";
            mode = "0710";
          }
        ];
      };
    };

    services.traefik = {
      enable = true;

      staticConfigOptions = {
        global = {
          checkNewVersion = false;
          sendAnonymousUsage = false;
        };

        log = {
          level = "INFO";
          filePath = "${config.services.traefik.dataDir}/traefik.log";
          format = "json";
        };

        accesslog = {
          format = "common";
          filePath = "${config.services.traefik.dataDir}/access.log";
          bufferingSize = 50;
        };

        api = {
          dashboard = true;
          insecure = true;
        };

        experimental = {
          plugins = {
            geoblock = {
              moduleName = "github.com/PascalMinder/geoblock";
              version = "v0.3.3";
            };
          };
        };

        # System dynamic config (regenerated at each rebuild).
        providers.file = {
          directory = "/var/lib/traefik/dynamic";
          watch = true;
        };

        entryPoints = {
          web = {
            address = ":80";
            http = {
              redirections = {
                entryPoint = {
                  to = "websecure";
                  scheme = "https";
                };
              };
            };
            transport = {
              respondingTimeouts = {
                readTimeout = 0;
              };
            };
          };

          websecure = {
            address = ":443";
            transport = {
              respondingTimeouts = {
                readTimeout = 0;
              };
            };
          };
        };

        certificatesResolvers = {
          staging = {
            acme = {
              email = "qgroget@gmail.com";
              storage = "${config.services.traefik.dataDir}/acme.json";
              caServer = "https://acme-staging-v02.api.letsencrypt.org/directory";
              httpChallenge = {
                entryPoint = "web";
              };
            };
          };

          production = {
            acme = {
              email = "qgroget@gmail.com";
              storage = "${config.services.traefik.dataDir}/acme.json";
              caServer = "https://acme-v02.api.letsencrypt.org/directory";
              httpChallenge = {
                entryPoint = "web";
              };
            };
          };
        };

        serversTransport = {
          insecureSkipVerify = true;
        };
      };
    };

    qgroget.services.proxy.traefikDynamicConfig = let
      dynamicHttp = traefikLib.mkDynamicHttp {
        domain = config.qgroget.server.domain;
        testEnable = config.qgroget.server.test.enable;
        services = config.qgroget.services;
      };
    in {
      http =
        dynamicHttp
        // {
          middlewares =
            dynamicHttp.middlewares
            // {
              not-found = {
                errors = {
                  status = ["404"];
                  service = "not-found";
                  query = "/{status}.html";
                };
              };
              geoblock-fr = {
                plugin = {
                  geoblock = {
                    silentStartUp = false;
                    allowLocalRequests = true;
                    logLocalRequests = false;
                    logAllowedRequests = false;
                    logApiRequests = true;
                    api = "https://get.geojs.io/v1/ip/country/{ip}";
                    apiTimeoutMs = 750;
                    cacheSize = 15;
                    forceMonthlyUpdate = true;
                    allowUnknownCountries = false;
                    unknownCountryApiResponse = "nil";
                    countries = ["FR"];
                  };
                };
              };
            };
          services = dynamicHttp.services // {
            not-found.loadBalancer.servers = [{url = "http://127.0.0.1:8089";}];
          };
        };

      tls = {
        options = {
          mtls = {
            minVersion = "VersionTLS12";
            clientAuth = {
              CAFiles = [
                "${config.sops.secrets."server/traefik/clientCaCert".path}"
              ];
              clientAuthType = "RequireAndVerifyClientCert";
            };
          };
        };
      };
    };

    networking.firewall = {
      allowedTCPPorts = [80 443] ++ lib.optional (config.qgroget.server.test.enable) [8080];
      allowedUDPPorts = [443];
    };
  };
}
