"""Exercise the real systemd socket as an unprivileged user in the VM."""
import json
import re
import socket
import sys

address = "/run/personnel-dev.sock"
base = dict(revision="a"*40, path="pipe.py", old="BASE", new="left")


def send(**changes):
    sock = socket.socket(socket.AF_UNIX)
    sock.settimeout(30)
    sock.connect(address)
    sock.sendall(json.dumps(base | changes).encode() + b"\n")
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
