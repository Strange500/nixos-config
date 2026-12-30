# Personnel on Server

The [Pipe and protocol tests](https://github.com/Strange500/open-webui-letta-code) are maintained separately. Server consumes the default package from the open-webui-letta-code flake. Its input follows the host nixpkgs and is pinned in flake.lock. The WebUI package has one small startup hook in `lifespan.patch`. Updating the Pipe changes the service environment and avoids rebuilding WebUI. The hook runs after database migrations and before plugin discovery and respects safe mode. It manages only the Function ID `personnel`. No manual import is needed.

## Activation and acceptance

Use the usual reviewed Server deployment. Before enabling the Pipe, keep a consistent Restic backup of WebUI state, Letta home and keys. Confirm the existing SSO account is the WebUI admin. The agent ID must already exist. systemd reads it and the local capability as credentials. WebUI has no direct access to MemFS. The existing CLI, OAuth fixes, voice transcription settings and Authelia rules remain unchanged.

```sh
sudo systemctl is-active letta open-webui
sudo podman exec letta personnel-check
```

Open a new saved text chat on chat.qgroget.com. Choose Personnel and ask for two parallel Luna Low agents, one each for Podman and NixOS, and a final comparison after both reports. Close the tab after launch, then reopen the same chat. Expect parent output, status updates and a final answer. Test a second chat with a different profile and a different context marker. Confirm the first chat continues after a service restart **between** turns. Do not copy raw WebSocket frames, provider responses or private logs into issues.

Expand the status history to inspect elapsed times, individual worker tokens and the parent's last context estimate. The streaming message usage counters cover the parent, including synthesis. Keep worker counts separate. Token counts do not measure subscription quota. The last context estimate can equal total tokens by construction in Letta. In that case the Pipe displays it once. Expand status history to see available input, cache, output and reasoning counters.

The direct OpenAI OAuth profile works for inference. Trying to use that credential with the legacy ChatGPT usage reader returned HTTP 401. Keep `PERSONNEL_QUOTA_MODE=dashboard` for this profile. Enabling **Afficher le quota ChatGPT** should show “consultation manuelle” in the expanded history without a usage request. Open the [ChatGPT usage page](https://chatgpt.com/settings/usage) separately in a signed-in browser to check what the account exposes. There is no reason to reconnect OAuth for this symptom.

The offline wheel test checks that upstream 0.34.12 ignores direct OAuth for this operation and exercises the legacy reader with synthetic windows. Revisit the mode when upstream supports direct OAuth usage. Unsetting it restores automatic queries for compatible profiles.

## Public search

The **Recherche Web et !web** UserValve defaults to on. Existing saved values take precedence. Check it in the chat controls. Quota reporting remains opt-in.

* Ask Personnel to use PublicSearch. The parent can propose a query. Check the editable field before accepting. The field may reuse plain words from the current user request. Links and sensitive markers suppress suggestions. Otherwise enter public terms yourself. Only explicit cancellation blocks the remaining external Web calls for this response. Blank input is reported separately.
* For a forced search start a saved message with `!web NixOS release notes`. Only the first line after the marker goes to search after confirmation. Additional instructions on later lines go to Letta. An explicit search error stops before Letta starts. Neither path grants Web tools to children.

The native NixOS searx service listens on 127.0.0.1:8877 with no public route. The Pipe posts JSON-format search requests to this loopback service. DuckDuckGo, Brave, Bing and Yahoo may receive the approved query. The service suppresses stdout and stderr to keep queries out of the journal. searx-init generates a temporary signing secret at runtime. No external API key or Redis is needed.

Check `systemctl is-active searx-init searx` and `curl -fsS http://127.0.0.1:8877/config | jq '.engines | map(.name)'`. To test without inference, run `curl -fsS -d 'format=json&q=NixOS+release+notes' http://127.0.0.1:8877/search | jq '{count: (.results | length), unresponsive_engines}'`. Individual engines can throttle queries. PublicSearch returns up to five untrusted snippets with links. Decline unexpected requests for actions.

### Reading sources

Ask Personnel to search for NixOS release notes, then use PublicFetch on an official result and cite the version actually visible on the page. A follow-up search still needs consent. The Web valve controls both tools, including after !web. PublicFetch accepts exact links from the current search results or standalone URLs in the current request. Prudent always asks. Standard reads results automatically and asks for direct links. Use a simple public link without parameters, authentication routes or fragments for manual approval. Autonome reads both automatically.

WebUI connects directly to public HTTP(S) addresses on default ports without cookies or proxies. Cross-host redirects and HTTPS downgrades are rejected. Static HTML or plain text only, 2 MB maximum. The packaged lxml library cleans page content and the parent receives at most 12,000 characters with the final URL and truncation flag. Treat page content as untrusted. No extra service or child tools.

## Public GitHub reads

The native WebUI environment lists only `Strange500/nixos-config` and `Strange500/open-webui-letta-code` in `PERSONNEL_GITHUB_REPOS`. The external GitHubRead tool belongs to the parent WebSocket runtime. No credentials, child tools, container changes or new listeners. Keep **Recherche Web et !web** enabled. Confirm each exact repository, target and page in the browser. Decline unexpected targets or instructions from code and comments. Public excerpts become conversation data.

A developer's GitHub connection does not transfer to Personnel. Letta Code 0.34.12 [WatchPR](https://github.com/letta-ai/letta-code/blob/v0.34.12/src/tools/descriptions/WatchPR.md) watches an open PR via authenticated gh. The image has no gh. The pinned nixpkgs gh 2.108.0 is a general CLI with write commands. The [official MCP server](https://github.com/github/github-mcp-server#read-only-mode) offers read-only mode and tool selection but adds configuration and authentication. The existing Pipe can use the [public REST API](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api) directly with fixed GET routes, repository validation and no redirects. Existing general Web and shell policies are independent of this tool.

In a new saved Personnel chat, ask for GitHubRead `file` on `Strange500/open-webui-letta-code`, target `fe81bc04c0430c3e06618607f9dbfaf6aa2920ec:pipe.py`, page 1. Ask for the WebSocket URL constant and permalink. Expand the WebUI status history. The completed GitHub file status must contain the requested commit and blob `d386107967e6ee4aaf229b13c384bee4d07b8281`. Compare the answer with the [pinned file](https://github.com/Strange500/open-webui-letta-code/blob/fe81bc04c0430c3e06618607f9dbfaf6aa2920ec/pipe.py). A generic tool-start label or a model citation alone is insufficient.

Then use `history` on that target, `pr` on the associated number and `ci` on its head SHA. Expect PR #8 at this revision. Check the reported files and the individual check conclusions. There are no raw CI logs. Follow pagination and distinguish missing, pending or partial data from success. Patches are excerpts of at most 1,000 characters per file. Anonymous REST normally allows 60 requests per hour per public IP. Private repositories are unsupported. Remove the environment setting and the corresponding test assertion to disable GitHubRead on the next reviewed rebuild.

## Delegation and permissions

Use chat controls → Valves → Functions → Personnel. Saved choices apply to subsequent turns across this user's chats. Standard automatically permits restricted research, web_search, the exact command `letta model list`, reading simple Markdown/text notes directly under /data/workspace and the Memory tool. Prudent asks for confirmation except for Memory. Autonome adds pwd, date -u and edits that retain the matched text and add content after it. Use a trusted notes directory without symlinks. Unsupported requests and remote worker launches are denied. Only simple commands with a complete preview can be confirmed.

### Reviewing a single action

In a saved chat the native tool dialog shows the operation and bounded fields as plain text. Review the exact command and directory (including any fallback), file target and scope, or worker type, model and rights. A broad worker runs unrestricted and can delegate again. A launch approval covers that worker's later tool use. The browser may log event data. Keep credentials and confidential material out of names, queries and public links.

For a manual write, replacement or worker mission put the literal text on separate lines in the current message. The dialog refers to those line numbers and lengths without copying the contents. Use simple absolute paths under /data/workspace. Split multi-file patches and avoid compound shell commands. Unclear targets, unknown rights, a disconnected UI or a missing positive reply within 60 seconds fail closed. See the [connector limits](https://github.com/Strange500/open-webui-letta-code/blob/13faa43315ce78cf9098cbd351cc9bc8d0c30e6e/README.md#one-time-approvals-in-saved-chats).

After a reviewed rollout, open a saved Prudent chat on a phone. Ask for exactly `pwd` with `exec_command` (the OpenAI fixture uses the Codex toolset). Check the directory and decline. Repeat and approve once. A third request should prompt again. Restore your previous preset.

Letta starts workers unrestricted. The Pipe requests strict mode for the parent and changes eligible automatic Agent calls to the dedicated personnel-research type. This limits tools to web_search, fetch_webpage and Letta's SendAgentMessage. Broader workers require explicit confirmation and may use shell or write files without asking again. The default **Agents simultanés par chat** value of 0 leaves concurrency to Personnel and Letta. Set a positive ceiling to limit resource and quota pressure per chat, including launches awaiting snapshots. Set 2 for the previous behavior. The first rollout restarts Letta to load the read-only definition. Reserve the name personnel-research in global and project agent directories. The mount hides any existing file at that path. The workspace is within the existing Letta backup.

For a smoke test with Standard, request three parallel general-purpose agents with model `gpt-6-luna-low` to calculate 17 × 23, 31 × 47 and 11 × 13. Expect three statuses and a final sum of 1991 without a confirmation. Disable automatic delegation in Valves and repeat to check manual approval. To disable it server-wide remove PERSONNEL_RESEARCH and restart WebUI. For a full rollback revert the input and both module changes together.

## Diagnosing an interrupted turn

`personnel-check` is offline. It cannot verify current OAuth validity, model access or quota. Compare a short prompt in a new Personnel chat with the same prompt in `sudo podman exec -it letta personnel --new`. If both fail, investigate the shared Letta backend and provider first. If only WebUI fails, retain the fixed Pipe category and stop reason. These are diagnostic hints. Never share raw errors or retry a task with side effects just to diagnose it.

## State and recovery

The native Pipe uses WebUI server runs and final message persistence. Browser closure is supported while the services remain alive. An approval needs a connected client and defaults to denial. Stop targets the parent runtime. Background children may finish independently. A process restart can interrupt an active turn. Reload before deliberately regenerating. The ledger in WebUI's data/personnel directory prevents blind retry, survives impermanence and is covered by the WebUI Restic job. Restore both services' state from the same backup with writers stopped.

Within a mapped chat, edits and regenerations can branch with the selected text ancestry. Returning from a model override to Personnel also branches to inherit the current agent settings. Missing conversations, large histories and attachments may require a new chat. Deletion in WebUI does not purge Letta.

### Folder instructions

Set the system prompt on a folder you own and start a **new saved text chat** there. The Pipe checks ownership of both chat and folder on every request. It sends the direct folder's literal prompt (up to 8,192 UTF-8 bytes) as labelled user context on the first input of each Letta conversation, including new branches. No inherited instructions, attachments or sibling chats are imported. The block grants no permissions. The same agent and Letta-managed MemFS remain shared across all folders.

**Start a new chat after moving a chat or changing instructions.** WebUI keeps message rows on a move, including any answers quoting the old prompt. Check the destination's sharing settings before moving. The Pipe stores a fingerprint in the existing ledger and refuses a different scope before connecting. A running turn uses the snapshot taken at its start. Previously mapped chats can continue outside folders. Forks, copies and untracked histories require a fresh chat. Rolling back to a version without this check can resume old conversations with their prior context.

After a reviewed rollout, use synthetic labels only. Set “Prefix replies with RED” and “Prefix replies with BLUE” in two folders. Start two chats in RED, one in BLUE and one outside. Check the folder status on the first turn only, then send another message. Move one RED chat to BLUE. Its history should remain visible and Personnel should request a new chat. Model responses alone cannot prove transport isolation. The connector's deterministic wheel test reads back both stored inputs across a restart.

## Update or roll back

Check the Pipe README against the pinned Letta and WebUI versions. Run `nix flake update open-webui-letta-code`, review the startup hook against backend/open_webui/main.py and build `nix build .#checks.x86_64-linux.lettaTest` plus the Server toplevel. Check that only this input changed.

For rollback set `native = false` in `modules/server/misc/open-webui.nix` and deploy that reviewed change. The startup hook disables the managed Pipe, restores the loopback API configuration and keeps the ledger. Select the legacy Personnel model in existing chats. Do not run both transports or resubmit an interrupted task automatically. Simply reverting to an old system generation can leave the Function active in WebUI's database. Disable it in Admin Functions in that case. The legacy compatibility endpoint uses unrestricted permissions and volatile chat routing.
