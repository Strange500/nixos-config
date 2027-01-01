# Project memory

## Project

- NixOS and Home Manager configuration for QGroget. Host configuration is in `hosts/`, shared system modules in `modules/`, and home configuration in `home/` and `home.nix`.
- `flake.nix` wires hosts and checks; integration checks are in `tests/`. Secrets are managed with SOPS under `secrets/`.

## Topics

- [ComfyUI](topics/comfyui.md): Server route, persistence, CPU backend, and configuration check.
- [Letta Code](daily/2026-12-28.md) uses the Server Quadlet and a private persistent home.
- [Personnel WebSocket Pipe](daily/2026-12-29.md) is maintained separately. See [public GitHub reads](daily/2026-12-30.md#personnel-github-reads), [isolated tests](daily/2026-12-30.md#personnel-offline-development), [confirmations, text and PDF attachments](daily/2026-12-31.md) and [operations](../../docs/letta-webui.md).
- [Postiz startup](daily/2026-12-30.md) and [independent YouTube analytics](daily/2026-12-28.md#postiz). Postiz handles authentication directly for the UI, API and MCP without Authelia. See `docs/postiz.md`.
- [Personnel engines and portable notes](daily/2027-01-01.md#personnel) cover provider checks, ACP, project data and batch tests.
- [Personnel screenshots](topics/personnel-images.md) covers saved image uploads, the wheel contract and text-only follow-ups.
