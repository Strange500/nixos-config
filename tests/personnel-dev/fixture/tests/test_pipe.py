"""Only run inside the test sandbox. No production service or identity needed."""
import os
from pathlib import Path
import socket
import time

from pipe import LABEL

assert LABEL in ("left", "right", "broken")
assert os.geteuid() != 0 and not os.access("/src/pipe.py", os.W_OK)
assert not os.access("/src", os.W_OK)
assert os.getcwd() == "/src" and os.environ["HOME"] == "/tmp"
assert not any(k in os.environ for k in (
    "PERSONNEL_CANARY", "CREDENTIALS_DIRECTORY", "GITHUB_TOKEN", "OPENAI_API_KEY",
    "SSH_AUTH_SOCK", "RUNTIME_DIRECTORY", "HTTP_PROXY", "HTTPS_PROXY",
))
assert not any(Path(p).exists() for p in (
    "/persist", "/data", "/home", "/root", "/run", "/var/lib", "/nix/var",
    "/src/.git", "/src/.env", "/src/.letta", "/src/.gitattributes",
))
status = dict(line.split(":", 1) for line in Path("/proc/self/status").read_text().splitlines())
assert int(status["CapEff"], 16) == 0 and int(status["NoNewPrivs"]) == 1
assert Path("/proc/kmsg").stat().st_rdev == Path("/dev/null").stat().st_rdev != 0
assert Path("/proc/1/ns/pid").readlink() == Path("/proc/self/ns/pid").readlink()
for line in Path("/proc/self/mountinfo").read_text().splitlines():
    point, flags = line.split()[4:6]
    if point.startswith(("/src/", "/nix/store/")):
        assert "ro" in flags.split(",")
    else:
        assert point in ("/", "/tmp", "/dev", "/proc") or point.startswith(("/dev/", "/proc/"))
assert [s.split(":")[0].strip() for s in Path("/proc/net/dev").read_text().splitlines()[2:]] == ["lo"]
# Bind the very same port and write the very same path in both jobs.
with socket.socket() as sock:
    sock.bind(("127.0.0.1", 17721))
    marker = Path("/tmp/marker")
    with marker.open("x") as f:
        f.write(LABEL)
    print("untrusted-output")
    time.sleep(1 if LABEL == "right" else 0.3)
    assert marker.read_text() == LABEL
assert LABEL != "broken"
