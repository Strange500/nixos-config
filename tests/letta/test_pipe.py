"""Loopback contract tests. No provider, WebUI installation or secrets required."""

import asyncio
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock, patch

from aiohttp import web
from aiohttp.test_utils import TestServer

import pipe
import register


class Contract(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = root = Path(tmp.name)
        (root / "agent-id").write_text("agent-local-owner")
        (root / "letta-token").write_text("test-only")
        self.chats = {}
        self.inputs = []
        self.updates = []
        self.created = []
        self.events = []
        self.connections = 0
        self.aborted = asyncio.Event()
        self.sent = asyncio.Event()
        self.scenario = "normal"
        self.mode = "standard"
        self.decisions = []
        self.errors = []

        async def lookup(chat, uid):
            if uid == "owner" and chat in self.chats:
                return SimpleNamespace(chat={"history": {"messages": self.chats[chat]}})

        app = web.Application()
        app.router.add_get("/ws", self.handler)
        server = TestServer(app)
        await server.start_server()
        self.addAsyncCleanup(server.close)
        self.enterContext(
            patch.object(pipe, "URL", str(server.make_url("/ws")).replace("http:", "ws:"))
        )
        self.enterContext(
            patch.dict(os.environ, DATA_DIR=str(root), CREDENTIALS_DIRECTORY=str(root))
        )
        self.enterContext(
            patch.dict(
                sys.modules,
                {
                    "open_webui.models.chats": SimpleNamespace(
                        Chats=SimpleNamespace(get_chat_by_id_and_user_id=lookup)
                    ),
                    "open_webui.utils.misc": SimpleNamespace(get_output_text=lambda items: ""),
                },
            )
        )

    async def asyncTearDown(self):
        self.assertEqual(self.errors, [])

    async def handler(self, req):
        try:
            return await self.serve(req)
        except Exception as exc:
            self.errors.append(type(exc).__name__)
            raise

    async def serve(self, req):
        self.connections += 1
        if req.headers.get("Authorization") != "Bearer test-only":
            raise web.HTTPUnauthorized()
        ws = web.WebSocketResponse()
        await ws.prepare(req)
        if self.scenario == "retry" and self.connections == 1:
            await ws.close()
            return ws
        seq = 0

        async def emit(kind, **kwargs):
            nonlocal seq
            seq += 1
            await ws.send_json(dict(type=kind, runtime=rt, event_seq=seq, **kwargs))

        async def text(value):
            await emit(
                "stream_delta",
                delta=dict(
                    type="message",
                    message_type="assistant_message",
                    content=[{"type": "text", "text": value}],
                ),
            )

        async for message in ws:
            m = message.json()
            kind = m["type"]
            reply = dict(type=kind + "_response", request_id=m.get("request_id"), success=True)
            if kind == "app_server_info":
                await ws.send_json(
                    dict(reply, backend="local", protocol_version=1, letta_code_version="0.34.12")
                )
            elif kind == "runtime_start":
                self.assertEqual(m["mode"], "standard")
                self.assertTrue(m["wait_for_replay"])
                self.assertEqual(m["agent_id"], "agent-local-owner")
                if "create_conversation" in m:
                    cid = f"local-conv-{len(self.created) + 1}"
                    self.created.append(cid)
                else:
                    cid = m["conversation_id"]
                    self.assertIn(cid, self.created)
                rt = dict(agent_id=m["agent_id"], conversation_id=cid)
                await emit(
                    "update_device_status", device_status={"current_permission_mode": self.mode}
                )
                await emit("update_loop_status", loop_status={"status": "WAITING_ON_INPUT"})
                await emit("update_queue", queue=[])
                await emit("update_subagent_state", subagents=[])
                await ws.send_json(
                    dict(
                        reply,
                        runtime=rt,
                        agent=dict(id=rt["agent_id"], name="Personnel", model="openai/gpt-6-astra"),
                        conversation={"id": cid},
                    )
                )
            elif kind == "list_models":
                await ws.send_json(
                    dict(
                        reply,
                        entries=[
                            dict(id=k, handle="openai/" + k.rsplit("-", 1)[0])
                            for k in pipe.PROFILES
                            if k != "default"
                        ],
                    )
                )
            elif kind == "update_model":
                self.assertEqual(m["runtime"], rt)
                model = m["payload"]["model_id"]
                self.updates.append((cid, model))
                handle, effort = model.rsplit("-", 1)
                await ws.send_json(
                    dict(
                        reply,
                        runtime=rt,
                        applied_to="conversation",
                        model_handle="openai/" + handle,
                        model_settings={"reasoning_effort": effort},
                    )
                )
            elif kind == "abort_message":
                self.aborted.set()
            elif kind == "input":
                self.assertEqual(m["runtime"], rt)
                if m["payload"]["kind"] == "approval_response":
                    self.decisions.append(m["payload"]["decision"]["behavior"])
                    await text("ok")
                    await emit("turn_finished", turn_id="approval", stop_reason="end_turn")
                    continue
                (user,) = m["payload"]["messages"]
                self.inputs.append((cid, user["content"]))
                self.sent.set()
                await ws.send_json(
                    dict(
                        type="input_accepted",
                        runtime=rt,
                        request_id=m["request_id"],
                        accepted=True,
                        disposition="started",
                    )
                )
                if self.scenario == "hold":
                    continue
                if self.scenario == "disconnect":
                    await ws.close()
                    return ws
                if self.scenario == "approval":
                    await emit(
                        "control_request",
                        request_id="perm-1",
                        request=dict(
                            subtype="can_use_tool", tool_name="Bash", input={"command": "PRIVATE"}
                        ),
                    )
                    continue
                await emit(
                    "stream_delta", delta=dict(message_type="reasoning_message", content="PRIVATE")
                )
                if self.scenario in ("agents", "failure"):
                    children = []
                    for index in ("one", "two"):
                        await emit(
                            "stream_delta",
                            delta=dict(
                                message_type="client_tool_start",
                                tool_call_id=index,
                                tool_name="Agent",
                                tool_args="PRIVATE",
                            ),
                        )
                        children.append(
                            dict(
                                subagent_id=index,
                                tool_call_id=index,
                                subagent_type="general-purpose",
                                is_background=True,
                                parent_agent_id=rt["agent_id"],
                                parent_conversation_id=cid,
                                model="openai/gpt-6-luna",
                                status="running",
                            )
                        )
                        await emit("update_subagent_state", subagents=children)
                    await text("Lancé")
                    await emit("turn_finished", turn_id="parent", stop_reason="end_turn")
                    await emit(
                        "stream_delta",
                        subagent_id="one",
                        delta=dict(message_type="assistant_message", content="PRIVATE"),
                    )
                    for child in children:
                        child["status"] = "error" if self.scenario == "failure" else "completed"
                        await emit("update_subagent_state", subagents=children)
                        await emit(
                            "update_queue",
                            queue=[
                                dict(
                                    kind="task_notification",
                                    id=child["subagent_id"],
                                    content="PRIVATE",
                                )
                            ],
                        )
                    await emit("update_queue", queue=[])
                    await text("Synthèse")
                else:
                    await text("**")
                    await text(user["content"] + "**")
                await emit("turn_finished", turn_id="final", stop_reason="end_turn")
            else:
                self.fail(kind)
        return ws

    def stream(self, chat="A", mid="a1", parent=None, profile="default", call=None, uid="owner"):
        data = self.chats.setdefault(chat, {})
        model = "personnel." + profile
        user = "u" + mid
        data[user] = dict(role="user", content=chat + mid, parentId=parent)
        data[mid] = dict(role="assistant", parentId=user, model=model)

        async def event(e):
            self.events.append(e["data"]["description"])

        return pipe.Pipe().pipe(
            dict(model=model),
            dict(id=uid, role="admin"),
            dict(chat_id=chat, user_id=uid, message_id=mid, user_message_id=user, session_id="s"),
            event,
            call,
        )

    async def ask(self, chat="A", mid="a1", **kw):
        async with asyncio.timeout(5):
            out = [s async for s in self.stream(chat, mid, **kw)]
        self.chats[chat][mid]["content"] = "".join(out)
        return out

    async def test_stream_and_reopen(self):
        self.assertEqual(await self.ask(), ["**", "Aa1**"])
        await self.ask(mid="a2", parent="a1")
        self.assertEqual(self.inputs, [("local-conv-1", "Aa1"), ("local-conv-1", "Aa2")])

    async def test_retry_and_branch(self):
        await self.ask()
        await self.ask()
        self.assertEqual(len(self.inputs), 1)
        await self.ask(mid="regen")
        self.assertEqual(len(self.created), 2)

    async def test_edited_history(self):
        await self.ask()
        self.chats["A"]["ua1"]["content"] = "edited"
        await self.ask(mid="a2", parent="a1")
        self.assertEqual(len(self.created), 2)
        self.assertIn("edited", self.inputs[-1][1])

    async def test_concurrent_profiles(self):
        a, b = await asyncio.gather(
            self.ask(profile="gpt-6-luna-low"), self.ask("B", profile="gpt-6-astra-medium")
        )
        self.assertEqual((a, b), (["**", "Aa1**"], ["**", "Ba1**"]))
        self.assertEqual(len(set(cid for cid, _ in self.updates)), 2)

    async def test_multiple_children(self):
        self.scenario = "agents"
        self.assertEqual(await self.ask(), ["Lancé", "\n\nSynthèse"])
        self.assertEqual(len(self.inputs), 1)
        self.assertIn("Agent 2", " ".join(self.events))
        self.assertNotIn("PRIVATE", json.dumps(self.events))

    async def test_child_error(self):
        self.scenario = "failure"
        self.assertIn("Synthèse", "".join(await self.ask()))
        self.assertIn("échec", " ".join(self.events))

    async def test_retry_before_input(self):
        self.scenario = "retry"
        self.assertEqual(await self.ask(), ["**", "Aa1**"])
        self.assertEqual(self.connections, 2)

    async def test_no_retry_after_input(self):
        self.scenario = "disconnect"
        await self.ask()
        await self.ask()
        self.assertEqual(len(self.inputs), 1)

    async def test_cancel_and_lock(self):
        self.scenario = "hold"
        task = asyncio.create_task(self.ask())
        await asyncio.wait_for(self.sent.wait(), 2)
        self.assertIn("déjà", "".join(await self.ask(mid="a2")))
        task.cancel()
        with self.assertRaises(asyncio.CancelledError):
            await task
        await asyncio.wait_for(self.aborted.wait(), 2)

    async def test_timeout(self):
        self.scenario = "hold"
        with patch.object(pipe, "LIMIT", 0.5):
            await self.ask()
        await asyncio.wait_for(self.aborted.wait(), 2)

    async def test_approval(self):
        self.scenario = "approval"
        call = AsyncMock(return_value=True)
        await self.ask(call=call)
        self.assertNotIn("PRIVATE", str(call.call_args))
        await self.ask("B", call=AsyncMock(return_value={"error": "disconnected"}))
        self.assertEqual(self.decisions, ["allow", "deny"])

    async def test_fail_closed(self):
        await self.ask(uid="other")
        self.assertEqual(self.connections, 0)
        self.mode = "unrestricted"
        await self.ask()
        self.assertFalse(self.inputs)

    async def test_auxiliary(self):
        for task in (
            "title_generation",
            "tags_generation",
            "follow_up_generation",
            "query_generation",
        ):
            self.assertEqual([x async for x in pipe.Pipe().pipe({}, {}, {}, __task__=task)], [])
        self.assertFalse(self.connections)

    async def test_registration(self):
        state = SimpleNamespace(
            type="pipe",
            meta=SimpleNamespace(description="Managed by QGroget NixOS"),
            content="",
            is_active=False,
        )

        async def update(fid, data, **kwargs):
            vars(state).update(data)

        funcs = SimpleNamespace(
            get_function_by_id=AsyncMock(return_value=state),
            update_function_by_id=AsyncMock(side_effect=update),
        )
        with (
            patch.dict(
                sys.modules,
                {
                    "open_webui.models.functions": SimpleNamespace(
                        Functions=funcs, FunctionForm=None
                    ),
                    "open_webui.models.users": SimpleNamespace(
                        Users=SimpleNamespace(
                            get_super_admin_user=AsyncMock(return_value=SimpleNamespace(id="owner"))
                        )
                    ),
                },
            ),
            patch.dict(os.environ, PERSONNEL_NATIVE="1", PERSONNEL_PIPE=pipe.__file__),
        ):
            await register.register()
            await register.register()
            funcs.update_function_by_id.assert_awaited_once()
            os.environ["PERSONNEL_NATIVE"] = "0"
            await register.register()
            self.assertFalse(state.is_active)


if __name__ == "__main__":
    unittest.main()
