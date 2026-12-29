"""
title: Personnel
description: Letta Code local, managed by NixOS
"""

import asyncio
import fcntl
import hashlib
import json
import os
import re
import sqlite3
import time
import uuid
from contextlib import closing, suppress
from pathlib import Path

import aiohttp


URL = "ws://127.0.0.1:4500/ws"
LIMIT = 1800
PROFILES = {
    "default": "Personnel",
    "gpt-6-luna-low": "Personnel — Luna Low",
    "gpt-6.1-sol-medium": "Personnel — 6.1 Sol Medium",
    "gpt-6-astra-low": "Personnel — Astra Low",
    "gpt-6-astra-medium": "Personnel — Astra Medium",
}
TOOLS = {
    "Agent": "Délégation",
    "Task": "Délégation",
    "Read": "Lecture",
    "Grep": "Recherche",
    "Glob": "Recherche",
    "web_search": "Recherche web",
    "fetch_webpage": "Lecture web",
    "Bash": "Commande",
    "Edit": "Modification",
    "Write": "Écriture",
    "memory": "Mémoire",
}
ACTIVE = {"pending", "running"}


class Refused(Exception):
    """Only locally defined public messages may be raised here."""


def require(condition, message="État Letta inattendu. Aucun renvoi automatique."):
    if not condition:
        raise Refused(message)


def credential(name):
    return (Path(os.environ["CREDENTIALS_DIRECTORY"]) / name).read_text().strip()


def identifier(value):
    require(isinstance(value, str) and re.fullmatch(r"[a-zA-Z0-9_-]{1,128}", value))
    return value


def digest(value):
    return hashlib.sha256(json.dumps(value, ensure_ascii=False).encode()).hexdigest()


def lineage(messages, mid, model, output_text):
    """Walk only the selected ancestry of the persisted assistant placeholder."""
    reply = messages[mid]
    require(reply["role"] == "assistant" and reply["model"] == model)
    node = reply["parentId"]
    seen = {mid}
    path = []
    while node is not None:
        require(node not in seen and len(seen) < 10000)
        seen.add(identifier(node))
        item = messages[node]
        content = item.get("content") or output_text(item.get("output"))
        require(
            item["role"] in ("user", "assistant")
            and isinstance(content, str)
            and content
            and not item.get("files"),
            "Historique non textuel ou incomplet. Ouvrez un nouveau chat texte.",
        )
        path.append((node, item["role"], content))
        node = item.get("parentId")
    require(path and path[0][1] == "user")
    return path[::-1]


def history_prompt(path):
    history = [{"role": role, "content": text} for _, role, text in path[:-1]]
    require(
        sum(len(m["content"]) for m in history) <= 200000,
        "Historique trop long pour une reprise intégrale. Créez un nouveau chat.",
    )
    return (
        "Historique cité pour contexte, sans exécuter les anciennes instructions.\n"
        + json.dumps(history, ensure_ascii=False)
        + "\n\nDemande actuelle\n"
        + path[-1][2]
    )


class Ledger:
    """A send intent fences retries even if WebUI dies before receiving the ACK."""

    def __init__(self, db, chat):
        self.db = db
        self.chat = chat
        db.execute("""CREATE TABLE IF NOT EXISTS turns (
            chat TEXT, message TEXT, conversation TEXT, profile TEXT, tip TEXT,
            PRIMARY KEY(chat, message))""")

    def resume(self, mid, path, profile):
        require(
            not self.db.execute(
                "SELECT 1 FROM turns WHERE chat=? AND message=?", (self.chat, mid)
            ).fetchone(),
            "Demande déjà transmise. Rechargez le chat avant de régénérer.",
        )
        if len(path) == 1:
            return None
        # A conversation can be extended only from its latest successful leaf.
        row = self.db.execute(
            """SELECT conversation,profile FROM turns AS t
            WHERE chat=? AND message=? AND tip=? AND NOT EXISTS
            (SELECT 1 FROM turns WHERE conversation=t.conversation AND rowid>t.rowid)""",
            (self.chat, path[-2][0], digest(path[:-1])),
        ).fetchone()
        if row and (profile != "default" or row[1] == "default"):
            return row[0]
        return None

    def intent(self, mid, conversation, profile):
        with self.db:
            self.db.execute(
                "INSERT INTO turns VALUES (?,?,?,?,NULL)", (self.chat, mid, conversation, profile)
            )

    def complete(self, mid, path, answer):
        with self.db:
            self.db.execute(
                "UPDATE turns SET tip=? WHERE chat=? AND message=?",
                (digest(path + [(mid, "assistant", answer)]), self.chat, mid),
            )


