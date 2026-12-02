# Gaming: opt-in BattlEye workaround

No host enables this workaround by default. Keep the existing gaming boolean and
opt in on the intended desktop only:

```nix
qgroget.nixos.gaming = true;
qgroget.nixos.battleye.enable = true;
# Optional, if your Steam library is elsewhere:
# qgroget.nixos.battleye.runtimePath = "/mnt/games/steamapps/common/Proton BattlEye Runtime";
```

In the affected game's **Steam → Properties → Launch Options**, use:

```text
qgroget-battleye %command%
```

With the default path this executes the equivalent of:

```text
PROTON_BATTLEYE_RUNTIME="/SteamLibrary/steamapps/common/Proton BattlEye Runtime" %command%
```

The wrapper checks for `BEClient_x64.so`. If missing (including an empty/incomplete
directory), it requests installation of Steam app **1161040** using
`steam://install/1161040` and stops the game launch. Confirm the installation in
the logged-in native Steam client, choose the library corresponding to
`runtimePath`, wait for the download to finish, then launch the game again.
It does not download at Nix build/activation time, run Steam as root, manufacture
app manifests, overwrite an existing runtime, or edit live Steam VDF files.
Steam manages the files and future updates. This is intentionally interactive,
not an unattended installer; network access, a Steam session and library write
permission are required. The native NixOS Steam package is used, not Flatpak.

When both options are enabled, these system-wide hosts entries are merged into
NixOS networking configuration:

```text
0.0.0.0 paradise-s1.battleye.com test-s1.battleye.com paradiseenhanced-s1.battleye.com
```

Blocking these endpoints may prevent some games or anti-cheat services from
working. This workaround does not establish anti-cheat compatibility or bypass
server policy; no successful online game session is claimed.

To undo, remove the game's launch option and disable `battleye.enable` (or gaming)
then rebuild normally. The wrapper and hosts entries disappear; Steam's installed
runtime is deliberately retained and can be uninstalled through Steam.
No host setting or deployment is changed by this patch.

## Focused checks

```sh
python3 tests/battleye/test_launcher.py -v
nix eval --impure --raw --file tests/battleye/default.nix drvPath
nix build --impure --file tests/battleye/default.nix --no-link
```

The isolated module check asserts both gates, defaults, the exact runtime path
and the three hosts entries. Its Steam dependency is substituted with a tiny
package for the build/ShellCheck test; launcher tests substitute only the Steam
installation request and exercise actual shell execution, arguments and status.
Real Steam downloads and online gameplay require a desktop runtime test.
