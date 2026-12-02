# Sourced by writeShellApplication; Steam itself owns and updates the runtime.
set -euo pipefail

if [ "$#" -eq 0 ]; then
  echo 'Usage: qgroget-battleye %command% (Steam launch options)' >&2
  exit 64
fi

if [ ! -f "$PROTON_BATTLEYE_RUNTIME/BEClient_x64.so" ]; then
  printf 'BattlEye runtime missing or incomplete at: %s\n' "$PROTON_BATTLEYE_RUNTIME" >&2
  echo 'Confirm installation in Steam, select the configured library, then retry the game.' >&2
  steam steam://install/1161040
  # Do not launch the game before the asynchronous Steam installation completes.
  exit 1
fi

export PROTON_BATTLEYE_RUNTIME
exec "$@"
