{pkgs, cubeConfig}:
pkgs.testers.runNixOSTest {
  name = "cube-management-access";
  nodes.machine = {lib, ...}: {
    # Exercise the effective Cube policy without its desktop/gaming closure.
    users.users.hermes = {
      inherit (cubeConfig.users.users.hermes) isNormalUser hashedPassword extraGroups openssh;
    };
    security.sudo.extraRules = cubeConfig.security.sudo.extraRules;
    services.openssh = {
      enable = true;
      inherit (cubeConfig.services.openssh) settings hostKeys;
      # This value already contains NixOS's generated preamble. Do not append
      # a second one (duplicate ports, host keys and subsystem definitions).
      extraConfig = lib.mkForce cubeConfig.services.openssh.extraConfig;
    };
    # Harmless fixture: a real Comin restart would deploy a host, which this
    # permissions test must never do. Assert the privileged effect via a marker.
    systemd.services.comin = {
      serviceConfig.Type = "oneshot";
      script = ''
        echo restarted >> /run/comin-restarts
      '';
    };
  };
  testScript = ''
    machine.start()
    machine.wait_for_unit("sshd.service")
    machine.succeed("su -s /bin/sh hermes -c 'sudo -n /run/current-system/sw/bin/systemctl restart comin.service'")
    machine.succeed("test $(wc -l < /run/comin-restarts) = 1")
    # Inspect reboot permission, never actually reboot the test runner.
    machine.succeed("su -s /bin/sh hermes -c 'sudo -n -l /run/current-system/sw/bin/systemctl reboot'")
    for command in [
        "/run/current-system/sw/bin/systemctl restart sshd.service",
        "/run/current-system/sw/bin/systemctl restart comin.service sshd.service",
        "/run/current-system/sw/bin/systemctl reboot --force",
        "/run/current-system/sw/bin/systemctl edit comin.service",
        "/run/current-system/sw/bin/journalctl",
        "/run/current-system/sw/bin/sh",
    ]:
        machine.fail(f"su -s /bin/sh hermes -c 'sudo -n -l {command}'")
    machine.fail("su -s /bin/sh hermes -c 'sudo -n -u nobody /run/current-system/sw/bin/systemctl restart comin.service'")
    machine.fail("su -s /bin/sh hermes -c 'sudo -n SYSTEMD_EDITOR=/bin/sh /run/current-system/sw/bin/systemctl restart comin.service'")
    machine.succeed("test $(wc -l < /run/comin-restarts) = 1")
    machine.succeed("logger -t cube-access-test readable-without-root")
    machine.wait_until_succeeds("su -s /bin/sh hermes -c 'journalctl --no-pager -t cube-access-test | grep readable-without-root'")
    effective_ssh = machine.succeed("sshd -G -T -f /etc/ssh/sshd_config -C user=hermes,host=localhost,addr=127.0.0.1,laddr=127.0.0.1,lport=22")
    assert "authenticationmethods publickey" in effective_ssh.lower().splitlines(), effective_ssh
  '';
}
