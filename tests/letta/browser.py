"""Playwright driver for the disposable Personnel VM, never an existing account."""

import argparse
import os
from pathlib import Path
import re
import secrets
import sys
import time
from urllib.parse import urlsplit
from uuid import UUID

from playwright.sync_api import expect, sync_playwright


MODEL = "personnel.default"
TIMEOUT = 90_000


def step(label):
    # Never print tokens, HTTP bodies, page content, or Playwright traces.
    print(f"Personnel UI: {label}", flush=True)


def check(condition, label):
    if not condition:
        step(label)
        raise AssertionError


def api(client, path, data=None, token=None):
    response = client.fetch(
        "/api/" + path,
        method="POST" if data is not None else "GET",
        headers={"Authorization": "Bearer " + token} if token else {},
        data=data, max_redirects=0,
    )
    check(response.ok, f"{path.split('/')[0]} returned HTTP {response.status}")
    return response.json()


def bootstrap(client, state):
    step("create synthetic accounts in an empty WebUI")
    config = api(client, "config")
    features = config["features"]
    check(config.get("onboarding") and features["auth"] and not features["auth_trusted_header"]
          and features["enable_login_form"], "expected an empty password-authenticated lab")
    with (state / "password").open("x") as out:
        password = "Lab1!" + secrets.token_hex(24)
        out.write(password)
    owner = api(client, "v1/auths/signup", {
        "name": "Lab Owner", "email": "owner@example.com", "password": password,
    })
    check(owner["role"] == "admin", "owner was not bootstrapped")
    # Signup closes automatically after the first account. Use the actual admin API.
    api(client, "v1/auths/add", {
        "name": "Lab Member", "email": "member@example.com", "password": password, "role": "user",
    }, owner["token"])
    api(client, "v1/users/user/settings/update", {
        "ui": {"showChangelog": False, "autoFollowUps": False, "autoTags": False, "title": {"auto": False}},
    }, owner["token"])


def signin(client, state, account, role):
    session = api(client, "v1/auths/signin", {
        "email": account + "@example.com", "password": (state / "password").read_text(),
    })
    check(session["role"] == role, "unexpected account role")
    return session["token"]


def check_permissions(pw, origin, state, chat_id, file_id):
    step("member cannot read the owner's chat or upload")
    client = pw.request.new_context(base_url=origin)
    token = signin(client, state, "member", "user")
    headers = {"Authorization": "Bearer " + token}
    for path in ("chats/" + chat_id, "files/" + file_id):
        response = client.get("/api/v1/" + path, headers=headers, max_redirects=0)
        check(response.status in (401, 403, 404), "member access was not denied")
    check(api(client, "v1/auths/", token=token)["role"] == "user", "member session expired")
    client.dispose()


def open_chat(page, origin, chat_id=None, *, acp=False):
    url = "/c/" + str(UUID(chat_id)) if chat_id else "/?models=" + MODEL
    page.goto(origin + url, wait_until="domcontentloaded")
    label = re.compile(r"^Personnel — .+") if acp else "Personnel"
    expect(page.locator("#model-selector-model-button")).to_have_text(label)
    page.locator("#chat-input[contenteditable=true]").wait_for()


def send(page, prompt, expected, *, consent=None):
    page.locator("#chat-input[contenteditable=true]").fill(prompt)
    with page.expect_response(lambda r: r.request.method == "POST"
                              and urlsplit(r.url).path == "/api/chat/completions") as pending:
        page.locator("#send-message-button").click()
    result = pending.value
    check(result.ok, f"completion HTTP {result.status}")
    request = result.request.post_data_json
    check(request["model"] == MODEL and request["user_message"]["content"] == prompt,
          "unexpected chat submission")
    # Bind the assertion to this turn, even when two turns both return 'pong'.
    reply, = request["message_ids"]
    check(reply["model_id"] == MODEL and reply["message_id"] == request["id"],
          "expected one Personnel response")
    message = page.locator("#message-" + str(UUID(reply["message_id"])))
    chat_id = str(UUID(result.json()["chat_id"]))
    page.wait_for_url(re.compile(r".*/c/" + chat_id + "$"))
    if consent:
        operation, preview, decision = consent
        dialog = page.get_by_role("dialog", name="Tool Permissions")
        expect(dialog).to_contain_text(operation)
        expect(dialog.locator("pre")).to_contain_text(preview)
        dialog.get_by_role("button", name=decision, exact=True).click()
    message.locator(".copy-response-button").wait_for(state="attached")
    expect(message.locator("#response-content-container")).to_contain_text(expected)
    return chat_id


def attach(page, name, mime, data):
    with page.expect_response(lambda r: r.request.method == "POST"
                              and urlsplit(r.url).path == "/api/v1/files/") as upload:
        page.locator("#chat-input").locator(
            'xpath=ancestor::form[1]/preceding-sibling::input[@type="file" and @multiple]'
        ).set_input_files({
            "name": name, "mimeType": mime, "buffer": data,
        })
    check(upload.value.ok, "upload failed")
    return upload.value.json()


