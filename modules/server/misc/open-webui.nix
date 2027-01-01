{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  native = true; # Set false to restore the loopback OpenAI integration.
  package = inputs.open-webui-letta-code.packages.${pkgs.stdenv.hostPlatform.system}.default;
  bridge = "${package}/share/open-webui-letta-code";
  cfg = config.services.open-webui;
  runtime = config.qgroget.server.personnel;
  useLetta = !native || runtime.harness == "letta";
  domain = "chat.${config.qgroget.server.domain}";
  keys = "/persist/letta-keys";
  guard = "-p tcp -d 127.0.0.1 --dport 8790 -m owner ! --uid-owner traefik -j REJECT --reject-with tcp-reset";
in {
  imports = [./personnel-runtime.nix] ++ lib.optional native (import ./personnel-dev {
    source = inputs.open-webui-letta-code;
    revision = inputs.open-webui-letta-code.rev;
  });

  # Keep both secrets out of the store. Only the API token enters the container.
  systemd.services.letta-keys = {
    unitConfig.RequiresMountsFor = ["/persist"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      UMask = "0077";
    };
    path = [pkgs.openssl pkgs.coreutils];
    script = ''
      set -eu
      install -d -m0700 ${keys}
      cd ${keys}
      if [ ! -s token ]; then
        openssl rand -hex 32 > token.tmp
        chown 10001:10001 token.tmp
        mv token.tmp token
      fi
      if [ ! -s secret ]; then
        openssl rand -hex 32 > secret.tmp
        mv secret.tmp secret
      fi
      printf 'OPENAI_API_KEY=%s\nWEBUI_SECRET_KEY=%s\n' "$(cat token)" "$(cat secret)" > webui.env.tmp
      mv webui.env.tmp webui.env
      printf 'WEBUI_SECRET_KEY=%s\n' "$(cat secret)" > native.env.tmp
      mv native.env.tmp native.env
    '';
  };

  services.open-webui = {
    package = pkgs.open-webui.overridePythonAttrs (old: {
      # Run after database migrations and before plugin discovery. Keep Pipe
      # changes out of the application derivation and respect upstream safe mode.
      patches = (old.patches or []) ++ [./letta-bridge/lifespan.patch]
        ++ lib.optional native ./letta-bridge/pdf.patch;
      # Open WebUI loads these integrations only in the ENABLE_OTEL branch.
      dependencies = builtins.filter (dep: !(lib.hasPrefix "opentelemetry-instrumentation-" (dep.pname or ""))) old.dependencies;
    });
    enable = true;
    host = "127.0.0.1";
    port = 8790;
    environmentFile = if native then "${keys}/native.env" else "${keys}/webui.env";
    environment = {
      WEBUI_URL = "https://${domain}";
      WEBUI_AUTH_TRUSTED_EMAIL_HEADER = "Remote-Email";
      WEBUI_AUTH_TRUSTED_NAME_HEADER = "Remote-Name";
      ENABLE_SIGNUP = "False";
      ENABLE_PERSISTENT_CONFIG = "False";
      ENABLE_OLLAMA_API = "False";
      ENABLE_OTEL = "False";
      OPENAI_API_BASE_URL = "http://127.0.0.1:4500/v1";
      PERSONNEL_REGISTER = "${bridge}/register.py";
      PERSONNEL_PIPE = "${bridge}/pipe.py";
      PERSONNEL_NATIVE = if native then "1" else "0";
      ENABLE_OPENAI_API = if native then "False" else "True";
      DEFAULT_MODELS = if native then "personnel.default" else "Personnel";
      DO_NOT_TRACK = "True";
      ANONYMIZED_TELEMETRY = "False";
    } // lib.optionalAttrs native {
      PERSONNEL_HARNESS = runtime.harness;
      PERSONNEL_BUILTINS = if runtime.builtins then "1" else "0";
      PERSONNEL_MODELS = builtins.toJSON runtime.models;
      PERSONNEL_RESEARCH = "1";
      PERSONNEL_PDF_WORKER = "${bridge}/read-pdf";
      PERSONNEL_GITHUB_REPOS = "Strange500/nixos-config Strange500/open-webui-letta-code";
      # Direct OpenAI OAuth works for inference but the legacy usage API returns 401.
      PERSONNEL_QUOTA_MODE = "dashboard";
      PERSONNEL_SEARXNG_PORT = toString config.services.searx.settings.server.port;
      ENABLE_TITLE_GENERATION = "False";
      ENABLE_TAGS_GENERATION = "False";
      ENABLE_FOLLOW_UP_GENERATION = "False";
      ENABLE_SEARCH_QUERY_GENERATION = "False";
      ENABLE_RETRIEVAL_QUERY_GENERATION = "False";
    } // lib.optionalAttrs (native && runtime.defaultHandle != null) {
      PERSONNEL_DEFAULT_HANDLE = runtime.defaultHandle;
    } // lib.optionalAttrs (native && runtime.acpSocket != null) {
      PERSONNEL_ACP_SOCKET = runtime.acpSocket;
      PERSONNEL_ACP_LABEL = runtime.acpLabel;
    };
  };

  users.groups.open-webui = {};
  users.users.open-webui = {
    group = "open-webui";
    isSystemUser = true;
  };
  systemd.services.open-webui = {
    requires = ["letta-keys.service" "firewall.service"];
    wants = lib.optional useLetta "letta.service";
    after = ["letta-keys.service" "firewall.service"] ++ lib.optional useLetta "letta.service";
    partOf = ["firewall.service"];
    serviceConfig = {
      LoadCredential = lib.optionals (native && useLetta) [
        "agent-id:/persist/letta/agent-id"
        "letta-token:${keys}/token"
      ];
      Restart = "on-failure";
      RestartSec = "10s";
      DynamicUser = lib.mkForce false;
      User = "open-webui";
      Group = "open-webui";
      StateDirectoryMode = "0700";
    };
  };

  # As for Hermes WebUI, only Traefik may supply trusted identity headers.
  networking.firewall.extraCommands = ''
    iptables -I OUTPUT 1 ${guard}
  '';
  networking.firewall.extraStopCommands = ''
    iptables -D OUTPUT ${guard} 2>/dev/null || true
  '';
  assertions = [{
    assertion = config.networking.firewall.enable && !config.networking.nftables.enable
      && cfg.host == "127.0.0.1" && cfg.port == 8790 && !cfg.openFirewall;
    message = "Open WebUI trusted headers require the Traefik-only iptables guard.";
  }];

  qgroget.services.open-webui = {
    subdomain = "chat";
    url = "http://127.0.0.1:8790";
    type = "public";
    middlewares = ["chat-strip-identity" "SSO"];
    traefikDynamicConfig.http.middlewares.chat-strip-identity.headers.customRequestHeaders = {
      Remote-User = "";
      Remote-Groups = "";
      Remote-Email = "";
      Remote-Name = "";
    };
    persistedData = [{
      directory = cfg.stateDir;
      user = "open-webui";
      group = "open-webui";
      mode = "0700";
    }];
    journalctl = true;
    unitName = "open-webui.service";
  };
  services.authelia.instances.qgroget.settings.access_control.rules = lib.mkBefore [{
    inherit domain;
    policy = "two_factor";
    subject = ["user:${config.qgroget.user.username}"];
  }];
  qgroget.backups.open-webui = {
    paths = [cfg.stateDir keys];
    systemdUnits = ["open-webui.service"];
  };
}
