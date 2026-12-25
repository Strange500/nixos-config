{
  pkgs,
  inputs,
  server,
}: let
  cfg = server.config;
  user = cfg.users.users.autolith;
  unit = cfg.systemd.services.autolith;
  package = inputs.autolith.packages.x86_64-linux.autolith-headless;
  baseline = (server.extendModules {
    modules = [({lib, ...}: {qgroget.server.autolith.enable = lib.mkForce false;})];
  }).config;
  ports = c: {
    inherit (c.networking.firewall) allowedTCPPorts allowedUDPPorts allowedTCPPortRanges allowedUDPPortRanges;
  };
in
  assert user.isNormalUser && user.extraGroups == [] && user.home == "/persist/autolith";
  assert user.openssh.authorizedKeys.keys != [];
  assert unit.serviceConfig.User == "autolith" && unit.serviceConfig.ExecStart == "${package}/bin/autolith start";
  assert unit.environment.XDG_STATE_HOME == "${user.home}/.local/state";
  assert cfg.services.restic.backups.autolith.paths == [user.home];
  assert ports cfg == ports baseline;
  assert cfg.users.users.hermes.home == "/home/hermes" && cfg.virtualisation.quadlet.containers.hermes.autoStart;
    pkgs.testers.runNixOSTest {
      name = "autolith";
      # Fail with driver diagnostics before the CI job's one-hour deadline.
      globalTimeout = 900;
      nodes.machine = {lib, ...}: {
        imports = [../../modules/server/options.nix ../../modules/server/misc/autolith.nix];
        options.qgroget.user.username = lib.mkOption {default = "root";};
        config = {
          _module.args.inputs = {inherit (inputs) autolith;};
          qgroget.server.autolith.enable = true;
          virtualisation.memorySize = 4096;
          services.openssh = {
            enable = true;
            authorizedKeysFiles = ["/etc/ssh/test-%u.pub"];
          };
          environment.systemPackages = [pkgs.restic];
          systemd.services.restic-backups-autolith = {
            environment = {
              HOME = "/root";
              XDG_CACHE_HOME = "/root/.cache";
            };
            serviceConfig.Type = "oneshot";
            script = ''
              if systemctl is-active --quiet autolith; then exit 1; fi
              test ! -e /run/fail-backup || exit 1
              ${pkgs.restic}/bin/restic --no-cache -r /repo --insecure-no-password backup /persist/autolith
            '';
          };
        };
      };
      testScript = ''
        import shlex

        def run(command, expected=0, timeout=180):
            with machine.nested(command):
                # Bound whole compound commands and kill even an unresponsive child.
                bounded = f"timeout --kill-after=10 {timeout} bash -euo pipefail -c {shlex.quote(command)} </dev/null"
                status, output = machine.execute(bounded, timeout=timeout + 15)
                machine.log(output)
                # A timeout (124/137) or SSH transport failure (255) must never
                # satisfy an expected application failure.
                assert status == expected, f"{command}: expected exit {expected}, got {status}: {output}"

        machine.wait_for_unit("autolith.service", timeout=180)
        machine.wait_for_unit("sshd.service", timeout=180)
        run("ssh-keygen -q -t ed25519 -N \"\" -f /root/id && cp /root/id.pub /etc/ssh/test-autolith.pub")
        ssh = "ssh -T -i /root/id -o StrictHostKeyChecking=accept-new -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=10 -o ServerAliveCountMax=3 autolith@localhost "
        # One-shot SSH commands must not consume the test driver's shell input.
        # ACP instead gets a private bidirectional pipe from acp.py (no -n).
        oneshot = ssh.replace("ssh -T", "ssh -nT", 1)
        run(oneshot + "autolith status")
        run(oneshot + "autolith new --detached")
        run(f"${pkgs.python3}/bin/python ${./acp.py} {ssh}autolith acp", timeout=120)
        run("systemctl stop autolith")
        run(oneshot + "autolith status", expected=1)
        run("systemctl is-active autolith", expected=3)
        run("systemctl start autolith")
        run("systemctl kill --kill-whom=all -s KILL autolith")
        machine.wait_until_succeeds("timeout --kill-after=5 10 bash -euo pipefail -c 'test $(systemctl show -p NRestarts --value autolith) -ge 1 && systemctl is-active autolith' </dev/null", timeout=180)
        run(oneshot + "'echo durable > marker'")
        run("restic -r /repo --insecure-no-password init")
        run("systemctl start restic-backups-autolith")
        machine.wait_for_unit("autolith.service", timeout=180)
        run("restic -r /repo --insecure-no-password restore latest --target /restore && grep durable /restore/persist/autolith/work/marker")
        run("touch /run/fail-backup")
        run("systemctl start restic-backups-autolith", expected=1)
        machine.wait_for_unit("autolith.service", timeout=180)
      '';
    }
