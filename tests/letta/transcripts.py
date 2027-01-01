"""Check synthetic inputs through the guest Letta API after both restarts."""

import asyncio
import base64
from collections import Counter
from contextlib import closing
from io import BytesIO
import sqlite3

import aiohttp
from PIL import Image
import pipe


def prompt(msg):
    text = pipe.assistant_text(msg).rpartition("</system-reminder>")[2].strip()
    parts = msg["content"]
    images = [] if isinstance(parts, str) else [part for part in parts if part["type"] == "image"]
    if text == "LAB-IMAGE":
        image, = images
        source = image["source"]
        assert source["type"] == "base64" and source["media_type"] == "image/png"
        raw = base64.b64decode(source["data"], validate=True)
        with Image.open(BytesIO(raw), formats=["PNG"]) as saved:
            assert saved.size == (96, 64)
            assert saved.convert("RGB").getpixel((48, 32)) == (255, 165, 0)
    else:
        assert not images
    return text


async def verify():
    # Keep prompts, messages, credentials and identifiers out of the test log.
    with closing(sqlite3.connect(
        "file:/var/lib/open-webui/data/personnel/turns.sqlite?mode=ro", uri=True
    )) as db:
        rows = db.execute("SELECT conversation,tip FROM turns").fetchall()
    assert len(rows) == 6 and all(tip for _, tip in rows)
    conversations = Counter(cid for cid, _ in rows if not cid.startswith("acp-"))
    assert sorted(conversations.values()) == [1, 1, 1, 2]
    users = []
    async with aiohttp.ClientSession() as session:
        async with await pipe.connect(session) as ws:
            for cid, count in conversations.items():
                page, _ = await pipe.request(
                    ws, "conversation_messages_list", conversation_id=cid,
                    query={"order": "asc", "limit": 20},
                )
                assert not page.get("has_more")
                prompts = [
                    prompt(msg)
                    for msg in page["messages"] if msg["message_type"] == "user_message"
                ]
                assert len(prompts) == count
                if count == 2:
                    assert prompts == ["LAB-PING", "LAB-PING"]
                users.extend(prompts)
    assert any("LAB-PDF" in text and "Synthetic page two" in text for text in users)
    assert any("LAB-DOC" in text and "fixture-doc-42" in text for text in users)
    assert users.count("LAB-IMAGE") == 1
    for marker in ("LAB-OMIT", "LAB-DENIED", "LAB-ACP", "LAB-BOUND", "LAB-REJECT", "LAB-KEEP"):
        assert not any(marker in text for text in users)


if __name__ == "__main__":
    asyncio.run(asyncio.wait_for(verify(), 45))
