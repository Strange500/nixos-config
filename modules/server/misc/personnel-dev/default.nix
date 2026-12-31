# One socket instance per task. The web service has no container or Nix rights.
{source, revision}: {pkgs, ...}: let
  socket = "/run/personnel-dev.sock";
  python = pkgs.python3.withPackages (ps: [ps.aiohttp ps.pydantic ps.lxml ps.yarl ps.pillow]);
  closure = pkgs.closureInfo {rootPaths = [python];};
  settings = pkgs.writeText "personnel-dev.json" (builtins.toJSON {
    inherit revision;
    source = "${source}";
    git = "${pkgs.gitMinimal}/bin/git";
    python = "${python}/bin/python";
    bwrap = "${pkgs.bubblewrap}/bin/bwrap";
    closure = "${closure}/store-paths";
  });
in {
  services.open-webui.environment = {
    PERSONNEL_DEV_SOCKET = socket;
    PERSONNEL_DEV_REVISION = revision;
    PERSONNEL_DEV_FILES = "pipe.py register.py tests/test_pipe.py";
  };

  systemd.sockets.personnel-dev = {
    wantedBy = ["sockets.target"];
    listenStreams = [socket];
    socketConfig = {
      SocketGroup = "open-webui";
      SocketMode = "0660";
      Accept = true;
      MaxConnections = 2;
      RemoveOnStop = true;
    };
  };

  systemd.services."personnel-dev@" = {
    description = "Offline Personnel patch test";
    unitConfig.CollectMode = "inactive-or-failed";
    serviceConfig = {
      ExecStart = "${pkgs.python3}/bin/python -IB ${./worker.py} ${settings}";
      StandardInput = "socket";
      StandardOutput = "socket";
      StandardError = "null";
      DynamicUser = true;
      RuntimeDirectory = "personnel-dev-%i";
      RuntimeDirectoryMode = "0700";
      UMask = "0077";
      NoNewPrivileges = true;
      CapabilityBoundingSet = "";
      PrivateNetwork = true;
      PrivateDevices = true;
      ProtectHome = true;
      ProtectSystem = "strict";
      ProtectControlGroups = true;
      ProtectKernelModules = true;
      # ProtectKernelLogs would overmount /proc/kmsg before bwrap can
      # mount a private procfs. Mask it inside the sandbox instead.
      SystemCallFilter = ["~syslog"];
      InaccessiblePaths = ["-/persist" "-/var/lib/open-webui" "-/run/podman" "-/nix/var/nix/daemon-socket"];
      RestrictAddressFamilies = ["AF_UNIX" "AF_INET" "AF_INET6"];
      SystemCallArchitectures = "native";
      # bwrap needs unprivileged user namespaces for setup. It disables
      # nested user namespaces and drops every capability before Python.
      CPUQuota = "100%";
      MemoryMax = "512M";
      MemorySwapMax = 0;
      TasksMax = 64;
      LimitNOFILE = 256;
      LimitFSIZE = "8M";
      LimitCORE = 0;
      RuntimeMaxSec = 60;
      TimeoutStopSec = 3;
      KillMode = "control-group";
    };
  };
}
