# Personnel offline lab

On x86_64 Linux with KVM and Nix flakes, run from the repository root.

```sh
nix build --no-update-lock-file --no-link -L \
  .#personnelLab .#checks.x86_64-linux.personnelDevTest .#checks.x86_64-linux.lettaTest
```

Nix fetches the locked inputs, packages and browser before boot. The main guest uses two virtual CPUs, 6 GiB RAM and a 6 GB virtual disk. Reserve additional space for the host Nix store. An unchanged build can reuse a previous result. Add `--rebuild` after a successful build to repeat the VM. Changing a tracked driver or fixture causes Nix to build its new test. Stage new files so flakes can see them.

## Codex Cloud and Actions

When the workspace has no Nix or KVM, run `python3 -IB tests/letta/test_acceptance.py` for the diagnostic fixtures. In a separate [connector checkout](https://github.com/Strange500/open-webui-letta-code#verification), run `python3 -B tests/offline.py` from the connector’s main branch after PR #20, with its pinned test dependencies. The Server lock predates this test launcher. The connector CI also tests the official Letta wheel, three parallel workers, MCP stdio and a provider change with a loopback HTTP server. The WebUI API objects in those tests are fixtures.

For a pull request changing the lab, the lock or the integration modules, open the **Personnel offline VM** workflow. The hosted runner executes the Nix command above. It can also be started manually. To test a different connector from that repository, use the optional full commit SHA on manual runs, or the equivalent local command below. Use a reviewed revision. No change to the deployed pin is needed.

```sh
nix build --no-write-lock-file --no-link -L \
  --override-input open-webui-letta-code "github:Strange500/open-webui-letta-code/$CONNECTOR_SHA" \
  .#personnelLab .#checks.x86_64-linux.lettaTest
```

Review the workflow at the exact head commit. A successful build of Server alone does not run the browser. The guest is destroyed on exit. Never supply production paths, OAuth data or browser state. The [real installation checklist](../../PRODUCTION-ACCEPTANCE.md) is separate.

## What runs inside the lab

- The guest has no network interface beyond loopback at boot. It uses the Server WebUI package from the evaluated configuration, both startup and PDF patches, the pinned connector package, its PDF reader and the Letta image built by the production expression. It imports no host state. The test starts Podman inside the guest using only its local archive.
- WebUI starts empty with password login and synthetic owner and member accounts. It uses neither the external proxy nor the trusted identity headers. The second startup runs the production lifespan hook and registers Personnel. The test never inserts a Function itself.
- Chromium runs headless as an ordinary user. The driver authenticates via the WebUI API, sends real messages and checks each saved response by ID. It declines and accepts notes, checks the selected PDF page, a text file and a PNG, and checks that the member cannot read the owner's chat or upload. Automatic model tasks and embedding retrieval are disabled to avoid model downloads.
- The Letta server uses its built-in deterministic executor. No inference is performed. The guest stops Letta, switches WebUI to a single-use ACP v1 test peer, checks rejection of an old chat, declines a new request, then approves another. The peer checks the client refuses tool access before it sends its reply.
- After returning to Letta, the driver checks the note and reopens the initial chat. The final probe reads the guest ledger and Letta messages over authenticated WebSocket. It checks reuse of one conversation, the selected page, file markers, the approved PNG’s size and color, and absence of denied or unrelated text in those conversations. No transcript or browser session is exported.
- The separate development VM tests the real unprivileged socket, isolated edits, concurrent clients and cleanup with a miniature source tree. The contract check evaluates the Server settings and runs the connector and local diagnostic tests.

For failures, inspect the last `Personnel UI` phase and the driver line numbers in the log. Reproduce the same revision before changing assertions. A failure at bootstrap or registration should be investigated at the service and WebUI API layer before checking the WebSocket. A failure after a successful browser response can indicate a persistence or routing mismatch.
