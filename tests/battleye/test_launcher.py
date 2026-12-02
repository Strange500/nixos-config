"""Exercise the real launcher without downloading Steam content."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "modules/game/battleye-launch.sh"


class LauncherTest(unittest.TestCase):
    def test_existing_runtime_preserves_arguments_and_status(self):
        with tempfile.TemporaryDirectory() as tmp:
            runtime = Path(tmp) / "Proton BattlEye Runtime"
            runtime.mkdir()
            (runtime / "BEClient_x64.so").touch()
            env = dict(os.environ, PROTON_BATTLEYE_RUNTIME=str(runtime))
            result = subprocess.run(
                ["bash", str(SCRIPT), "bash", "-c",
                 'printf "%s\\n%s\\n" "$PROTON_BATTLEYE_RUNTIME" "$1"; exit 23',
                 "game", "argument with spaces"], env=env, text=True, capture_output=True,
            )
            self.assertEqual(result.returncode, 23, result.stderr)
            self.assertEqual(result.stdout.splitlines(), [str(runtime), "argument with spaces"])

    def test_missing_or_incomplete_runtime_requests_install_without_launching(self):
        for incomplete in (False, True):
            with self.subTest(incomplete=incomplete), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                runtime = root / "Proton BattlEye Runtime"
                if incomplete:
                    runtime.mkdir()
                steam = root / "steam"
                steam.write_text('#!/bin/sh\nprintf "%s" "$1" > "$INSTALL_LOG"\n')
                steam.chmod(0o755)
                env = dict(os.environ, PATH=tmp + os.pathsep + os.environ["PATH"],
                           PROTON_BATTLEYE_RUNTIME=str(runtime), INSTALL_LOG=str(root / "install"))
                result = subprocess.run(["bash", str(SCRIPT), "touch", str(root / "launched")],
                                        env=env, capture_output=True, text=True)
                self.assertEqual(result.returncode, 1, result.stderr)
                self.assertEqual((root / "install").read_text(), "steam://install/1161040")
                self.assertFalse((root / "launched").exists())
                self.assertFalse((runtime / "BEClient_x64.so").exists())

    def test_no_command_does_not_request_install(self):
        result = subprocess.run(["bash", str(SCRIPT)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 64)


if __name__ == "__main__":
    unittest.main()