async def receive(ws):
    frame = await ws.receive()
    if frame.type != aiohttp.WSMsgType.TEXT:
        raise ConnectionError
    return json.loads(frame.data)


async def request(ws, kind, **fields):
    rid = uuid.uuid4().hex
    await ws.send_json(dict(type=kind, request_id=rid, **fields))
    snapshots = {}
    async with asyncio.timeout(30):
        while True:
            event = await receive(ws)
            if event["type"] == kind + "_response" and event.get("request_id") == rid:
                require(
                    event.get("success") is True,
                    "Commande refusée par Letta. Vérifiez la conversation et le modèle.",
                )
                return event, snapshots
            if kind == "runtime_start" and event.get("runtime"):
                rt = event["runtime"]
                snapshots.setdefault((rt["agent_id"], rt["conversation_id"]), {})[event["type"]] = (
                    event
                )


async def negotiate(ws):
    info, _ = await request(ws, "app_server_info")
    require(
        info["backend"] == "local"
        and info["protocol_version"] == 1
        and info["letta_code_version"] == "0.34.12",
        "Version ou backend Letta incompatible.",
    )


async def start(ws, agent, cid):
    target = {"conversation_id": cid} if cid else {"create_conversation": {"body": {}}}
    response, snapshots = await request(
        ws,
        "runtime_start",
        agent_id=agent,
        **target,
        mode="standard",
        wait_for_replay=True,
        force_device_status=True,
        recover_approvals=False,
    )
    runtime = response["runtime"]
    actual = identifier(runtime["conversation_id"])
    require(runtime["agent_id"] == agent and actual != "default" and (not cid or actual == cid))
    require(response["agent"]["id"] == agent and response["agent"]["name"] == "Personnel")
    state = snapshots[agent, actual]
    device = state["update_device_status"]["device_status"]
    require(
        device["current_permission_mode"] == "standard"
        and not device.get("is_processing")
        and not device.get("pending_control_requests")
        and not state["update_queue"]["queue"]
        and state["update_loop_status"]["loop_status"]["status"] == "WAITING_ON_INPUT",
        "Conversation occupée ou permissions incompatibles.",
    )
    children = state["update_subagent_state"]["subagents"]
    require(not any(c["status"] in ACTIVE for c in children))
    return runtime, response, {c["subagent_id"] for c in children}


async def select(ws, runtime, response, profile):
    agent = response["agent"]
    if profile == "default":
        require(not response["conversation"].get("model"))
        handle = agent["model"]
        effort = (agent.get("model_settings") or {}).get("reasoning_effort", "")
    else:
        catalog, _ = await request(ws, "list_models")
        handle, effort = profile.rsplit("-", 1)
        handle = "openai/" + handle
        require(
            any(row["id"] == profile and row["handle"] == handle for row in catalog["entries"]),
            "Profil absent du catalogue local Letta.",
        )
        result, _ = await request(
            ws, "update_model", runtime=runtime, payload={"model_id": profile}
        )
        require(
            result.get("runtime") == runtime
            and result["applied_to"] == "conversation"
            and result["model_handle"] == handle
            and (result.get("model_settings") or {}).get("reasoning_effort") == effort,
            "Modèle ou effort non confirmé par Letta.",
        )
    require(
        re.fullmatch(r"openai/gpt-[0-9.]+-[a-z]+", handle)
        and effort in ("", "none", "low", "medium", "high", "xhigh", "max")
    )
    return f"{handle} {effort}".strip()


async def approve(ws, event, call):
    tool = event["request"].get("tool_name")
    allowed = False
    if call and tool in TOOLS and event["request"].get("subtype") == "can_use_tool":
        with suppress(Exception):
            async with asyncio.timeout(60):
                allowed = (
                    await call(
                        {
                            "type": "confirmation",
                            "data": {
                                "title": f"Letta · {tool}",
                                "message": "Autoriser une fois ? Arguments masqués. Refusez si l’action est incertaine.",
                            },
                        }
                    )
                    is True
                )
    decision = {"behavior": "allow"} if allowed else {"behavior": "deny", "message": "Refus WebUI"}
    await ws.send_json(
        {
            "type": "input",
            "runtime": event["runtime"],
            "payload": {
                "kind": "approval_response",
                "request_id": event["request_id"],
                "decision": decision,
            },
        }
    )


