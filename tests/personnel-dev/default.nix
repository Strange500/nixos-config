{pkgs}: let
  fixture = pkgs.runCommand "public-test-snapshot" {} ''
    cp -r ${./fixture} "$out"
    chmod u+w "$out"
    mkdir "$out/.git"
    touch "$out/.env" "$out/.gitattributes"
  '';
  client = "${pkgs.python3}/bin/python -IB ${./client.py}";
in
  pkgs.testers.runNixOSTest {
    name = "personnel-dev";
    nodes.machine = {
      imports = [
        (import ../../modules/server/misc/personnel-dev {
          source = fixture;
          revision = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
        })
      ];
      users.groups.open-webui = {};
      users.users.open-webui = {
        group = "open-webui";
        isSystemUser = true;
      };
      systemd.services."personnel-dev@".environment.PERSONNEL_CANARY = "fixture";
      virtualisation.memorySize = 1536;
    };
    testScript = ''
      machine.start()
      machine.wait_for_unit("personnel-dev.socket")
      machine.succeed("test $(stat -c %a:%U:%G /run/personnel-dev.sock) = 660:root:open-webui")
      machine.succeed("su -s /bin/sh nobody -c '${client} denied'")
      machine.succeed("mkdir /run/personnel-dev-sibling && touch /run/personnel-dev-sibling/keep")
      machine.succeed("su -s /bin/sh open-webui -c '${client}'")
      machine.wait_until_succeeds("test -z \"$(find /run -maxdepth 1 -type d -name 'personnel-dev-*' ! -name personnel-dev-sibling -print -quit)\"")
      machine.succeed("test -e /run/personnel-dev-sibling/keep")
    '';
  }
