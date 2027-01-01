{
  config,
  lib,
  ...
}: let
  cfg = config.qgroget.server.personnel;
  inherit (lib) mkOption types;
  handle = types.strMatching "[A-Za-z0-9][A-Za-z0-9_.-]{0,62}/[A-Za-z0-9][A-Za-z0-9_.:/+-]{0,143}";
  profileType = types.submodule {
    options = {
      label = mkOption {
        type = types.nonEmptyStr;
        description = "Public profile label for the WebUI model picker.";
      };
      id = mkOption {
        type = types.strMatching "[A-Za-z0-9][A-Za-z0-9_./:+-]{0,143}";
        description = "Exact model ID in the local Letta catalog.";
      };
      handle = mkOption {
        type = handle;
        description = "Exact provider/model handle returned by Letta.";
      };
      effort = mkOption {
        type = types.enum ["" "none" "minimal" "low" "medium" "high" "xhigh" "max" "ultra"];
        default = "";
        description = "Expected reasoning effort. An empty value requires an unset effort.";
      };
    };
  };
  profileNames = builtins.attrNames cfg.models;
  reserved = [
    "default"
    "acp"
    "gpt-6-luna-low"
    "gpt-6.1-sol-medium"
    "gpt-6-astra-low"
    "gpt-6-astra-medium"
  ];
in {
  options.qgroget.server.personnel = {
    harness = mkOption {
      type = types.enum ["letta" "acp"];
      default = "letta";
      description = "Engine serving personnel.default. ACP requires an isolated local service.";
    };
    builtins = mkOption {
      type = types.bool;
      default = true;
      description = "Advertise the four original OpenAI profile overrides.";
    };
    defaultHandle = mkOption {
      type = types.nullOr handle;
      default = null;
      description = "Require this inherited Letta model. Null keeps the legacy OpenAI check.";
    };
    models = mkOption {
      type = types.attrsOf profileType;
      default = {};
      description = "Additional non-secret local catalog entries indexed by WebUI slug.";
    };
    acpSocket = mkOption {
      type = types.nullOr (types.strMatching "/run/[A-Za-z0-9._/-]+");
      default = null;
      description = "Trusted ACP socket. In Letta mode this adds a separate ACP profile.";
    };
    acpLabel = mkOption {
      type = types.nonEmptyStr;
      default = "Agent ACP";
      description = "Public label. Change it when replacing the service behind the socket.";
    };
  };

  config.assertions = [
    {
      assertion = cfg.harness != "acp" || cfg.acpSocket != null;
      message = "Personnel needs an explicit acpSocket in ACP mode.";
    }
    {
      assertion = builtins.length profileNames <= 24
        && lib.all (name: builtins.match "[a-z][a-z0-9_-]{0,47}" name != null
          && !(builtins.elem name reserved)) profileNames;
      message = "Personnel needs at most 24 distinct nonreserved profile slugs.";
    }
    {
      assertion = cfg.acpSocket == null || (!(lib.hasInfix ".." cfg.acpSocket)
        && builtins.stringLength cfg.acpSocket <= 107);
      message = "Use an absolute, short ACP socket under /run without traversal.";
    }
  ];
}