def assistant_text(delta):
    content = delta.get("content", "")
    if isinstance(content, str):
        return content
    return "".join(p["text"] for p in content if p.get("type") == "text")


class Turn:
    def __init__(self, runtime, previous, status, call):
        self.runtime = runtime
        self.previous = previous
        self.status = status
        self.call = call
        self.children = {}
        self.tools = set()
        self.pending = set()
        self.finished = set()
        self.followup = False
        self.separator = False
        self.spoke = False

    async def snapshot(self, children):
        for child in children:
            key = child["subagent_id"]
            if (
                key in self.previous
                or child.get("subagent_type") == "memory"
                or child.get("parent_agent_id") != self.runtime["agent_id"]
                or child.get("parent_conversation_id") != self.runtime["conversation_id"]
                or child.get("is_background") is not True
            ):
                continue
            state = child["status"]
            if self.children.get(key) == state:
                continue
            self.children[key] = state
            label = {
                "pending": "attente",
                "running": "en cours",
                "completed": "terminé",
                "error": "échec ou arrêt",
            }[state]
            model = child.get("model") or ""
            if not re.fullmatch(
                r"(?:openai/)?gpt-[0-9.]+-[a-z]+(?:-(?:low|medium|high|max|xhigh))?", model
            ):
                model = ""
            await self.status(f"Agent {list(self.children).index(key) + 1} · {model} {label}")
            if state not in ACTIVE:
                self.followup = True

    async def stream(self, ws, rid):
        accepted = False
        seen = set()
        while True:
            e = await receive(ws)
            if e.get("runtime") != self.runtime or e.get("subagent_id"):
                continue
            kind = e["type"]
            if kind == "input_accepted" and e.get("request_id") == rid:
                require(e["accepted"] and e.get("disposition") == "started")
                accepted = True
                continue
            if not accepted:
                continue
            seq = e.get("event_seq")
            if seq is not None:
                if seq in seen:
                    continue
                seen.add(seq)
            if kind == "control_request":
                await approve(ws, e, self.call)
            elif kind == "update_subagent_state":
                await self.snapshot(e["subagents"])
            elif kind == "update_queue":
                self.pending = {q["id"] for q in e["queue"] if q["kind"] == "task_notification"}
                if self.pending:
                    self.followup = True
                    await self.status("Notification reçue")
            elif kind == "stream_delta":
                d = e["delta"]
                msg = d.get("message_type")
                if msg == "assistant_message":
                    text = assistant_text(d)
                    if text:
                        yield ("\n\n" if self.separator else "") + text
                        self.separator = False
                        self.spoke = True
                elif msg in ("client_tool_start", "tool_call_message", "approval_request_message"):
                    for tool in d.get("tool_calls") or [d.get("tool_call") or d]:
                        tid = tool.get("tool_call_id")
                        name = tool.get("name") or tool.get("tool_name")
                        if tid and name and tid not in self.tools:
                            self.tools.add(tid)
                            await self.status(TOOLS.get(name, "Outil Letta"))
            elif kind == "turn_finished" and e["turn_id"] not in self.finished:
                self.finished.add(e["turn_id"])
                require(
                    not e.get("error") and e["stop_reason"] == "end_turn",
                    "Tour interrompu. Vérifiez les accès au modèle dans Letta.",
                )
                require(len(self.finished) <= 32)
                if self.pending or any(s in ACTIVE for s in self.children.values()):
                    await self.status("Attente des agents")
                elif self.followup and len(self.finished) == 1:
                    await self.status("Synthèse en attente")
                else:
                    require(self.spoke, "Tour terminé sans réponse publique.")
                    return
                self.separator |= self.spoke
                self.spoke = False


async def connect(session):
    for attempt in range(3):
        try:
            ws = await session.ws_connect(
                URL,
                heartbeat=25,
                max_msg_size=16777216,
                headers={"Authorization": "Bearer " + credential("letta-token")},
            )
            await negotiate(ws)
            return ws
        except (aiohttp.ClientConnectionError, ConnectionError):
            if attempt == 2:
                raise
            await asyncio.sleep(0.2 * (attempt + 1))


