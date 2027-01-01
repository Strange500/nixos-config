"""Read-only, local checks for the native Letta deployment on Server.

Only fixed check names and booleans may reach the report. Never print child
output, exception text, configuration values, state, hostnames or account IDs.
"""

import grp
import json
import os
from pathlib import Path
import pwd
import re
import stat
import subprocess


UNITS = (
    "firewall.service", "traefik.service", "authelia-qgroget.service",
    "letta-keys.service", "letta.service", "open-webui.service",
    "personnel-dev.socket", "searx.service", "restic-backup-coordinator.timer",
)
LOCK = Path(__file__).resolve().parents[2] / "flake.lock"
UNIT = Path("/etc/systemd/system/open-webui.service")


def command(*args):
    return subprocess.run(
        args, check=True, timeout=8, stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        env={"PATH": "/run/current-system/sw/bin", "HOME": "/root", "LC_ALL": "C"},
    ).stdout.strip()


def unit_matches():
    # Compare public declarations in the generated unit, never the running
    # process environment, EnvironmentFile, credentials or WebUI database.
    lock = json.loads(LOCK.read_bytes())["nodes"]
    rev = lock[lock["root"]["inputs"]["open-webui-letta-code"]]["locked"]["rev"]
    if not re.fullmatch("[0-9a-f]{40}", rev):
        return False
    expected = {
        'Environment="PERSONNEL_NATIVE=1"',
        'Environment="PERSONNEL_HARNESS=letta"',
        f'Environment="PERSONNEL_DEV_REVISION={rev}"',
    }
    return expected.issubset(line.strip() for line in UNIT.read_text().splitlines())


def listener(port):
    # Check every listening socket in the host namespace. Never connect to
    # WebUI's trusted-header interface, even to perform a health check.
    addresses = []
    for table in (Path("/proc/net/tcp"), Path("/proc/net/tcp6")):
        for row in table.read_text().splitlines()[1:]:
            fields = row.split()
            address, number = fields[1].split(":")
            if fields[3] == "0A" and int(number, 16) == port:
                addresses.append(address)
    return bool(addresses) and all(addr == "0100007F" for addr in addresses)


def metadata(path, kind, mode, owner, group):
    info = os.lstat(path)
    return (kind(info.st_mode) and stat.S_IMODE(info.st_mode) == mode
            and info.st_uid == owner and info.st_gid == group)


def report():
    results = {}

    def check(name, probe, *args):
        try:
            results[name] = probe(*args) is True
        except (OSError, ValueError, KeyError, IndexError, TypeError, subprocess.SubprocessError):
            results[name] = False

    for unit in UNITS:
        check(unit, lambda name: command("systemctl", "is-active", "--quiet", name) == b"", unit)
    check("native_unit_pin", unit_matches)
    check("webui_loopback", listener, 8790)
    check("searx_loopback", listener, 8877)
    check("letta_port", lambda: command("podman", "port", "letta") == b"4500/tcp -> 127.0.0.1:4500")
    check("traefik_guard_present", lambda: command(
        "iptables", "-w", "2", "-C", "OUTPUT", "-p", "tcp", "-d", "127.0.0.1",
        "--dport", "8790", "-m", "owner", "!", "--uid-owner", "traefik",
        "-j", "REJECT", "--reject-with", "tcp-reset",
    ) == b"")
    check("persistence_mounted", os.path.ismount, "/persist")
    check("webui_persistent", os.path.samefile, "/var/lib/open-webui", "/persist/var/lib/open-webui")
    check("webui_private", lambda: metadata(
        "/var/lib/open-webui", stat.S_ISDIR, 0o700,
        pwd.getpwnam("open-webui").pw_uid, grp.getgrnam("open-webui").gr_gid,
    ))
    check("letta_private", metadata, "/persist/letta", stat.S_ISDIR, 0o700, 10001, 10001)
    check("keys_private", metadata, "/persist/letta-keys", stat.S_ISDIR, 0o700, 0, 0)
    check("dev_socket_private", lambda: metadata(
        "/run/personnel-dev.sock", stat.S_ISSOCK, 0o660, 0, grp.getgrnam("open-webui").gr_gid,
    ))
    return results


def main():
    if os.geteuid() != 0:
        print('{"requires_root":true}')
        return 2
    try:
        results = report()
    except Exception:
        # Even unexpected exceptions may contain machine-specific values.
        print('{"diagnostics_failed":true}')
        return 2
    print(json.dumps(results, sort_keys=True))
    return 0 if all(results.values()) else 1


if __name__ == "__main__":
    raise SystemExit(main())
