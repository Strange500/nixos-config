# Autolith on Server

Server enables `qgroget.server.autolith.enable`. The [pinned guide](https://github.com/lambda-symbolics/autolith/blob/63d6e2eaad863ce46b16922c699b329231208b77/docs/clanker-guide.org)
covers channels, provider authentication and ACP. Upgrade the headless package
by reviewing the revision in flake.nix and running `nix flake lock`. Avoid the
upstream self-updater. Hermes, its SSH key and its ACP settings remain separate.

## First connection

After the usual Server rollout, check `systemctl status autolith` and
`journalctl -u autolith -b` as operator. Use an ordinary OpenSSH connection
over Tailscale on port 22. Replace the hostname below with the server's
MagicDNS name or tailnet IP. Check its host fingerprint out of band. Use
the private key matching the operator's existing Clovis public key locally.
Never copy it to Server. If rotating, update the operator's public key in
`modules/system/remoteAccess.nix` and review access to both accounts.

```sh
target=autolith@server
ssh -a -t "$target" 'autolith auth chatgpt device'
```

Open the displayed device URL on a trusted device, sign in with the ChatGPT
subscription and confirm the code. This avoids forwarding a localhost OAuth
callback. Complete onboarding and select the ChatGPT model with `(model)`
if necessary. Keep tokens, codes and config out of Git, Nix and logs.
Authentication opens the terminal. Use Ctrl-Z or `(exit)` to disconnect.

```sh
ssh -a -t "$target" autolith
ssh -a -T "$target" 'autolith new --detached'
ssh -a -T "$target" 'autolith status'
# Substitute the printed ID in both commands.
ssh -a -T "$target" 'autolith tell ID "List the files and suggest one test."'
ssh -a -t "$target" 'autolith open ID'
```

Prose returns on acceptance. After SSH exits, reconnect and check the same
server PID, transcript and any pending approvals. Input beginning with a
parenthesis executes Lisp and waits for the result. Never interpolate untrusted
text into a shell command. Use `autolith pause ID` to hold work. After validating
one channel, open a coordinator with `autolith new` and ask it to use
`child.spawn` for a reviewer and a researcher with explicit scopes. Reuse
them via `channel.send`. Children inherit tools.

## ACP

After verifying the host interactively, use this stdio transport with a
compatible client. Substitute the actual destination in its argument list.

```sh
ssh -a -T -o BatchMode=yes "$target" 'exec autolith acp'
```

Keep stderr separate. No PTY, HTTP, WebSocket or extra firewall rule is
needed. The login shell skips startup files and enters `/persist/autolith/work`.
The [ACP handler](https://github.com/lambda-symbolics/autolith/blob/63d6e2eaad863ce46b16922c699b329231208b77/client/acp/runtime.lisp)
uses the absolute `cwd` from `session/new` or `session/load`. Create a checkout
on Server first and send its actual path, e.g. `/persist/autolith/work/project`.
Check with `(resource.read :uri "workspace:.")`. A local path or a remote
`cd` cannot map files. Clients unable to set remote cwd need matching paths
and separately synchronized files. Leave MCP servers empty.

The pinned ACP command defaults to `ask`. Keep manual approvals enabled.
The first terminal or ACP answer wins and the mode can change per channel.
This is no enforcement boundary. The account can execute Lisp and commands,
read its own OAuth material and world-readable files, modify its home and
use outbound networking. All channels share this identity. No sudo, forwarded
agent, deployment credentials, wallets or Hermes secrets are provisioned.
Use uncredentialed clones and local commits. Review patches independently
before applying, pushing or deploying from a separate authorized account.
External actions possible without credentials still require operator oversight.

## Recovery

`autolith start` connects to a background server. The internal daemon requires
a supervisor ticket. systemd tracks the service cgroup and runs `autolith stop`
on shutdown. Use `systemctl stop autolith` for maintenance since automatic
restart follows a server exit. New SSH sessions require an active unit. Close existing clients before maintenance or backups.
Already connected shells running ACP or the terminal can start another server on demand outside systemd.
The coordinator runs `restic-backups-autolith.service`. Its hooks stop the
active service and resume it even on failure. Avoid concurrent SSH writes.
Schedule around long tasks and check pending turns afterwards. Restarting
the service cannot guarantee continuation of an interrupted external command.

The private home on /persist includes work, .config, .local/share and
.local/state. Restic excludes .cache. Protect snapshots like credentials.
As operator, check the last backup and restore to a private staging directory.

```sh
sudo systemctl start restic-backups-autolith
sudo journalctl -u restic-backups-autolith -u autolith --since today
sudo install -d -m 0700 /var/tmp/autolith-restore
sudo /run/wrappers/bin/restic -r /persist/backup/restic/autolith --password-file /run/secrets/server/restic/repoPassword restore latest --target /var/tmp/autolith-restore
```

Inspect the staged persist/autolith tree. Close clients, stop the unit, retain
a copy of the current home, restore the verified tree with private ownership
autolith:autolith, start the unit and verify status and a saved channel.
Reauthenticate if needed. Run `nix build .#checks.x86_64-linux.autolithTest -L`
for the isolated lifecycle and protocol test.
