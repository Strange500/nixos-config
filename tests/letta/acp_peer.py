"""Single-use ACP v1 peer activated by the guest's Unix socket."""

import json
from pathlib import Path
import sys


def receive():
    line = sys.stdin.buffer.readline(4097)
    assert line.endswith(b"\n") and len(line) <= 4096
    msg = json.loads(line)
    assert msg["jsonrpc"] == "2.0"
    return msg


def request(method):
    msg = receive()
    assert msg["method"] == method
    return msg["id"], msg["params"]


def send(**msg):
    print(json.dumps({"jsonrpc": "2.0", **msg}), flush=True)


def exercise(root):
    # A rejected UI prompt must not even establish an ACP session.
    (root / "started").touch(exist_ok=False)
    ident, hello = request("initialize")
    assert hello["protocolVersion"] == 1 and hello["clientCapabilities"] == {}
    send(id=ident, result={"protocolVersion": 1, "agentCapabilities": {}})
    ident, new = request("session/new")
    assert new == {"cwd": "/work", "mcpServers": []}
    send(id=ident, result={"sessionId": "guest"})
    ident, turn = request("session/prompt")
    assert turn == {"sessionId": "guest", "prompt": [{"type": "text", "text": "LAB-ACP"}]}
    send(id="permission", method="session/request_permission", params={
        "sessionId": "guest",
        "toolCall": {"toolCallId": "one", "title": "Synthetic tool"},
        "options": [
            {"kind": "allow_once", "optionId": "yes", "name": "Allow"},
            {"kind": "reject_once", "optionId": "no", "name": "Deny"},
        ],
    })
    decision = receive()
    assert decision["id"] == "permission"
    assert decision["result"]["outcome"] == {"outcome": "selected", "optionId": "no"}
    send(method="session/update", params={
        "sessionId": "guest",
        "update": {"sessionUpdate": "agent_message_chunk",
                   "content": {"type": "text", "text": "ACP-OK"}},
    })
    send(id=ident, result={"stopReason": "end_turn"})
    (root / "completed").touch(exist_ok=False)


if __name__ == "__main__":
    exercise(Path("/var/lib/acp-lab"))
