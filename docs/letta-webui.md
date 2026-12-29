# Personnel on Server

The [Pipe and protocol tests](https://github.com/Strange500/open-webui-letta-code) are maintained separately. Server consumes the default package from the open-webui-letta-code flake. Its input follows the host nixpkgs and is pinned in flake.lock. The WebUI package has one small startup hook in `lifespan.patch`. Updating the Pipe changes the service environment and avoids rebuilding WebUI. The hook runs after database migrations and before plugin discovery and respects safe mode. It manages only the Function ID `personnel`. No manual import is needed.

## Activation and acceptance

Use the usual reviewed Server deployment. Before enabling the Pipe, keep a consistent Restic backup of WebUI state, Letta home and keys. Confirm the existing SSO account is the WebUI admin. The agent ID must already exist. systemd reads it and the local capability as credentials. WebUI has no direct access to MemFS. The existing CLI, OAuth fixes, voice transcription settings and Authelia rules remain unchanged.

```sh
sudo systemctl is-active letta open-webui
sudo podman exec letta personnel-check
```

Open a new saved text chat on chat.qgroget.com. Choose Personnel and ask for two parallel Luna Low agents, one each for Podman and NixOS, and a final comparison after both reports. Close the tab after launch, then reopen the same chat. Expect parent output, status updates and a final answer. Test a second chat with a different profile and a different context marker. Confirm the first chat continues after a service restart **between** turns. Do not copy raw WebSocket frames, provider responses or private logs into issues.

Check web search separately with a dated source and a verifiable URL. Letta lists web_search and fetch_webpage as server base tools. Their local execution is not established by the Agent test. No search service, API key or provider fallback is installed. Model availability and subscription quota must be checked live. The agent controls delegation and the two-worker preference.

## Diagnosing an interrupted turn

`personnel-check` is offline. It cannot verify current OAuth validity, model access or quota. Compare a short prompt in a new Personnel chat with the same prompt in `sudo podman exec -it letta personnel --new`. If both fail, investigate the shared Letta backend and provider first. If only WebUI fails, retain the fixed Pipe category and stop reason. These are diagnostic hints. Never share raw errors or retry a task with side effects just to diagnose it.

## State and recovery

The native Pipe uses WebUI server runs and final message persistence. Browser closure is supported while the services remain alive. An approval needs a connected client and defaults to denial. Stop targets the parent runtime. Background children may finish independently. A process restart can interrupt an active turn. Reload before deliberately regenerating. The ledger in WebUI's data/personnel directory prevents blind retry, survives impermanence and is covered by the WebUI Restic job. Restore both services' state from the same backup with writers stopped.

An existing chat's first native turn quotes the selected text ancestry once. Edits and regenerations branch safely. Returning from a model override to Personnel also branches to inherit the current agent settings. Missing conversations, large histories and attachments may require a new chat. Deletion in WebUI does not purge Letta.

## Update or roll back

Check the Pipe README against the pinned Letta and WebUI versions. Run `nix flake update open-webui-letta-code`, review the startup hook against backend/open_webui/main.py and build `nix build .#checks.x86_64-linux.lettaTest` plus the Server toplevel. Check that only this input changed.

For rollback set `native = false` in `modules/server/misc/open-webui.nix` and deploy that reviewed change. The startup hook disables the managed Pipe, restores the loopback API configuration and keeps the ledger. Select the legacy Personnel model in existing chats. Do not run both transports or resubmit an interrupted task automatically. Simply reverting to an old system generation can leave the Function active in WebUI's database. Disable it in Admin Functions in that case. The legacy compatibility endpoint uses unrestricted permissions and volatile chat routing.
