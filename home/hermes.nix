{
  inputs,
  pkgs,
  ...
}: {
  imports = [
    ./modules/traefik-router.nix
    ./tempo
    inputs.quadlet-nix.homeManagerModules.quadlet
  ];

  home = {
    username = "hermes";
    homeDirectory = "/home/hermes";
    stateVersion = "25.11";
    packages = [
      pkgs.git
      pkgs.gh
      pkgs.jq
    ];
  };

  # Git identity + gh CLI so the `hermes` agent can clone/commit over SSH.
  programs.git = {
    enable = true;
    settings = {
      user = {
        name = "hermes-agent";
        email = "hermes-agent@qgroget.com";
      };
    };
  };

  programs.gh = {
    enable = true;
    settings = {
      git_protocol = "ssh";
    };
  };

  programs.home-manager.enable = true;

  # Redeploy wrapper: builds the `hermes` home-configuration's activation
  # package from the pinned flake and runs it (the rootless, CLI-free way to
  # do `home-manager switch`). hermes can run this directly — no sudo, no
  # dependence on a `home-manager` CLI being present. Run: `deploy-hermes`.
  home.file.".local/bin/deploy-hermes" = {
    executable = true;
    text = ''
      #!/usr/bin/env bash
      set -euo pipefail
      FLAKE="github:strange500/nixos-config#homeConfigurations.hermes.activationPackage"
      out="$(nix --extra-experimental-features 'nix-command flakes' build "$FLAKE" --no-link --print-out-paths)"
      exec "$out/activate"
    '';
  };

  # Job-application tracker for the US internship hunt. A tiny, dependency-free
  # Python stdlib server serving a single-page kanban dashboard + JSON API.
  # Files land in /home/hermes/job-dashboard/ (persisted ZFS pool), so data.json
  # survives reboots. Exposed publicly at jobs.qgroget.com over HTTPS behind Traefik.
  home.file."job-dashboard/server.py".source = ./job-dashboard/server.py;
  home.file."job-dashboard/index.html".source = ./job-dashboard/index.html;

  systemd.user.services.job-dashboard = {
    Unit = {
      Description = "Job application tracker (dashboard + API)";
      After = ["network.target"];
    };
    Service = {
      Type = "simple";
      ExecStart = "${pkgs.python3}/bin/python3 %h/job-dashboard/server.py";
      Restart = "always";
      RestartSec = "5";
      Environment = [
        "HOSTNAME=127.0.0.1"
        "PORT=3003"
      ];
      WorkingDirectory = "%h/job-dashboard";
    };
    Install = {
      WantedBy = ["default.target"];
    };
  };

  # Private preview instance of the portfolio. Runs the `portfolio-test` flake
  # input (nextPortfolio main) as a rootless systemd user service on a dedicated
  # port, entirely under the `hermes` user. Served at test-portfolio.qgroget.com.
  systemd.user.services.portfolio-test = {
    Unit = {
      Description = "Next.js portfolio test instance (preview)";
      After = ["network.target"];
    };
    Service = {
      Type = "simple";
      ExecStart = "${inputs.portfolio-test.packages.${pkgs.stdenv.hostPlatform.system}.default}/bin/portfolio";
      Restart = "always";
      RestartSec = "10";
      Environment = [
        "HOSTNAME=127.0.0.1"
        "PORT=3002"
      ];
    };
    Install = {
      WantedBy = ["default.target"];
    };
  };

  # Declare the rootless `test-portfolio` route the same way the server declares
  # its own services: `qgroget.services.<name>` + subdomain/url. The
  # traefik-router module generates the dynamic config (router + service + cert
  # resolver) and writes it under /var/lib/traefik/dynamic/, hot-reloaded by
  # Traefik. `private` = mTLS (client cert required).
  qgroget.traefikRouter.enable = true;

  qgroget.services.test-portfolio = {
    subdomain = "test-portfolio";
    url = "http://127.0.0.1:3002";
    type = "private";
  };

  qgroget.services.jobs = {
    subdomain = "jobs";
    url = "http://127.0.0.1:3003";
    type = "public";
  };
}
