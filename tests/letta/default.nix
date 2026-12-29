{pkgs, serverConfig}: let
  cfg = serverConfig.services.open-webui;
  native = cfg.environment.PERSONNEL_NATIVE == "1";
  bridge = import ../../modules/server/misc/letta-bridge/source.nix {inherit pkgs;};
  python = pkgs.python3.withPackages (ps: [ps.aiohttp]);
in
  assert cfg.host == "127.0.0.1" && !cfg.openFirewall;
  assert cfg.environment.DEFAULT_MODELS == (if native then "personnel.default" else "Personnel");
  assert cfg.environment.ENABLE_OPENAI_API == (if native then "False" else "True");
  assert builtins.elem cfg.stateDir serverConfig.qgroget.backups.open-webui.paths;
    pkgs.runCommand "letta-websocket-tests" {} ''
      export PYTHONPATH=${bridge}
      ${python}/bin/python -B ${bridge}/tests/test_pipe.py -v
      touch $out
    ''
