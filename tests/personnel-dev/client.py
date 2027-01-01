"""Exercise the real systemd socket as an unprivileged user in the VM."""
import json
import re
import socket
import sys

address = "/run/personnel-dev.sock"
base = dict(revision="a"*40, path="pipe.py", old="BASE", new="left")


def send(payload=base, **changes):
    sock = socket.socket(socket.AF_UNIX)
    sock.settimeout(30)
    sock.connect(address)
    sock.sendall(json.dumps(payload | changes).encode() + b"\n")
    return sock


def receive(sock):
    with sock, sock.makefile("rb") as stream:
        raw = stream.readline(131073)
        assert b"untrusted-output" not in raw and b"CANARY" not in raw
        return json.loads(raw)


if sys.argv[1:] == ["denied"]:
    try:
        send()
    except PermissionError:
        sys.exit(0)
    raise AssertionError("Unexpected socket access")

left = send()
right = send(new="right")
first = receive(left)
second = receive(right)
assert first["task"] != second["task"]
for reply, label in ((first, "left"), (second, "right")):
    assert reply["status"] == "passed" and reply["revision"] == base["revision"]
    assert re.fullmatch("[a-f0-9]{32}", reply["task"])
    assert '+LABEL = "' + label + '"' in reply["diff"]
    assert '-LABEL = "BASE"' in reply["diff"]
failed = receive(send(new="broken"))
assert failed["status"] == "failed" and "broken" in failed["diff"]
for fields in (dict(path="../pipe.py"), dict(revision="main"), dict(old="absent"),
               dict(command="unavailable"), dict(path=".git/config")):
    assert receive(send(**fields)) == {"error": "edit"}

# Prove the sandbox sees the combined source, not individual edits in isolation.
batch = dict(revision=base["revision"], edits=[
    dict(path="pipe.py", old="BASE", new="batch"),
    dict(path="register.py", old='"""Public dummy module."""', new='EXPECTED = "batch"'),
    dict(path="tests/test_pipe.py", old='assert LABEL in ("left", "right", "broken")',
         new="from register import EXPECTED\nassert LABEL == EXPECTED"),
])
combined = receive(send(batch))
assert combined["status"] == "passed" and combined["revision"] == base["revision"]
assert combined["diff"].count("diff --git ") == 3
assert receive(send(batch, edits=batch["edits"][:1]))["status"] == "failed"
assert receive(send(batch, edits=[batch["edits"][0]] * 2)) == {"error": "edit"}
