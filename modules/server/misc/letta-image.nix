{pkgs}: let
  version = "0.34.12";
  # Official self-contained Linux distribution of Letta Code (CLI + Node).
  wheel = pkgs.fetchurl {
    url = "https://files.pythonhosted.org/packages/c7/b1/5368f201c4461e8ee076c72b3df09ff305666e9aa243492529abb2f4d4a1/letta-${version}-py3-none-manylinux_2_28_x86_64.whl";
    hash = "sha256-+YwWNDmVxGpQR97tfxMUvTr/mv/Wm4wuEFrkVLbRiyQ=";
  };
  payload = pkgs.runCommand "letta-code-${version}" {
    nativeBuildInputs = [pkgs.unzip pkgs.patchelf];
  } ''
    unzip -q ${wheel} 'letta_code/_payload/*'
    mv letta_code/_payload "$out"
    # Letta 0.34.12 omits the installation ID required by ChatGPT OAuth.
    # Also keep legacy Codex token responses out of error messages.
    substituteInPlace "$out/app/letta.js" --replace-fail 'const credential = await oauth.login(interaction);' 'if (providerId2 === "openai") await settingsManager.initialize(); const credential = await oauth.login(interaction, providerId2 === "openai" ? { getDeviceId: () => settingsManager.getOrCreateDeviceId() } : undefined);'
    substituteInPlace "$out/app/letta.js" --replace-fail 'OpenAI Codex token ''${operation} response missing fields: ''${JSON.stringify(json)}' 'OpenAI Codex token ''${operation} response missing fields'
    substituteInPlace "$out/app/letta.js" --replace-fail 'OpenAI Codex token ''${operation} failed (''${response.status}): ''${text || response.statusText}' 'OpenAI Codex token ''${operation} failed (''${response.status})'
    patchelf --set-interpreter ${pkgs.stdenv.cc.bintools.dynamicLinker} \
      --set-rpath ${pkgs.stdenv.cc.cc.lib}/lib "$out/bin/node"
  '';
  letta = pkgs.writeShellScriptBin "letta" ''
    set -eu
    umask 077
    # The server already normalized the key for CLI calls from agent tools.
    # Local administration and subscription providers need no OpenRouter key.
    if [ -z "''${OPENROUTER_API_KEY:-}" ] && [ -n "''${OPENAI_API_KEY:-}" ]; then
      export OPENROUTER_API_KEY="$OPENAI_API_KEY"
    fi
    unset OPENAI_API_KEY
    exec ${payload}/bin/node ${payload}/app/letta.js --backend local "$@"
  '';
  start = pkgs.writeShellScript "letta-start" ''
    set -euo pipefail
    umask 077
    if [ ! -s "$HOME/agent-id" ]; then
      id=$(letta agents list --name Personnel | jq -er '.items | if length > 1 then error("Ambiguous agent") else .[0].id // "" end')
      if [ -z "$id" ]; then
        if [ -z "''${OPENROUTER_API_KEY:-}" ] && [ -z "''${OPENAI_API_KEY:-}" ]; then
          echo "Creating Personnel with the initial model requires OpenRouter" >&2
          exit 1
        fi
        id=$(letta agents create --name Personnel --pinned --model openrouter/z-ai/glm-4.7-flash | jq -er .id)
      fi
      echo "$id" > "$HOME/agent-id.tmp"
      mv "$HOME/agent-id.tmp" "$HOME/agent-id"
    fi
    exec letta server --listen ws://0.0.0.0:4500 --openai-api \
      --ws-auth capability-token --ws-token-file /run/letta-token
  '';
  personal = pkgs.writeShellScriptBin "personnel" ''
    set -eu
    exec letta --agent "$(cat "$HOME/agent-id")" "$@"
  '';
in
  pkgs.dockerTools.buildLayeredImage {
    name = "letta-code";
    tag = version;
    contents = with pkgs; [
      letta personal bashInteractive coreutils gitMinimal jq ripgrep gnugrep gnused
      dockerTools.caCertificates dockerTools.usrBinEnv
    ];
    extraCommands = ''
      mkdir -p tmp etc
      chmod 1777 tmp
      echo 'letta:x:10001:10001:Letta:/data:/bin/bash' > etc/passwd
      echo 'letta:x:10001:' > etc/group
    '';
    config = {
      Cmd = ["${start}"];
      WorkingDir = "/data";
      Env = [
        "HOME=/data"
        "PATH=/bin:${pkgs.lib.makeBinPath [payload pkgs.gnugrep pkgs.gnused]}"
        "LETTA_CODE_DISTRIBUTION=pypi"
        "DO_NOT_TRACK=1"
      ];
    };
  }
