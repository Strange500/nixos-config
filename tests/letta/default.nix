{
  inputs,
  system,
  serverConfig,
  ...
}: let
  cfg = serverConfig.services.open-webui;
  native = cfg.environment.PERSONNEL_NATIVE == "1";
  bridge = inputs.open-webui-letta-code;
  source = "${bridge.packages.${system}.default}/share/open-webui-letta-code";
in
  assert cfg.environment.PERSONNEL_PIPE == "${source}/pipe.py";
  assert cfg.environment.PERSONNEL_REGISTER == "${source}/register.py";
  assert !native || cfg.environment.PERSONNEL_RESEARCH == "1";
  assert builtins.any (
    mount: builtins.match ".+:/data/[.]letta/agents/personnel-research[.]md:ro" mount != null
  ) serverConfig.virtualisation.quadlet.containers.letta.containerConfig.volumes;
  assert cfg.host == "127.0.0.1" && !cfg.openFirewall;
  assert cfg.environment.DEFAULT_MODELS == (if native then "personnel.default" else "Personnel");
  assert cfg.environment.ENABLE_OPENAI_API == (if native then "False" else "True");
  assert builtins.elem cfg.stateDir serverConfig.qgroget.backups.open-webui.paths;
    bridge.checks.${system}.contract
