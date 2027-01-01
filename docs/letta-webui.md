# Personnel on Server

The [Pipe and protocol tests](https://github.com/Strange500/open-webui-letta-code) are maintained separately. Server consumes the default package from the open-webui-letta-code flake. Its input follows the host nixpkgs and is pinned in flake.lock. The WebUI package has a startup hook in `lifespan.patch`. Updating the Pipe changes the service environment and avoids rebuilding WebUI. The hook runs after database migrations and before plugin discovery and respects safe mode. It manages only the Function ID `personnel`. No manual import is needed.

For development without Server, run the [disposable Personnel lab](../tests/letta/README.md). Only [deployment acceptance](../PRODUCTION-ACCEPTANCE.md) needs the real installation.

## Runtime choices and acceptance

The default remains the local Letta agent. See [the connector](https://github.com/Strange500/open-webui-letta-code/pull/19) for the full capability table, retention and rollback. `qgroget.server.personnel` is declarative. It does not configure or install external providers or give WebUI access to their credentials.

To test a second harness, first provision a trusted, isolated ACP v1 service outside WebUI. It must expose newline-delimited JSON-RPC on a protected Unix socket, have an empty `/work`, and disable its own tools and unattended access. The client refuses permission requests. The server must enforce its own confinement. Once ready, these settings keep Letta and add a separate text profile.

```nix
qgroget.server.personnel = {
  acpSocket = "/run/personnel-acp/chat.sock";
  acpLabel = "Agent local";
};
```

With `harness = "acp";` only ACP serves Personnel. WebUI drops the Letta runtime credentials and service dependency. This does not uninstall the separate Letta container. Give each new provider a distinct socket or label and use a new saved chat. Every ACP request needs confirmation and replays previously approved branch text. No attachment, WebUI command execution by the model, or fallback to Letta. Remove ACP settings to go back to Letta.

For a separate Letta provider, configure it in Letta first. Replace the illustrative values below with exact catalog fields. The inherited handle must also match the actual default of the agent. Profile overrides change the model for a conversation. They do not authenticate the provider or move the agent's shared MemFS.

```nix
qgroget.server.personnel = {
  builtins = false;
  defaultHandle = "local/family/model-v2";
  models.local = {
    label = "Personnel local";
    id = "opaque-v2";
    handle = "local/family/model-v2";
    effort = "";
  };
};
```

Use a new owner chat in a disposable folder for the following checks after a reviewed switch.

1. Send `!aide`. Check the local command list and send `!etat` for the local configuration. No model or OAuth call is necessary. Use `!github` to see the public read syntax. ACP and Letta both support confirmed `!web` searches.
2. Send `!memo ajouter Atlas utilise NixOS.` and confirm. In a different chat under the same folder, check `!memo liste`. Outside that folder it must be absent. Use `!avec-memo Quel système utilise Atlas ?` and check the excerpts before transmission. This is a separate model session. The notebook is distinct from MemFS.
3. Send `!memo export`, then `!export notes.json 1`. Approve the new WebUI file and check the JSON. In a separate disposable folder, send `!memo importer` followed by the JSON. A second identical import should add zero notes. A response containing several code blocks can be saved as `!export travail.zip`. Deleting a note does not erase chats, files or backups. The SQLite notebook is stored in clear text under the existing private state directory.
4. Send `!lot [{"path":"pipe.py","old":"title: Personnel","new":"title: Personnel Demo"},{"path":"register.py","old":"Called in the WebUI lifespan","new":"Called during the WebUI lifespan"}]`. Check the revision and both replacements. Expect one test outcome and one diff for two files. Save with `!export correction.diff 1`. No GitHub publication.
5. Send `!pr` in a fresh Letta chat. Expect “Publication désactivée”. The simulated broker is excluded from the installed package.

For headless browser checks follow `E2E.md` in the locked connector checkout. The script needs a private Playwright session state from this owner. Never commit or copy that file into the Nix store. Running the test creates a saved chat. The optional model turn consumes quota.

When reverting to a connector without the local command filters, open fresh chats. Do not replay old notebook commands into the model. Restore the coordinated connector pin, PDF patch and worker as one change, retaining unrelated lock updates.


## Activation and acceptance

Use the usual reviewed Server deployment. Before enabling the Pipe, keep a consistent Restic backup of WebUI state, Letta home and keys. Confirm the existing SSO account is the WebUI admin. The agent ID must already exist. systemd reads it and the local capability as credentials. WebUI has no direct access to MemFS. The existing CLI, OAuth fixes, voice transcription settings and Authelia rules remain unchanged.

```sh
sudo systemctl is-active letta open-webui
sudo podman exec letta personnel-check
```

Open a new saved text chat on chat.qgroget.com. Choose Personnel and ask for two parallel Luna Low agents, one each for Podman and NixOS, and a final comparison after both reports. Close the tab after launch, then reopen the same chat. Expect parent output, status updates and a final answer. Test a second chat with a different profile and a different context marker. Confirm the first chat continues after a service restart **between** turns. Do not copy raw WebSocket frames, provider responses or private logs into issues.

Expand the status history with **Afficher les compteurs Letta** enabled. The parent total includes the initial turn and any synthesis turns. Workers appear separately. Context is the last estimate and can equal the last provider total. Open WebUI 0.14.1 recomputes streaming totals. The Pipe supplies cache-inclusive input when the reported counters confirm that split. Reasoning is included in output. Never add cache or reasoning to the displayed total.

For the [offline measurements and manual protocol](https://github.com/Strange500/open-webui-letta-code/blob/de4f890aaa26e5b82bbb06d3c57c20802f42371f/USAGE.md), use one new saved chat outside folders. Send `Reply only OK. 1`, `Reply only OK. 2` and `Reply only OK. 3` successively on the same profile. Compare only numeric counters. A positive read confirms reported reuse. Letta Code 0.34.12 maps missing provider details to zero, so three zeros remain inconclusive. Token counts do not measure subscription quota.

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

## Offline development with Personnel

The reviewed connector input must include TestPatch. This is opt-in per message. In a new saved Personnel chat send this synthetic exercise.

```text
!dev Use TestPatch once on pipe.py. Replace line 2 below with line 3, excluding line breaks. Report the task ID, revision, test result and diff.
title: Personnel
title: Personnel Demo
```

Check the file, full revision and references to lines 2 and 3 of your message. The dialog omits the literal text. Supply each public snippet on separate lines, up to 1,200 characters each. The connector refuses unquoted edits, tabs, URLs and sensitive markers. Decline anything unexpected. Only submit public code. The request and diff enter the model conversation. The model-driven TestPatch accepts one unique literal replacement per turn in `pipe.py`, `register.py` or `tests/test_pipe.py`. Use a separate chat for a concurrent task. With the optional GitHubRead tool, confirm an exact commit when inspecting sources. Never approve a shell in Letta for this workflow.

Expand WebUI status history for the receipt. Compare the revision to the `open-webui-letta-code` node of the deployed lock. The exact Git diff is retained in the private WebUI state, independently of the short-lived worker. Use the filename from the status, with a 40-hex revision and a 32-hex task ID. As operator, inspect it without executing it.

```sh
sudo systemctl is-active personnel-dev.socket
sudo stat -c '%a %U:%G' /run/personnel-dev.sock  # 660 root:open-webui
sudo cat -- '/var/lib/open-webui/data/personnel/patches/<revision>-<task>.diff'
```

A successful run reports the process exit only. A test can lie. A nonzero exit (including a sandbox startup error) reports `failed`. Slow tests report `timeout`. The diff survives either result if the Pipe receives it. An invalid edit, busy service, disconnect or hard resource kill can leave no receipt. There is no automatic retry. Review the saved file instead of relying on model transcription. Each run starts from the same immutable snapshot until a reviewed pin update. Discarding a proposal is sufficient for rollback. To remove an artifact, unlink only that exact file in the patches directory. Existing WebUI backup retention applies. Neither a chat deletion nor a service rollback removes backups.

### Isolation and upkeep

* Nix acquires the public flake input by locked revision and content hash during the reviewed build. No client chooses a source or command. At runtime a private [systemd socket](https://www.freedesktop.org/software/systemd/man/latest/systemd.socket.html) accepts WebUI connections. Each gets a disposable unprivileged service, directory and loopback-only network namespace. The socket ACL trusts the WebUI service, including its installed Functions. Keep that installation single-owner.
* For a local batch the worker validates all one to three edits before applying any, then generates a combined diff and runs the same test once. The trusted worker copies only three regular files from the immutable archive. It creates a synthetic Git base recording the upstream SHA and a local `fix/<task>` branch without remotes. It computes the patch before launching any repository code. No repository hooks, configuration or build scripts are loaded. The scratch tree is removed on return and systemd removes the instance directory on stop.
* [Bubblewrap](https://github.com/containers/bubblewrap) exposes only those edited files and the Python runtime closure read-only, private proc/dev and 64 MiB temporary space. User, mount, IPC, PID and UTS namespaces isolate the test. Capabilities are dropped and nested user namespaces disabled. The test inherits no client socket, host HOME, Git directory, Podman or Nix daemon, Letta state, keys or WebUI data. Output is discarded. The only test command runs Python with `-B tests/test_pipe.py` and `PYTHONPATH=/src`. Loopback is necessary for the test WebSocket. Like Podman, this shares the host kernel. Keep the kernel and Bubblewrap patched.
* Maximum two connections. Each service has one CPU quota, 512 MiB RAM, zero swap allowance, 64 tasks and 60 seconds total including a 45-second test timeout. No idle worker, image registry or extra secret. Allow up to 16 KiB per retained diff plus backups. Prune reviewed artifacts individually. Recheck the file list, Python dependencies, version contract and [connector documentation](https://github.com/Strange500/open-webui-letta-code) on upgrades.
* Run `nix build .#checks.x86_64-linux.personnelDevTest .#checks.x86_64-linux.lettaTest` on a trusted KVM-capable CI runner. The VM uses a dummy source and an actual systemd socket. It checks access, two simultaneous tasks, mount and environment restrictions, loopback isolation, rejection and cleanup. Full flake and Server builds plus the deterministic Letta wheel stay in GitHub Actions. Never grant the worker a build daemon, repository write token or publication tool.

To disable, remove the personnel-dev import in `open-webui.nix` in a reviewed change. This removes both the socket and the three environment settings. Stop accepting requests before rolling back and allow running instances to finish. A connector rollback must preserve any other accepted changes. Leave the existing Letta container, MemFS and the native Pipe transport alone.

## Delegation and permissions

Use chat controls → Valves → Functions → Personnel. Saved choices apply to subsequent turns across this user's chats. Standard automatically permits restricted research, web_search, the exact command `letta model list`, reading simple Markdown/text notes directly under /data/workspace and the Memory tool. Prudent asks for confirmation except for Memory. Autonome adds pwd, date -u and edits that retain the matched text and add content after it. Use a trusted notes directory without symlinks. Unsupported requests and remote worker launches are denied. Only simple commands with a complete preview can be confirmed.

### Reviewing a single action

In a saved chat the native tool dialog shows the operation and bounded fields as plain text. Review the exact command and directory (including any fallback), file target and scope, or worker type, model and rights. A broad worker runs unrestricted and can delegate again. A launch approval covers that worker's later tool use. The browser may log event data. Keep credentials and confidential material out of names, queries and public links.

For a manual write, replacement or worker mission put the literal text on separate lines in the current message. The dialog refers to those line numbers and lengths without copying the contents. Use simple absolute paths under /data/workspace. Split multi-file patches and avoid compound shell commands. Unclear targets, unknown rights, a disconnected UI or a missing positive reply within 60 seconds fail closed. See the [connector limits](https://github.com/Strange500/open-webui-letta-code/blob/0e3d82ca99211ca26e4cf04ec070128aa0991179/README.md#one-time-approvals-in-saved-chats).

After a reviewed rollout, open a saved Prudent chat on a phone. Ask for exactly `pwd` with `exec_command` (the OpenAI fixture uses the Codex toolset). Check the directory, login shell, terminal and output wait, then decline. A process may continue after the wait. Repeat and approve once. A third request should prompt again. Restore your previous preset.

Letta starts workers unrestricted. The Pipe requests strict mode for the parent and changes eligible automatic Agent calls to the dedicated personnel-research type. This limits tools to web_search, fetch_webpage and Letta's SendAgentMessage. Broader workers require explicit confirmation and may use shell or write files without asking again. The default **Agents simultanés par chat** value of 0 leaves concurrency to Personnel and Letta. Set a positive ceiling to limit resource and quota pressure per chat, including launches awaiting snapshots. Set 2 for the previous behavior. The first rollout restarts Letta to load the read-only definition. Reserve the name personnel-research in global and project agent directories. The mount hides any existing file at that path. The workspace is within the existing Letta backup.

For a smoke test with Standard, request three parallel general-purpose agents with model `gpt-6-luna-low` to calculate 17 × 23, 31 × 47 and 11 × 13. Expect three statuses and a final sum of 1991 without a confirmation. Disable automatic delegation in Valves and repeat to check manual approval. To disable it server-wide remove PERSONNEL_RESEARCH and restart WebUI. For a full rollback revert the input and both module changes together.

## Diagnosing an interrupted turn

`personnel-check` is offline. It cannot verify current OAuth validity, model access or quota. Compare a short prompt in a new Personnel chat with the same prompt in `sudo podman exec -it letta personnel --new`. If both fail, investigate the shared Letta backend and provider first. If only WebUI fails, retain the fixed Pipe category and stop reason. These are diagnostic hints. Never share raw errors or retry a task with side effects just to diagnose it.

## State and recovery

The native Pipe uses WebUI server runs and final message persistence. Browser closure is supported while the services remain alive. An approval needs a connected client and defaults to denial. Stop targets the parent runtime. Background children may finish independently. A process restart can interrupt an active turn. Reload before deliberately regenerating. The ledger in WebUI's data/personnel directory prevents blind retry, survives impermanence and is covered by the WebUI Restic job. Restore both services' state from the same backup with writers stopped.

Within a mapped chat, edits and regenerations can branch with the selected text ancestry. Returning from a model override to Personnel also branches to inherit the current agent settings. Missing conversations, large histories and attachments may require a new chat. Deletion in WebUI does not purge Letta.

### Screenshot analysis

With the native Pipe and the existing OpenAI OAuth profile, use a saved owner chat and select Personnel alone. Attach a PNG or JPEG with a question. Crop sensitive information **before upload**. WebUI stores the original immediately. The Pipe checks owner and message linkage and asks before sending the cleaned image to the selected model. Letta retains a copy in its conversation and backups may include both copies.

The [connector](https://github.com/Strange500/open-webui-letta-code/blob/a8d6c94382710f5b575c614c6b17babbfc139332/README.md#screenshot-analysis) accepts one local static upload up to 4 MiB, 4,096 pixels per side and 8,388,608 pixels total. It applies orientation and flattens transparency on white. Output fits 2,000 × 2,000 and 4 MiB. No URL fetch by the Pipe, no external tools, no children, no OCR or fallback model. The next turn quotes the text in a fresh conversation, so it can discuss the answer but cannot inspect the image again. Use separate chats for text files and images. A new root reply requires fresh consent. Keep earlier uploads intact for access checks.

One manual check after reviewed activation: draw a blue circle **left** of an orange triangle and put a short random code **below the triangle**. Save a cropped PNG without personal data, with a neutral filename. Ask “Décris les formes, leurs couleurs et leur position relative. Lis le code et indique sous quelle forme il se trouve.” Confirm once. Verify the spatial relationships and the exact code. The offline wheel checks the request, while this single live prompt tests actual perception.

### Text attachments

Use a saved Personnel chat and the normal WebUI upload button. Attach a synthetic `demo.nix` containing `{ services.demo.enable = true; }` and ask which setting is enabled. Confirm only if the dialog lists item 1 as a complete .nix file of the expected size. Check the read status and ask for the value in a second message without a file. Expect no second file prompt. Declining a new attachment should stop before Letta.

Redact locally before upload. WebUI stores files before confirmation. The Pipe checks owner, message link and original local bytes. It refuses obvious sensitive markers but cannot identify every secret. Up to three nonempty UTF-8 files, 32 KiB combined per turn. Use a smaller redacted excerpt for large files. No truncation. See [connector limits](https://github.com/Strange500/open-webui-letta-code/blob/e46c44ecbb4e04a5ab1307d0bbfb36c88b7da9da/README.md#text-attachments-in-saved-chats).

After confirmation Letta retains the text and the model can see it again in context. The Pipe disables tool approvals and external tools for this branch. Restart between completed turns is supported. A new root reply with the same selection requires confirmation again. Start a new chat after changing or deleting an earlier file, for branches requiring replay or to use tools. Deleting WebUI uploads does not erase Letta records or backups. No additional storage mount, service or credential.

### PDF page citations

Use one new local text-layer PDF in a saved Personnel chat. Redact before upload. For acceptance use a cover, “Montant 42” on sheet 2, a blank sheet and “Montant 86” on sheet 4. Send `!pdf 2-4 Compare les montants et cite chaque page.` Check pages 2 and 4 and empty page 3 in the receipt. Confirm once and compare both citations to the original. Follow up without a file. Expect no second file prompt. A scan alone should stop before Letta.

Page one includes the cover. Without the selector only the first three physical pages are inspected. For other pages attach a fresh copy. At most six pages per request, 200 sheets per document, 4 MiB raw and 32 KiB of extracted JSON. Check for truncation. No OCR. Letta retains approved text and can reuse it in context. The same access, consent and history rules as text apply. Always check citations in the original.

On this dedicated native instance the [WebUI upload route](https://github.com/open-webui/open-webui/blob/v0.14.1/backend/open_webui/routers/files.py) runs before the model is known. The backend patch uses the raw upload path for ordinary PDFs across the instance. It preserves WebUI originals and skips automatic indexing. Knowledge and channel uploads are separate workflows outside these protections. Personnel also omits PDFs from middleware retrieval. Keep both changes with PERSONNEL_PDF_WORKER and the [connector reader](https://github.com/Strange500/open-webui-letta-code/pull/18). It runs locally with the locked pypdf, no service credentials, a seccomp allowlist, 256 MiB address space, 4 CPU seconds and a 7-second parent timeout. Use trusted files. Avoid sensitive names in upload events. Recheck both patches on WebUI upgrades. To roll back, revert the patch and variable with the input after checking concurrent revisions. Previously uploaded PDFs will not be automatically reindexed.

### Folder instructions

Set the system prompt on a folder you own and start a **new saved text chat** there. The Pipe checks ownership of both chat and folder on every request. It sends the direct folder's literal prompt (up to 8,192 UTF-8 bytes) as labelled user context on the first input of each Letta conversation, including new branches. No inherited instructions, attachments or sibling chats are imported. The block grants no permissions. The same agent and Letta-managed MemFS remain shared across all folders.

**Start a new chat after moving a chat or changing instructions.** WebUI keeps message rows on a move, including any answers quoting the old prompt. Check the destination's sharing settings before moving. The Pipe stores a fingerprint in the existing ledger and refuses a different scope before connecting. A running turn uses the snapshot taken at its start. Previously mapped chats can continue outside folders. Forks, copies and untracked histories require a fresh chat. Rolling back to a version without this check can resume old conversations with their prior context.

After a reviewed rollout, use synthetic labels only. Set “Prefix replies with RED” and “Prefix replies with BLUE” in two folders. Start two chats in RED, one in BLUE and one outside. Check the folder status on the first turn only, then send another message. Move one RED chat to BLUE. Its history should remain visible and Personnel should request a new chat. Model responses alone cannot prove transport isolation. The connector's deterministic wheel test reads back both stored inputs across a restart.

## Update or roll back

Check the Pipe README against the pinned Letta and WebUI versions. Run `nix flake update open-webui-letta-code`, review the startup hook against backend/open_webui/main.py and build `nix build .#checks.x86_64-linux.lettaTest` plus the Server toplevel. Check that only this input changed.

For rollback set `native = false` in `modules/server/misc/open-webui.nix` and deploy that reviewed change. The startup hook disables the managed Pipe, restores the loopback API configuration and keeps the ledger. Select the legacy Personnel model in existing chats. Do not run both transports or resubmit an interrupted task automatically. Simply reverting to an old system generation can leave the Function active in WebUI's database. Disable it in Admin Functions in that case. The legacy compatibility endpoint uses unrestricted permissions and volatile chat routing.
