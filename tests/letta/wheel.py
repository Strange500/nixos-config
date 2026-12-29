"""Integration with the verified Letta 0.34.12 wheel payload on Linux x86_64."""

import asyncio
import json
import os
from pathlib import Path
import secrets
import socket
import sqlite3
import sys
import tempfile
from contextlib import closing
from subprocess import DEVNULL, Popen, check_output

import pipe


async def status(label):
    print(label)


async def run(home, payload):
    cli = [payload / "bin/node", payload / "app/letta.js", "--backend", "local"]
    env = dict(
        HOME=str(home),
        PATH=os.environ["PATH"],
        DO_NOT_TRACK="1",
        LETTA_LOCAL_BACKEND_EXECUTOR="deterministic",
    )
    os.environ["CREDENTIALS_DIRECTORY"] = str(home)
    token = home / "letta-token"
    token.write_text(secrets.token_hex(32))
    agent = json.loads(
        check_output(
            [
                *cli,
                "agents",
                "create",
                "--name",
                "Personnel",
                "--pinned",
                "--model",
                "openai/gpt-6-astra",
            ],
            env=env,
            stderr=DEVNULL,
        )
    )["id"]
    # Nonfunctional provider metadata solely for the bundled pi-ai catalog.
    auth = home / ".letta/lc-local-backend/providers/auth.json"
    auth.parent.mkdir(exist_ok=True)
    auth.write_text(
        json.dumps(
            dict(
                version=1,
                providers=dict(
                    openai=dict(
                        id="fixture",
                        name="openai",
                        provider_type="openai",
                        provider_category="byok",
                        auth=dict(type="oauth", access="fixture", expires=4102444800000),
                    )
                ),
            )
        )
    )
    paths = {k: [] for k in pipe.PROFILES}
    for iteration in range(2):
        with socket.socket() as sock:
            sock.bind(("127.0.0.1", 0))
            port = sock.getsockname()[1]
        url = f"ws://127.0.0.1:{port}"
        pipe.URL = url + "/ws"
        server = Popen(
            [
                *cli,
                "server",
                "--listen",
                url,
                "--openai-api",
                "--ws-auth",
                "capability-token",
                "--ws-token-file",
                token,
            ],
            env=env,
            cwd=home,
            stdout=DEVNULL,
            stderr=DEVNULL,
        )
        try:
            for _ in range(100):
                with socket.socket() as sock:
                    if sock.connect_ex(("127.0.0.1", port)) == 0:
                        break
                await asyncio.sleep(0.1)
            for profile, path in paths.items():
                with closing(sqlite3.connect(home / "test.db")) as db:
                    mid = f"a{iteration}"
                    path.append((f"u{iteration}", "user", "ping"))
                    output = "".join(
                        [
                            part
                            async for part in pipe.execute(
                                pipe.Ledger(db, profile), agent, mid, path, profile, status, None
                            )
                        ]
                    )
                    assert output == "pong"
                    path.append((mid, "assistant", output))
                    assert db.execute(
                        "SELECT COUNT(DISTINCT conversation) FROM turns WHERE chat=?", (profile,)
                    ).fetchone() == (1,)
            with closing(sqlite3.connect(home / "test.db")) as db:
                assert db.execute("SELECT COUNT(DISTINCT conversation) FROM turns").fetchone() == (
                    len(paths),
                )
        finally:
            server.terminate()
            server.wait(timeout=15)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        asyncio.run(asyncio.wait_for(run(Path(tmp), Path(sys.argv[1]).resolve()), 120))
