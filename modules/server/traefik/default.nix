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
        <meta name="color-scheme" content="light dark">
        <title>404 — Page introuvable | Benjamin Roget</title>
        <style>
          :root {
            color-scheme: light dark;
            --background: #f1eee7;
            --foreground: #20242b;
            --primary: #2f53d7;
            --muted: #5e656f;
            --border: #c8c6c2;
            --grid: rgb(32 36 43 / 5%);
            font-family: Inter, ui-sans-serif, system-ui, sans-serif;
          }
          @media (prefers-color-scheme: dark) {
            :root {
              --background: #0c1420;
              --foreground: #eaf0f5;
              --primary: #78c6e0;
              --muted: #a1b0c1;
              --border: #2d3b4d;
              --grid: rgb(234 240 245 / 5%);
            }
          }
          * { box-sizing: border-box; }
          body {
            min-height: 100vh;
            margin: 0;
            color: var(--foreground);
            background-color: var(--background);
            background-image: linear-gradient(var(--grid) 1px, transparent 1px), linear-gradient(90deg, var(--grid) 1px, transparent 1px);
            background-position: center center;
            background-size: 56px 56px;
          }
          a { color: inherit; }
          .shell { width: min(100% - 3rem, 76rem); min-height: 100vh; margin: auto; display: flex; flex-direction: column; }
          header { min-height: 5rem; display: flex; align-items: center; justify-content: space-between; border-bottom: 1px solid var(--border); }
          .wordmark { text-decoration: none; font: 600 1rem/1.2 'Fira Code', ui-monospace, monospace; letter-spacing: -.06em; }
          .wordmark b { color: var(--primary); font-weight: 600; }
          .wordmark span { margin-left: .55rem; font: 500 .75rem/1.2 Inter, ui-sans-serif, system-ui, sans-serif; letter-spacing: 0; }
          .header-note, .eyebrow, .code-label, .footer { font-family: 'Fira Code', ui-monospace, monospace; font-size: .68rem; letter-spacing: .08em; text-transform: uppercase; }
          .header-note { color: var(--muted); }
          main { flex: 1; display: grid; grid-template-columns: minmax(0, 1fr) minmax(15rem, .72fr); align-items: center; gap: clamp(2rem, 8vw, 8rem); padding: clamp(3rem, 10vh, 7rem) 0; }
          .eyebrow { display: flex; align-items: center; gap: .7rem; color: var(--muted); }
          .dot { width: .5rem; height: .5rem; border-radius: 50%; background: var(--primary); box-shadow: 0 0 0 .25rem color-mix(in srgb, var(--primary) 14%, transparent); }
          h1 { margin: 1.2rem 0 1rem; font-size: clamp(2.6rem, 6vw, 5.5rem); line-height: .98; letter-spacing: -.065em; font-weight: 650; }
          h1 em { color: var(--primary); font-style: normal; }
          .description { max-width: 31rem; color: var(--muted); font-size: clamp(1rem, 1.6vw, 1.2rem); line-height: 1.65; }
          .actions { display: flex; flex-wrap: wrap; align-items: center; gap: 1.2rem; margin-top: 2rem; }
          .home-link { display: inline-flex; align-items: center; gap: .7rem; min-height: 3rem; padding: 0 1.1rem; border: 1px solid var(--primary); border-radius: .5rem; background: var(--primary); color: var(--background); text-decoration: none; font-weight: 600; transition: transform 160ms ease, filter 160ms ease; }
          .home-link:hover { transform: translateY(-2px); filter: brightness(1.08); }
          .home-link:focus-visible { outline: 3px solid var(--foreground); outline-offset: 3px; }
          .console { overflow: hidden; border: 1px solid var(--border); border-radius: .6rem; background: color-mix(in srgb, var(--background) 94%, var(--foreground)); box-shadow: 0 1.5rem 5rem rgb(20 31 46 / 10%); }
          .console-bar { display: flex; align-items: center; justify-content: space-between; gap: 1rem; padding: .85rem 1rem; border-bottom: 1px solid var(--border); color: var(--muted); }
          .window-dots { display: flex; gap: .35rem; }
          .window-dots i { width: .45rem; height: .45rem; border: 1px solid var(--border); border-radius: 50%; }
          .console-body { padding: clamp(1.2rem, 3vw, 2rem); }
          .ascii { margin: 0 0 1.5rem; color: var(--primary); font: 500 clamp(.7rem, 1.25vw, .95rem)/1.45 'Fira Code', ui-monospace, monospace; white-space: pre; }
          .code-label { margin: 0 0 .75rem; color: var(--muted); }
          .code-line { display: flex; justify-content: space-between; gap: 1rem; padding: .85rem 0; border-top: 1px solid var(--border); font: .78rem/1.4 'Fira Code', ui-monospace, monospace; }
          .code-line span:first-child { color: var(--muted); }
          .status { color: var(--primary); }
          footer { display: flex; justify-content: space-between; gap: 1rem; padding: 1rem 0 1.4rem; border-top: 1px solid var(--border); color: var(--muted); }
          .footer a { color: var(--foreground); text-decoration-color: var(--border); text-underline-offset: .2em; }
          .footer a:hover { color: var(--primary); }
          @media (max-width: 700px) {
            .shell { width: min(100% - 2rem, 38rem); }
            header { min-height: 4.5rem; }
            .wordmark span { display: none; }
            .header-note { font-size: .58rem; }
            main { grid-template-columns: 1fr; gap: 2.5rem; padding: 4rem 0; }
            .console { max-width: 27rem; }
            footer { font-size: .6rem; }
          }
          @media (prefers-reduced-motion: reduce) { *, *::before, *::after { scroll-behavior: auto !important; transition-duration: .01ms !important; } }
        </style>
      </head>
      <body>
        <div class="shell">
          <header>
            <a class="wordmark" href="https://portfolio.qgroget.com/fr" aria-label="Benjamin Roget, accueil">b<b>_</b>r<span>/ Benjamin Roget</span></a>
            <span class="header-note">SYSTÈMES / ROUTAGE</span>
          </header>
          <main>
            <section aria-labelledby="page-title">
              <p class="eyebrow"><i class="dot" aria-hidden="true"></i> REQUÊTE REÇUE · RÉPONSE 404</p>
              <h1 id="page-title">Cette page<br><em>n’existe pas.</em></h1>
              <p class="description">Le serveur a répondu, mais aucune page ne correspond à cette adresse.</p>
              <div class="actions">
                <a class="home-link" href="https://portfolio.qgroget.com/fr">Retour au portfolio <span aria-hidden="true">↗</span></a>
              </div>
            </section>
            <aside class="console" aria-label="Détails de la réponse HTTP">
              <div class="console-bar">
                <span class="window-dots" aria-hidden="true"><i></i><i></i><i></i></span>
                <span class="code-label">ROUTE / STATUS</span>
              </div>
              <div class="console-body">
                <pre class="ascii" aria-hidden="true">       .--------.
      /        /|
     /  404   / |
    '--------'  |
    |        |  '
    |  ????  | /
    '--------'</pre>
                <p class="code-label">TRAEFIK · HTTP RESPONSE</p>
                <div class="code-line"><span>status</span><strong class="status">404 NOT_FOUND</strong></div>
                <div class="code-line"><span>route</span><strong>unmatched</strong></div>
                <div class="code-line"><span>next</span><strong>portfolio /fr ↗</strong></div>
              </div>
            </aside>
          </main>
          <footer class="footer"><span>BENJAMIN ROGET · PROJETS & SYSTÈMES</span><a href="https://portfolio.qgroget.com/fr">portfolio.qgroget.com ↗</a></footer>
        </div>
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
