{
  pkgs,
  serverConfig
}: let
  cfg = serverConfig.services.open-webui;
  python = pkgs.python3.withPackages (ps: [ps.aiohttp]);
in
  assert cfg.host == "127.0.0.1" && !cfg.openFirewall;
  assert cfg.environment.DEFAULT_MODELS == "personnel.default";
  assert cfg.environment.ENABLE_OPENAI_API == "False";
  assert builtins.elem cfg.stateDir serverConfig.qgroget.backups.open-webui.paths;
    pkgs.runCommand "letta-websocket-tests" {} ''
      export PYTHONPATH=${../../modules/server/misc/letta-bridge}
      ${python}/bin/python -B ${./test_pipe.py} -v
      touch $out
    ''
