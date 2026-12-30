"""One systemd connection, one local branch. Only bwrap runs repository code."""

import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import uuid


FILES = ("pipe.py", "register.py", "tests/test_pipe.py")


class InvalidEdit(Exception):
    pass


def validate(request, revision):
    if (not isinstance(request, dict) or set(request) != {"revision", "path", "old", "new"}
            or request["revision"] != revision or not re.fullmatch("[0-9a-f]{40}", revision)
            or request["path"] not in FILES
            or not all(isinstance(s, str) and len(s) <= 4096 and
                       all(c.isprintable() or c in "\n\t" for c in s)
                       for s in (request["old"], request["new"]))
            or not request["old"] or request["old"] == request["new"]):
        raise InvalidEdit


def prepare(config, tree, request, task):
    # The flake input is an immutable archive. Never copy .git, attributes,
    # hooks, nested checkouts, symlinks or arbitrary repository paths.
    source = Path(config["source"])
    for name in FILES:
        path = source / name
        if path.resolve(strict=True) != path or not path.is_file() or path.stat().st_size > 512 * 1024:
            raise InvalidEdit
        (tree / name).parent.mkdir(exist_ok=True)
        (tree / name).write_bytes(path.read_bytes())

    def git(*args):
        return subprocess.run(
            [config["git"], "-c", "core.hooksPath=/dev/null", *args],
            cwd=tree, check=True, timeout=5, stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
            env={"GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
                 "GIT_ALLOW_PROTOCOL": "", "GIT_TERMINAL_PROMPT": "0",
                 "GIT_AUTHOR_DATE": "@1 +0000", "GIT_COMMITTER_DATE": "@1 +0000"},
        ).stdout

    git("init", "--template=", "-b", "snapshot")
    git("add", "--", *FILES)
    git("-c", "user.name=Local", "-c", "user.email=local@invalid",
        "commit", "-m", "Snapshot " + config["revision"])
    git("switch", "-c", "fix/" + task)
    target = tree / request["path"]
    before = target.read_bytes()
    old = request["old"].encode()
    if before.count(old) != 1:
        raise InvalidEdit
    target.write_bytes(before.replace(old, request["new"].encode(), 1))
    patch = git("diff", "--no-ext-diff", "--no-textconv", "--", request["path"])
    if not patch.startswith(b"diff --git ") or len(patch) > 16384:
        raise InvalidEdit
    return patch.decode()


def test(config, tree):
    # Each systemd instance already owns a separate loopback-only netns.
    # Refuse to start repository code if network isolation did not take.
    interfaces = Path("/proc/net/dev").read_text().splitlines()[2:]
    if [line.split(":")[0].strip() for line in interfaces] != ["lo"] or os.geteuid() == 0:
        raise RuntimeError
    cmd = [
        config["bwrap"], "--unshare-user", "--disable-userns", "--unshare-pid",
        "--unshare-ipc", "--unshare-uts", "--hostname", "offline",
        "--cap-drop", "ALL", "--new-session", "--die-with-parent", "--clearenv",
        "--dev", "/dev", "--proc", "/proc",
        "--ro-bind", "/dev/null", "/proc/kmsg", "--remount-ro", "/proc",
        "--size", "67108864", "--tmpfs", "/tmp",
        "--setenv", "HOME", "/tmp", "--setenv", "PYTHONPATH", "/src",
    ]
    for path in Path(config["closure"]).read_text().splitlines():
        cmd.extend(["--ro-bind", path, path])
    for name in FILES:
        cmd.extend(["--ro-bind", str(tree / name), "/src/" + name])
    cmd.extend(["--remount-ro", "/", "--chdir", "/src", "--",
                config["python"], "-B", "tests/test_pipe.py"])
    try:
        # Never pass the client socket, collect arbitrary output or parse
        # files written by the test. The status describes the process only.
        run = subprocess.run(cmd, env={}, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, timeout=45)
        return "passed" if run.returncode == 0 else "failed"
    except subprocess.TimeoutExpired:
        return "timeout"


def handle(config, request):
    revision = config["revision"]
    validate(request, revision)
    task = uuid.uuid4().hex
    with tempfile.TemporaryDirectory(dir=config["scratch"]) as folder:
        tree = Path(folder)
        diff = prepare(config, tree, request, task)
        status = test(config, tree)
    return dict(task=task, revision=revision, status=status, diff=diff)


if __name__ == "__main__":
    os.umask(0o077)
    try:
        raw = sys.stdin.buffer.readline(65537)
        if len(raw) > 65536 or not raw.endswith(b"\n"):
            raise InvalidEdit
        settings = json.loads(Path(sys.argv[1]).read_text())
        settings["scratch"] = os.environ["RUNTIME_DIRECTORY"]
        result = handle(settings, json.loads(raw))
    except InvalidEdit:
        result = {"error": "edit"}
    except Exception:
        result = {"error": "unavailable"}
    print(json.dumps(result), flush=True)
