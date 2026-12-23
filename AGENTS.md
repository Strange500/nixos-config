# Agent guidance

This repository contains the QGroget NixOS and Home Manager configuration. Read `README.md` and the relevant host and module files before changing behavior.

- Host-specific configuration is under `hosts/<name>/`; shared system modules are under `modules/`, and home configuration is under `home/` and `home.nix`.
- `flake.nix` defines the host configurations and checks. Keep changes scoped to the intended hosts and preserve their hardware and persistence settings.
- Secrets are managed with SOPS. Do not commit plaintext secrets, keys, or decrypted files.
- Run relevant checks from `tests/` or the flake checks for the affected configuration. Report checks that could not be run and why. Do not switch or deploy a live system without explicit authorization.

## Memory system

Use persistent Markdown memory in `.agent/memory/` to carry context across sessions.

### Directory layout

- `.agent/memory/MEMORY.md`: master index of active goals, key decisions, user preferences, and links to topic files. Keep it under 150 lines.
- `.agent/memory/topics/<slug>.md`: deeper notes on modules, workflows, bugs, or architecture.
- `.agent/memory/daily/YYYY-MM-DD.md`: brief chronological notes on completed work, blockers, and next steps.

### Session protocol

1. At the start of a task, read `.agent/memory/MEMORY.md` first. Open only linked topics or recent daily notes relevant to the request.
2. During work, record verified facts, not raw logs or guesses. Verify notes against the current configuration before relying on them.
3. At the end of a task, update memory when you uncover preferences, architecture decisions, non-obvious constraints, recurring commands, environment quirks, or root-cause fixes.

### Hygiene

- Update existing bullets instead of duplicating or contradicting them.
- Replace stale facts and archive or delete obsolete notes when consolidating.
- Never store API keys, tokens, credentials, or personal information in memory.
- Keep notes concise; use relative file paths and dates in `YYYY-MM-DD` format when useful.
