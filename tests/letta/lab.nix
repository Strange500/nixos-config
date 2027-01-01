# Test-only guest. Reuse the packaged Server artifacts, never its services,
# environment files, credentials, mounts, identity headers or ingress.
{pkgs, serverConfig, bridge}: let
  inherit (pkgs) lib;
  web = serverConfig.services.open-webui;
  image = import ../../modules/server/misc/letta-image.nix {inherit pkgs;};
  python = pkgs.python3.withPackages (ps: [ps.playwright ps.pypdf]);
  browser = pkgs.writeShellScript "personnel-browser" ''
    export PYTHONPATH=${bridge}/tests
    exec ${python}/bin/python -B ${./browser.py} "$1" \
      --state /home/tester/state --port 8790 --chromium ${lib.getExe pkgs.chromium}
  '';
  prepare = pkgs.writeShellScript "prepare-personnel-lab" ''
    set -euo pipefail
    umask 077
    install -d -o tester -g users -m700 /home/tester/state
    install -d -o 10001 -g 10001 -m700 /var/lib/lab-letta
    install -d -o 10001 -g 10001 -m700 /var/lib/lab-letta/.letta{,/agents,/lc-local-backend,/lc-local-backend/providers}
    auth=/var/lib/lab-letta/.letta/lc-local-backend/providers/auth.json
    # Inert catalog metadata only. Inference uses the bundled deterministic executor.
    echo '{"version":1,"providers":{"openai":{"id":"fixture","name":"openai","provider_type":"openai","provider_category":"byok","auth":{"type":"oauth","access":"fixture","expires":4102444800000}}}}' > "$auth"
    ${pkgs.openssl}/bin/openssl rand -hex 32 > /run/lab-token
    chown 10001:10001 "$auth" /run/lab-token
    printf 'WEBUI_SECRET_KEY=%s\n' "$(${pkgs.openssl}/bin/openssl rand -hex 32)" > /run/lab.env
    podman load -i ${image} >/dev/null
    # Host networking here is the guest's loopback-only namespace.
    podman run -d --name letta --network=host --pull=never --user=10001:10001 \
      -e LETTA_LOCAL_BACKEND_EXECUTOR=deterministic \
      -v /var/lib/lab-letta:/data -v /run/lab-token:/run/letta-token:ro \
      -v ${bridge}/personnel-research.md:/data/.letta/agents/personnel-research.md:ro \
      "$(podman images -q --no-trunc)" >/dev/null
  '';