def exercise(pw, page, origin, state):
    from io import BytesIO
    from PIL import Image
    from pdf_fixture import document

    step("local help and persistent chat")
    open_chat(page, origin)
    chat_id = send(page, "!aide", "Commandes de Personnel")
    step("deny a note and verify nothing was stored")
    send(page, "!memo ajouter LAB-REJECT", "Enregistrement annulé",
         consent=("Enregistrer la note", "LAB-REJECT", "Deny"))
    send(page, "!memo liste", "Ce projet ne contient aucune note")
    step("approve a note and request a deterministic Letta turn")
    send(page, "!memo ajouter LAB-KEEP", "Note enregistrée",
         consent=("Enregistrer la note", "LAB-KEEP", "Allow"))
    check(send(page, "LAB-PING", "pong") == chat_id, "conversation changed")
    (state / "chat").write_text(chat_id)

    step("upload a real two-page PDF without background indexing")
    open_chat(page, origin)
    file = attach(page, "lab.pdf", "application/pdf", document("LAB-OMIT", "Synthetic page two"))
    check(not (file.get("data") or {}).get("status"), "PDF entered background indexing")
    step("confirm only the selected physical page and await Letta")
    pdf_chat = send(page, "!pdf 2 LAB-PDF", "pong",
                    consent=("Transmettre les extraits", "sur 2 · texte lu : 2 ·", "Allow"))
    check(pdf_chat != chat_id, "expected a separate PDF chat")
    (state / "pdf-chat").write_text(pdf_chat)
    check_permissions(pw, origin, state, pdf_chat, str(UUID(file["id"])))

    step("approve a plain text upload")
    open_chat(page, origin)
    uploaded = attach(page, "lab.txt", "text/plain", b"fixture-doc-42")
    status_url = origin + "/api/v1/files/" + str(UUID(uploaded["id"])) + "/process/status"
    # The first HTTP 200 may still report a pending background job.
    deadline = time.monotonic() + 30
    while True:
        response = page.request.get(status_url, max_redirects=0, timeout=5000)
        check(response.ok, "file processing status unavailable")
        status = response.json()["status"]
        if status == "completed":
            break
        check(status != "failed" and time.monotonic() < deadline, "file processing failed or timed out")
        time.sleep(0.25)
    send(page, "LAB-DOC", "pong", consent=("Transmettre au modèle via Letta", "#1 .txt (14 o)", "Allow"))

    step("check the raster receipt and explicit refusal before approving a fresh upload")
    image = BytesIO()
    Image.new("RGB", (96, 64), "orange").save(image, format="PNG")
    for decision, prompt, answer in [
        ("Deny", "LAB-DENIED", "Capture non transmise"),
        ("Allow", "LAB-IMAGE", "pong"),
    ]:
        open_chat(page, origin)
        attach(page, "capture.png", "image/png", image.getvalue())
        send(page, prompt, answer, consent=("Transmettre au modèle", "96 × 64 px", decision))


def acp(page, origin, state):
    step("refuse to forward an old Letta chat to ACP")
    open_chat(page, origin, (state / "pdf-chat").read_text(), acp=True)
    send(page, "LAB-BOUND", "Ouvrez un nouveau chat")
    for decision, expected in (("Deny", "Aucun texte transmis à ACP"), ("Allow", "ACP-OK")):
        step("ACP in a fresh chat, " + decision)
        open_chat(page, origin, acp=True)
        send(page, "LAB-ACP", expected,
             consent=("Transmettre le texte au service configuré", "0 messages antérieurs", decision))


def verify(page, origin, state):
    step("reopen the initial Letta chat after service restart")
    chat_id = (state / "chat").read_text()
    open_chat(page, origin, chat_id)
    expect(page.locator("#response-content-container").last).to_contain_text("pong")
    step("check persisted note, refusal, ledger and another Letta turn")
    send(page, "!memo liste", "LAB-KEEP")
    expect(page.locator("#response-content-container").last).not_to_contain_text("LAB-REJECT")
    send(page, "!etat", "1 terminés, 0 sans fin confirmée")
    check(send(page, "LAB-PING", "pong") == chat_id, "chat was not resumed")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("phase", choices=("bootstrap", "exercise", "acp", "verify"))
    parser.add_argument("--state", required=True, type=Path)
    parser.add_argument("--port", required=True, type=int)
    parser.add_argument("--chromium", required=True)
    args = parser.parse_args()
    os.umask(0o077)
    props = args.state.lstat()
    check(args.state.is_dir() and not args.state.is_symlink() and props.st_uid == os.getuid()
          and not props.st_mode & 0o077, "private VM state directory required")
    origin = f"http://127.0.0.1:{args.port}"
    with sync_playwright() as pw:
        client = pw.request.new_context(base_url=origin)
        if args.phase == "bootstrap":
            bootstrap(client, args.state)
            return
        step("sign in to the isolated WebUI")
        token = signin(client, args.state, "owner", "admin")
        step("launch sandboxed Chromium")
        browser = pw.chromium.launch(headless=True, chromium_sandbox=True, executable_path=args.chromium)
        context = browser.new_context(locale="en-US", service_workers="block", storage_state={
            "cookies": client.storage_state()["cookies"],
            "origins": [{"origin": origin, "localStorage": [
                {"name": "token", "value": token}, {"name": "locale", "value": "en-US"},
            ]}],
        })
        context.set_default_timeout(TIMEOUT)
        expect.set_options(timeout=TIMEOUT)

        def guard(route):
            req = route.request
            url = urlsplit(req.url)
            if f"{url.scheme}://{url.netloc}" != origin:
                return route.abort()
            if req.method == "POST" and url.path.rstrip("/").endswith("/chat/completions"):
                body = req.post_data_json
                if body.get("model") != MODEL or any(
                    item.get("model_id") != MODEL for item in body.get("message_ids", [])
                ):
                    return route.abort()
            route.continue_()

        context.route("**/*", guard)
        page = context.new_page()
        if args.phase == "exercise":
            exercise(pw, page, origin, args.state)
        elif args.phase == "acp":
            acp(page, origin, args.state)
        else:
            verify(page, origin, args.state)
        context.close()
        browser.close()


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        # Include only a source line and the error class, never request details.
        import traceback

        lines = [frame.lineno for frame in traceback.extract_tb(error.__traceback__) if frame.filename == __file__]
        print(f"Personnel UI failure: {type(error).__name__} at driver lines {lines}", file=sys.stderr)
        sys.exit(1)
