"""Synthetic Server checks only. These tests never spawn host commands."""

import contextlib
import importlib.util
import io
import json
from pathlib import Path
import stat
import subprocess
from types import SimpleNamespace
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location("acceptance", Path(__file__).with_name("acceptance.py"))
acceptance = importlib.util.module_from_spec(spec)
spec.loader.exec_module(acceptance)

REV = "a" * 40
PRIVATE = "do-not-export-this"
UNIT = f'''[Service]
Environment="PERSONNEL_NATIVE=1"
Environment="PERSONNEL_HARNESS=letta"
Environment="PERSONNEL_DEV_REVISION={REV}"
EnvironmentFile=/private/{PRIVATE}
'''
TCP = ("header\n"
       "0: 0100007F:2256 00000000:0000 0A\n"
       "1: 0100007F:22AD 00000000:0000 0A\n"
       "2: 00000000:2256 00000000:0000 01\n")


class Acceptance(unittest.TestCase):
    def setUp(self):
        def replace(obj, name, **kwargs):
            mock = patch.object(obj, name, **kwargs)
            self.addCleanup(mock.stop)
            return mock.start()

        self.uid = replace(acceptance.os, "geteuid", return_value=0)
        self.shell = replace(subprocess, "run", side_effect=self.run_command)
        replace(acceptance.os.path, "ismount", return_value=True)
        self.persisted = replace(acceptance.os.path, "samefile", return_value=True)
        replace(acceptance.grp, "getgrnam", return_value=SimpleNamespace(gr_gid=234))
        replace(acceptance.pwd, "getpwnam", return_value=SimpleNamespace(pw_uid=123))
        self.files = {
            "/var/lib/open-webui": (stat.S_IFDIR | 0o700, 123, 234),
            "/persist/letta": (stat.S_IFDIR | 0o700, 10001, 10001),
            "/persist/letta-keys": (stat.S_IFDIR | 0o700, 0, 0),
            "/run/personnel-dev.sock": (stat.S_IFSOCK | 0o660, 0, 234),
        }
        replace(acceptance.os, "lstat", side_effect=self.metadata)
        self.text = {acceptance.UNIT: UNIT, Path("/proc/net/tcp"): TCP, Path("/proc/net/tcp6"): "header\n"}
        replace(Path, "read_text", new=lambda path: self.text[path])
        nodes = {"root": {"inputs": {"open-webui-letta-code": "bridge"}},
                 "bridge": {"locked": {"rev": REV}}}
        lock = {acceptance.LOCK: json.dumps({"nodes": nodes}).encode()}
        replace(Path, "read_bytes", new=lambda path: lock[path])

    def metadata(self, path):
        mode, uid, gid = self.files[path]
        return SimpleNamespace(st_mode=mode, st_uid=uid, st_gid=gid)

    def run_command(self, args, **kwargs):
        self.assertEqual(kwargs["stderr"], subprocess.DEVNULL)
        self.assertEqual(kwargs["stdin"], subprocess.DEVNULL)
        self.assertEqual(kwargs["stdout"], subprocess.PIPE)
        self.assertEqual(set(kwargs["env"]), {"PATH", "HOME", "LC_ALL"})
        self.assertTrue(kwargs["check"])
        self.assertLessEqual(kwargs["timeout"], 10)
        if args == ("podman", "port", "letta"):
            return SimpleNamespace(stdout=b"4500/tcp -> 127.0.0.1:4500\n")
        if args[0] == "systemctl":
            self.assertEqual(args[1:-1], ("is-active", "--quiet"))
            self.assertIn(args[-1], acceptance.UNITS)
        else:
            self.assertEqual(args[:5], ("iptables", "-w", "2", "-C", "OUTPUT"))
            self.assertIn("traefik", args)
        return SimpleNamespace(stdout=b"")

    def invoke(self, expected):
        stdout, stderr = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
            self.assertEqual(acceptance.main(), expected)
        self.assertEqual(stderr.getvalue(), "")
        self.assertNotIn(PRIVATE, stdout.getvalue())
        self.assertNotIn(REV, stdout.getvalue())
        data = json.loads(stdout.getvalue())
        self.assertTrue(all(type(v) is bool for v in data.values()))
        return data

    def test_native_server(self):
        result = self.invoke(0)
        self.assertTrue(all(result.values()))
        self.assertTrue(set(acceptance.UNITS).issubset(result))
        self.assertEqual(self.shell.call_count, len(acceptance.UNITS) + 2)

    def test_wrong_version_modes_and_volumes(self):
        self.text[acceptance.UNIT] = UNIT.replace(REV, "f" * 40)
        self.files["/run/personnel-dev.sock"] = (stat.S_IFSOCK | 0o666, 0, 234)
        self.files["/persist/letta-keys"] = (stat.S_IFLNK | 0o700, 0, 0)
        self.persisted.return_value = False
        result = self.invoke(1)
        self.assertEqual({k for k, ok in result.items() if not ok},
                         {"native_unit_pin", "webui_persistent", "keys_private", "dev_socket_private"})

    def test_unsafe_additional_listener_and_missing_listener(self):
        self.text[Path("/proc/net/tcp6")] += f"0: {'0'*32}:2256 {'0'*32}:0000 0A\n"
        self.text[Path("/proc/net/tcp")] = TCP.replace("22AD", "0001")
        result = self.invoke(1)
        self.assertFalse(result["webui_loopback"])
        self.assertFalse(result["searx_loopback"])

    def test_command_error_timeout_and_unexpected_output(self):
        for error in (subprocess.CalledProcessError(1, PRIVATE, stderr=PRIVATE),
                      subprocess.TimeoutExpired(PRIVATE, 1), OSError(PRIVATE), None):
            with self.subTest(error=type(error)):
                self.shell.side_effect = error
                self.shell.return_value = SimpleNamespace(stdout=PRIVATE.encode())
                result = self.invoke(1)
                self.assertFalse(result["letta_port"])
                self.assertFalse(result["traefik_guard_present"])
                self.assertTrue(result["keys_private"])

    def test_early_failure_has_no_trace(self):
        self.uid.return_value = 1000
        self.assertEqual(self.invoke(2), {"requires_root": True})
        self.shell.assert_not_called()
        self.uid.return_value = 0
        with patch.object(acceptance, "report", side_effect=RuntimeError(PRIVATE)):
            self.assertEqual(self.invoke(2), {"diagnostics_failed": True})


if __name__ == "__main__":
    unittest.main()
