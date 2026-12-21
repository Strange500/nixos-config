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
            serviceConfig.Type = "oneshot";
            script = ''
              if systemctl is-active --quiet autolith; then exit 1; fi
              test ! -e /run/fail-backup || exit 1
              ${pkgs.restic}/bin/restic -r /repo --insecure-no-password backup /persist/autolith
            '';
          };
        };
      };
      testScript = ''
        import json
        machine.wait_for_unit("autolith.service")
        machine.wait_for_unit("sshd.service")
        machine.succeed("ssh-keygen -q -t ed25519 -N \"\" -f /root/id && cp /root/id.pub /etc/ssh/test-autolith.pub")
        ssh = "ssh -T -i /root/id -o StrictHostKeyChecking=accept-new -o BatchMode=yes autolith@localhost "
        machine.succeed(ssh + "autolith status")
        machine.succeed(ssh + "autolith new --detached")
        request = json.dumps(dict(jsonrpc="2.0", id=1, method="initialize",
                                  params=dict(protocolVersion=1, clientCapabilities={})))
        result = machine.succeed(f"echo '{request}' | timeout 120 {ssh}autolith acp")
        response = json.loads(result)
        assert response["id"] == 1 and response["result"]["protocolVersion"] == 1
        machine.succeed("systemctl stop autolith")
        machine.fail(ssh + "autolith status")
        machine.fail("systemctl is-active autolith")
        machine.succeed("systemctl start autolith")
        machine.succeed("systemctl kill -s KILL autolith")
        machine.wait_until_succeeds("test $(systemctl show -p NRestarts --value autolith) -ge 1 && systemctl is-active autolith")
        machine.succeed(ssh + "'echo durable > marker'")
        machine.succeed("restic -r /repo --insecure-no-password init")
        machine.succeed("systemctl start restic-backups-autolith")
        machine.wait_for_unit("autolith.service")
        machine.succeed("restic -r /repo --insecure-no-password restore latest --target /restore && grep durable /restore/persist/autolith/work/marker")
        machine.succeed("touch /run/fail-backup")
        machine.fail("systemctl start restic-backups-autolith")
        machine.wait_for_unit("autolith.service")
      '';
    }
