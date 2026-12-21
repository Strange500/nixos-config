"""Keep the bidirectional SSH transport open until ACP replies."""
import json
import subprocess
import sys

with subprocess.Popen(
    sys.argv[1:], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True
) as client:
    request = {
        "jsonrpc": "2.0",
        "id": 1,
        "method": "initialize",
        "params": {"protocolVersion": 1, "clientCapabilities": {}},
    }
    print(json.dumps(request), file=client.stdin, flush=True)
    line = client.stdout.readline()
    print("ACP stdout", repr(line), flush=True)
    response = json.loads(line)
    assert response["id"] == 1 and response["result"]["protocolVersion"] == 1
    client.stdin.close()
    assert client.stdout.read() == ""
    assert client.wait() == 0
