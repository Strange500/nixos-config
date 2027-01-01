{
  inputs,
  system,
  serverConfig,
  ...
}: let
  pkgs = inputs.nixpkgs.legacyPackages.${system};
  cfg = serverConfig.services.open-webui;
  runtime = serverConfig.qgroget.server.personnel;
  search = serverConfig.services.searx;
  native = cfg.environment.PERSONNEL_NATIVE == "1";
  bridge = inputs.open-webui-letta-code;
  source = "${bridge.packages.${system}.default}/share/open-webui-letta-code";
in
  assert cfg.environment.PERSONNEL_PIPE == "${source}/pipe.py";
  assert cfg.environment.PERSONNEL_REGISTER == "${source}/register.py";
  assert !native || cfg.environment.PERSONNEL_PDF_WORKER == "${source}/read-pdf";
  assert !native || cfg.environment.PERSONNEL_HARNESS == runtime.harness;
  assert !native || cfg.environment.PERSONNEL_MODELS == builtins.toJSON runtime.models;
  assert !native || (cfg.environment.PERSONNEL_ACP_SOCKET or null) == runtime.acpSocket;
  assert !native || (cfg.environment.PERSONNEL_DEFAULT_HANDLE or null) == runtime.defaultHandle;
  assert !native || cfg.environment.PERSONNEL_RESEARCH == "1";
  assert !native || cfg.environment.PERSONNEL_DEV_REVISION == bridge.rev;
  assert !native || cfg.environment.PERSONNEL_DEV_SOCKET == "/run/personnel-dev.sock";
  assert !native || serverConfig.systemd.sockets.personnel-dev.socketConfig.MaxConnections == 2;
  assert !native || serverConfig.systemd.services."personnel-dev@".serviceConfig.PrivateNetwork;
  assert !(builtins.any (mount: builtins.match ".*personnel-dev.*" mount != null)
    serverConfig.virtualisation.quadlet.containers.letta.containerConfig.volumes);
  assert (cfg.environment.PERSONNEL_GITHUB_REPOS or "") ==
    (if native then "Strange500/nixos-config Strange500/open-webui-letta-code" else "");
  assert builtins.any (
    mount: builtins.match ".+:/data/[.]letta/agents/personnel-research[.]md:ro" mount != null
  ) serverConfig.virtualisation.quadlet.containers.letta.containerConfig.volumes;
  assert search.enable && !search.openFirewall && search.settings.server.bind_address == "127.0.0.1";
  assert builtins.elem "json" search.settings.search.formats;
  assert !native || cfg.environment.PERSONNEL_SEARXNG_PORT == toString search.settings.server.port;
  assert cfg.host == "127.0.0.1" && !cfg.openFirewall;
  assert cfg.environment.DEFAULT_MODELS == (if native then "personnel.default" else "Personnel");
  assert cfg.environment.ENABLE_OPENAI_API == (if native then "False" else "True");
  assert builtins.elem cfg.stateDir serverConfig.qgroget.backups.open-webui.paths;
    pkgs.runCommand "letta-personnel-contract" {
      nativeBuildInputs = [pkgs.gitMinimal];
      PERSONNEL_DEV_TEST_WORKER = ../../modules/server/misc/personnel-dev/worker.py;
    } ''
      test -e ${bridge.checks.${system}.contract}
      ${pkgs.python3}/bin/python -IB ${./.}/test_acceptance.py -v
      ${pkgs.python3}/bin/python -IB ${../personnel-dev/test_batch.py} -v
      touch "$out"
    ''
