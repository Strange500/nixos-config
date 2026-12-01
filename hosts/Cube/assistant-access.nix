{config, ...}: {
  # Cube only: reuse the assistant identity already provisioned on Server.
  # System changes still go through a nixos-config PR and Comin's main remote.
  users.users.hermes = {
    isNormalUser = true;
    description = "Hermes assistant (Cube management)";
    hashedPassword = "!";
    extraGroups = ["systemd-journal"];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJNOmRynM+21pbOfNV+di0ZuYzzz0SptYG212pqsm5ZW hermes-agent@qgroget.com"
    ];
  };

  services.openssh = {
    settings.AllowUsers = ["hermes"];
    extraConfig = ''
      Match User hermes
        AuthenticationMethods publickey
      Match all
    '';
  };

  assertions = [
    {
      assertion = config.services.comin.enable;
      message = "Cube assistant management requires the existing Comin deployment service.";
    }
  ];

  # Exact arguments, root only, no environment injection. In particular, do NOT
  # grant nixos-rebuild (arbitrary flakes are root code), a shell, wheel, podman,
  # trusted-users, or wildcard systemctl/journalctl commands with root pagers.
  security.sudo.extraRules = [
    {
      users = ["hermes"];
      runAs = "root:root";
      commands = [
        {
          command = "/run/current-system/sw/bin/systemctl restart comin.service";
          options = ["NOPASSWD" "NOSETENV"];
        }
        {
          command = "/run/current-system/sw/bin/systemctl reboot";
          options = ["NOPASSWD" "NOSETENV"];
        }
      ];
    }
  ];
}
