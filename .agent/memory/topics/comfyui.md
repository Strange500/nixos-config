# ComfyUI

- `modules/server/misc/comfyui.nix` configures the Server service and `comfy.qgroget.com` route, protected by admin-group Authelia two-factor authentication.
- The loopback backend permits connections by the `autolith` and `traefik` Unix users. Any process running as `autolith` has the full ComfyUI API privileges; network-isolated sandboxes must be checked separately.
- Server's AMD Renoir integrated graphics were observed on 2026-12-23. ComfyUI is configured for CPU inference with a 4 GiB service memory limit on this shared, swapless host.
- ComfyUI state, including models, input, output and workflows, is persisted at `/var/lib/comfyui` via `/persist`. No models are configured by default.
- Run `nix build .#checks.x86_64-linux.comfyuiTest` to check the service and ingress configuration.