in
  assert web.environment.PERSONNEL_NATIVE == "1";
  assert web.environment.ENABLE_OPENAI_API == "False";
  pkgs.testers.runNixOSTest {
    name = "personnel-browser";
    nodes.machine = {
      virtualisation = {
        cores = 2;
        memorySize = 6144;
        diskSize = 6000;
        vlans = [];
        qemu.networkingOptions = lib.mkForce ["-nic none"];
        podman.enable = true;
      };
      users.groups.open-webui = {};
      users.users = {
        tester.isNormalUser = true;
        open-webui = {
          isSystemUser = true;
          group = "open-webui";
        };
      };
      fonts.packages = [pkgs.dejavu_fonts];
      services.open-webui = {
        inherit (web) package;
        enable = true;
        host = "127.0.0.1";
        port = 8790;
        environmentFile = "/run/lab.env";
        environment = {
          inherit (web.environment)
            PERSONNEL_REGISTER PERSONNEL_PIPE PERSONNEL_NATIVE PERSONNEL_PDF_WORKER
            PERSONNEL_QUOTA_MODE PERSONNEL_RESEARCH DEFAULT_MODELS
            ENABLE_OPENAI_API ENABLE_OLLAMA_API ENABLE_OTEL ENABLE_PERSISTENT_CONFIG
            ENABLE_TITLE_GENERATION ENABLE_TAGS_GENERATION ENABLE_FOLLOW_UP_GENERATION
            ENABLE_SEARCH_QUERY_GENERATION ENABLE_RETRIEVAL_QUERY_GENERATION
            DO_NOT_TRACK ANONYMIZED_TELEMETRY;
          WEBUI_URL = "http://127.0.0.1:8790";
          WEBUI_AUTH = "True";
          ENABLE_SIGNUP = "True";
          ENABLE_LOGIN_FORM = "True";
          DEFAULT_USER_ROLE = "user";
          OFFLINE_MODE = "True";
          HF_HUB_OFFLINE = "1";
          RAG_EMBEDDING_MODEL = "";
          ENABLE_VERSION_UPDATE_CHECK = "False";
          SCARF_NO_ANALYTICS = "True";
          PERSONNEL_HARNESS = "letta";
        };
      };
      systemd.services.open-webui = {
        wantedBy = lib.mkForce [];
        serviceConfig = {
          DynamicUser = lib.mkForce false;
          User = "open-webui";
          Group = "open-webui";
          StateDirectoryMode = "0700";
          LoadCredential = [
            "agent-id:/var/lib/lab-letta/agent-id"
            "letta-token:/run/lab-token"
          ];
        };
      };
      systemd.sockets.acp-lab = {
        wantedBy = ["sockets.target"];
        listenStreams = ["/run/acp-lab.sock"];
        socketConfig = {
          SocketMode = "0660";
          SocketGroup = "open-webui";
          Accept = true;
        };
      };
      systemd.services."acp-lab@" = {
        serviceConfig = {
          ExecStart = "${pkgs.python3}/bin/python -IB ${./acp_peer.py}";
          StandardInput = "socket";
          StandardOutput = "socket";
          StandardError = "null";
          StateDirectory = "acp-lab";
          StateDirectoryMode = "0700";
          DynamicUser = true;
          PrivateNetwork = true;
          RuntimeMaxSec = 20;
        };
      };
    };
    testScript = ''
      def ui(phase: str) -> None:
          machine.wait_until_succeeds("curl -fsS http://127.0.0.1:8790/health >/dev/null", timeout=240)
          machine.log(machine.succeed(f"su - tester -c '${browser} {phase}'", timeout=540))

      machine.start()
      machine.wait_for_unit("multi-user.target")
      machine.succeed("test -z \"$(ip route show default)\" && test -z \"$(ip -6 route show default)\"")
      machine.succeed("${prepare}", timeout=180)
      machine.wait_for_open_port(4500, timeout=90)
      machine.succeed("systemctl start open-webui")
      ui("bootstrap")
      # No admin exists at first startup. Only the production lifespan hook
      # may install Personnel, after the synthetic owner has signed up.
      machine.succeed("systemctl restart open-webui")
      ui("exercise")
      machine.succeed("systemctl stop open-webui && podman stop letta")
      machine.succeed("printf 'PERSONNEL_HARNESS=acp\\nPERSONNEL_ACP_SOCKET=/run/acp-lab.sock\\n' >> /run/lab.env")
      machine.succeed("systemctl start open-webui")
      ui("acp")
      machine.succeed("test -f /var/lib/acp-lab/completed")
      machine.succeed("systemctl stop open-webui && sed -i '/^PERSONNEL_/d' /run/lab.env")
      machine.succeed("podman start letta")
      machine.wait_for_open_port(4500, timeout=90)
      machine.succeed("systemctl start open-webui")
      ui("verify")
      # Two turns share the resumed runtime. The PDF and ACP use their own.
      ledger = "/var/lib/open-webui/data/personnel/turns.sqlite"
      sql = "SELECT count(*), count(tip), count(DISTINCT conversation), sum(conversation LIKE 'acp-%') FROM turns"
      assert machine.succeed(f'${pkgs.sqlite}/bin/sqlite3 -readonly {ledger} "{sql}"').strip() == "4|4|3|1"
    '';
  }
