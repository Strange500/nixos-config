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
    # In 0.34.12 the local usage reader only recognizes legacy Codex aliases.
    # Use the same OAuth implementation as inference for the openai profile.
    substituteInPlace "$out/app/letta.js" \
      --replace-fail 'return [LOCAL_CHATGPT_PROVIDER_NAME, OPENAI_CODEX_OAUTH_PROVIDER_ID];' 'return ["openai", LOCAL_CHATGPT_PROVIDER_NAME, OPENAI_CODEX_OAUTH_PROVIDER_ID];' \
      --replace-fail 'record3.provider_type === "chatgpt_oauth" || record3.provider_type === OPENAI_CODEX_OAUTH_PROVIDER_ID' '(record3.name === "openai" && record3.provider_type === "openai") || record3.provider_type === "chatgpt_oauth" || record3.provider_type === OPENAI_CODEX_OAUTH_PROVIDER_ID' \
      --replace-fail 'providerId: OPENAI_CODEX_OAUTH_PROVIDER_ID,' 'providerId: record3.provider_type === "openai" ? "openai" : OPENAI_CODEX_OAUTH_PROVIDER_ID,'
    patchelf --set-interpreter ${pkgs.stdenv.cc.bintools.dynamicLinker} \
      --set-rpath ${pkgs.stdenv.cc.cc.lib}/lib "$out/bin/node"
    # Exercise the actual bundled usage reader with a disposable store and mock fetch.
    grep -Fxq 'await init_src5().then(() => exports_src2);' "$out/app/letta.js"
    sed '/^await init_src5().then/,$d' "$out/app/letta.js" > check.mjs
    cat ${../../../tests/letta/quota.js} >> check.mjs
    ln -s "$out/app/node_modules" node_modules
    HOME="$TMPDIR" DO_NOT_TRACK=1 "$out/bin/node" check.mjs
  '';
  letta = pkgs.writeShellScriptBin "letta" ''
    set -eu
    umask 077
    unset OPENAI_API_KEY OPENROUTER_API_KEY
    exec ${payload}/bin/node ${payload}/app/letta.js --backend local "$@"
  '';
  start = pkgs.writeShellScript "letta-start" ''
    set -euo pipefail
    umask 077
    if [ ! -s "$HOME/agent-id" ]; then
      id=$(letta agents list --name Personnel | jq -er '.items | if length > 1 then error("Ambiguous agent") else .[0].id // "" end')
      if [ -z "$id" ]; then
        id=$(letta agents create --name Personnel --pinned --model openai/gpt-6-astra | jq -er .id)
      fi
      echo "$id" > "$HOME/agent-id.tmp"
      mv "$HOME/agent-id.tmp" "$HOME/agent-id"
    fi
    exec letta server --listen ws://0.0.0.0:4500 --openai-api \
      --ws-auth capability-token --ws-token-file /run/letta-token
  '';
  check = pkgs.writeShellScriptBin "personnel-check" ''
    set -euo pipefail
    fail() { echo "$1" >&2; exit 1; }
    for key in OPENAI_API_KEY OPENROUTER_API_KEY; do
      if [[ -v "$key" ]]; then fail "Unexpected provider key in container"; fi
    done
    id=$(cat "$HOME/agent-id")
    root="$HOME/.letta/lc-local-backend"
    mem="$root/memfs/$id/memory"
    git -C "$mem" cat-file -e HEAD:MEMORY.md || fail "Missing MemFS v2 index"
    echo "MemFS $(git -C "$mem" rev-parse --short HEAD)"
    letta model get --agent "$id" 2>/dev/null | jq -er '
      select(.model | startswith("openai/")) |
      "OpenAI model configured, medium effort: \(.model_settings.reasoning_effort == "medium")"
    ' 2>/dev/null || fail "Check agent model or CLI"
    jq -e '
      [.providers[] | select(.auth.type == "api" and .auth.key != "not-needed")] as $keys |
      ($keys | length) == 0 and
      any(.providers[]; .auth.type == "oauth" and
        (.name == "openai" or .provider_type == "openai") and
        (.auth.access | strings | length > 0))
    ' "$root/providers/auth.json" >/dev/null 2>&1 || fail "Check OpenAI OAuth or stored API credentials"
    echo "OpenAI OAuth present, no stored API key detected (offline check)"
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
      letta personal check bashInteractive coreutils gitMinimal jq ripgrep gnugrep gnused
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