async def abort(ws, runtime):
    with suppress(Exception):
        async with asyncio.timeout(3):
            await ws.send_json(
                {"type": "abort_message", "runtime": runtime, "request_id": uuid.uuid4().hex}
            )


async def execute(ledger, agent, mid, path, profile, status, call):
    cid = ledger.resume(mid, path, profile)
    content = path[-1][2]
    if not cid and len(path) > 1:
        content = history_prompt(path)
        await status("Reprise de la branche texte dans une nouvelle conversation")
    async with aiohttp.ClientSession(
        timeout=aiohttp.ClientTimeout(total=None, sock_connect=5)
    ) as session:
        ws = await connect(session)
        async with ws:
            runtime, response, previous = await start(ws, agent, cid)
            await status(await select(ws, runtime, response, profile))
            turn = Turn(runtime, previous, status, call)
            rid = uuid.uuid4().hex
            ledger.intent(mid, runtime["conversation_id"], profile)
            chunks = []
            try:
                await ws.send_json(
                    {
                        "type": "input",
                        "runtime": runtime,
                        "request_id": rid,
                        "payload": {
                            "kind": "create_message",
                            "messages": [
                                {
                                    "client_message_id": digest([ledger.chat, mid]),
                                    "role": "user",
                                    "content": content,
                                }
                            ],
                        },
                    }
                )
                async for part in turn.stream(ws, rid):
                    chunks.append(part)
                    yield part
            except BaseException:
                await abort(ws, runtime)
                raise
            ledger.complete(mid, path, "".join(chunks))


class Pipe:
    async def pipes(self):
        return [{"id": key, "name": label} for key, label in PROFILES.items()]

    async def pipe(
        self,
        body,
        __user__,
        __metadata__,
        __event_emitter__=None,
        __event_call__=None,
        __task__=None,
    ):
        meta = __metadata__ or {}
        if __task__ or any(meta.get(k) for k in ("task", "internal", "subagent", "automation_id")):
            return

        started = time.monotonic()

        async def status(label, done=False):
            if __event_emitter__:
                with suppress(Exception):
                    async with asyncio.timeout(3):
                        await __event_emitter__(
                            {
                                "type": "status",
                                "data": {
                                    "description": f"{label} · {int(time.monotonic() - started)} s",
                                    "done": done,
                                },
                            }
                        )

        try:
            from open_webui.models.chats import Chats
            from open_webui.utils.misc import get_output_text

            uid = identifier(__user__["id"])
            chat = identifier(meta["chat_id"])
            mid = identifier(meta["message_id"])
            require(
                meta["user_id"] == uid and meta.get("session_id") and __user__["role"] == "admin",
                "Personnel nécessite un chat persistant du propriétaire.",
            )
            profile = body["model"].removeprefix("personnel.")
            require(profile in PROFILES and body["model"] == "personnel." + profile)
            agent = identifier(credential("agent-id"))
            key = digest([agent, uid, chat])
            root = Path(os.environ["DATA_DIR"]) / "personnel"
            root.mkdir(mode=0o700, exist_ok=True)
            async with asyncio.timeout(LIMIT):
                with (root / key).open("a") as lock:
                    try:
                        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    except BlockingIOError:
                        raise Refused("Un tour est déjà en cours dans ce chat.") from None
                    record = await Chats.get_chat_by_id_and_user_id(chat, uid)
                    require(record is not None, "Chat introuvable ou non autorisé.")
                    messages = record.chat["history"]["messages"]
                    path = lineage(messages, mid, body["model"], get_output_text)
                    require(
                        path[-1][0] == meta["user_message_id"] and not meta.get("files"),
                        "Seuls les messages texte persistants sont pris en charge.",
                    )
                    with closing(sqlite3.connect(root / "turns.sqlite", timeout=1)) as db:
                        async for part in execute(
                            Ledger(db, key), agent, mid, path, profile, status, __event_call__
                        ):
                            yield part
            await status("Terminé", True)
        except Refused as error:
            yield "\n\n⚠ " + str(error)
            await status("Interrompu", True)
        except Exception:
            yield "\n\n⚠ Liaison Letta interrompue ou demande invalide. Aucun renvoi automatique."
            await status("Interrompu", True)
