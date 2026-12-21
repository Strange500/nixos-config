{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  cfg = config.qgroget.server.autolith;
  package = inputs.autolith.packages.${pkgs.stdenv.hostPlatform.system}.autolith-headless;
  home = "/persist/autolith";
  work = "${home}/work";
  env = {
    HOME = home;
    XDG_CONFIG_HOME = "${home}/.config";
    XDG_DATA_HOME = "${home}/.local/share";
    XDG_STATE_HOME = "${home}/.local/state";
    XDG_CACHE_HOME = "${home}/.cache";
  };
  # sshd runs the login shell even for a remote command. Skip all rc files.
  shell = pkgs.writeShellScriptBin "autolith-shell" ''
    set -eu
    umask 077
    if ! ${ctl} is-active --quiet autolith.service; then
      echo "Autolith is offline or undergoing maintenance" >&2
      exit 1
    fi
    ${lib.toShellVars env}
    export ${lib.concatStringsSep " " (builtins.attrNames env)}
    export PATH=${lib.makeBinPath [package pkgs.git pkgs.coreutils]}:/run/current-system/sw/bin
    cd ${work}
    exec ${pkgs.bashInteractive}/bin/bash --noprofile --norc "$@"
  '';
  ctl = "${pkgs.systemd}/bin/systemctl";
  marker = "/run/autolith-backup-resume";
in {
  options.qgroget.server.autolith.enable = lib.mkEnableOption "Autolith over SSH";

  config = lib.mkIf cfg.enable {
    users.groups.autolith = {};
    users.users.autolith = {
      isNormalUser = true;
      group = "autolith";
      inherit home;
      createHome = true;
      homeMode = "0700";
      shell = shell // {shellPath = "/bin/autolith-shell";};
      openssh.authorizedKeys.keys =
        map (key: ''from="100.64.0.0/10,fd7a:115c:a1e0::/48",restrict,pty ${key}'')
        config.users.users.${config.qgroget.user.username}.openssh.authorizedKeys.keys;
    };

    systemd.tmpfiles.rules =
      map (dir: "d ${dir} 0700 autolith autolith -")
      ([work "${home}/.local"] ++ builtins.attrValues env);

    systemd.services.autolith = {
      description = "Autolith world server";
      wantedBy = ["multi-user.target"];
      unitConfig.RequiresMountsFor = home;
      environment = env;
      path = [pkgs.git pkgs.coreutils "/run/current-system/sw"];
      serviceConfig = {
        User = "autolith";
        Group = "autolith";
        WorkingDirectory = work;
        UMask = "0077";
        NoNewPrivileges = true;
        # start waits for a connection. autolithd needs a private startup ticket.
        Type = "forking";
        GuessMainPID = false;
        ExitType = "cgroup";
        ExecStart = "${package}/bin/autolith start";
        ExecStop = "${package}/bin/autolith stop";
        Restart = "always";
        RestartSec = 5;
        TimeoutStartSec = 180;
        TimeoutStopSec = 120;
      };
    };

    qgroget.backups.autolith = {
      paths = [home];
      exclude = [env.XDG_CACHE_HOME];
    };

    # Run even for a direct backup. '+' only elevates these two fixed hooks.
    systemd.services.restic-backups-autolith.serviceConfig = {
      ExecStartPre = lib.mkBefore [
        "+${pkgs.writeShellScript "autolith-quiesce" ''
          set -eu
          if ${ctl} is-active --quiet autolith.service; then
            ${pkgs.coreutils}/bin/touch ${marker}
            ${ctl} stop autolith.service
          fi
          ! ${ctl} is-active --quiet autolith.service || exit 1
        ''}"
      ];
      ExecStopPost = lib.mkAfter [
        "+${pkgs.writeShellScript "autolith-resume" ''
          set -eu
          if test -f ${marker}; then
            ${ctl} start autolith.service
            ${pkgs.coreutils}/bin/rm -f ${marker}
          fi
        ''}"
      ];
    };
  };
}
