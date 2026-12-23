# Agent guidance

This repository contains the QGroget NixOS and Home Manager configuration. Read `README.md` and the relevant host and module files before changing behavior.

- Host-specific configuration is under `hosts/<name>/`; shared system modules are under `modules/`, and home configuration is under `home/` and `home.nix`.
- `flake.nix` defines the host configurations and checks. Keep changes scoped to the intended hosts and preserve their hardware and persistence settings.
- Secrets are managed with SOPS. Do not commit plaintext secrets, keys, or decrypted files.
- Run relevant checks from `tests/` or the flake checks for the affected configuration. Report checks that could not be run and why. Do not switch or deploy a live system without explicit authorization.
- Use `memory/` for concise, durable project knowledge. Verify notes against the current configuration before relying on them; do not record credentials or private secrets.
