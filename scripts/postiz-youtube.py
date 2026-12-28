"""Run locally with the repository age key. Never send tokens to stdout or argv."""

import argparse
import json
import subprocess
import sys
import tempfile
from pathlib import Path

import requests
from google_auth_oauthlib.flow import InstalledAppFlow

FILE = Path("secrets/postiz.yaml")
JOBS = "https://youtubereporting.googleapis.com/v1/jobs"
SCOPE = "https://www.googleapis.com/auth/"


def job(session):
    params = {}
    while True:
        response = session.get(JOBS, params=params, timeout=30)
        response.raise_for_status()
        page = response.json()
        for item in page.get("jobs", []):
            if item["reportTypeId"] == "channel_reach_basic_a1" and not item.get(
                "expireTime"
            ):
                return item["id"]
        if not page.get("nextPageToken"):
            break
        params["pageToken"] = page["nextPageToken"]
    response = session.post(
        JOBS,
        json={"reportTypeId": "channel_reach_basic_a1", "name": "socialstats-reach"},
        timeout=30,
    )
    response.raise_for_status()
    return response.json()["id"]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--client", type=Path)
    parser.add_argument("--monetary", action="store_true")
    parser.add_argument("--reach", action="store_true")
    parser.add_argument("--revoke", metavar="CHANNEL_ID")
    args = parser.parse_args()
    original = FILE.read_bytes()
    secrets = json.loads(
        subprocess.check_output(["sops", "decrypt", "--output-type", "json", str(FILE)])
    )
    channels = json.loads(secrets["analytics"])
    if args.revoke:
        token = channels.pop(args.revoke)["refresh_token"]
        r = requests.post(
            "https://oauth2.googleapis.com/revoke", data={"token": token}, timeout=30
        )
        if r.status_code != 200 and "invalid_token" not in r.text:
            raise RuntimeError("revoke")
    else:
        if not args.client or "installed" not in json.loads(args.client.read_text()):
            parser.error("Use --client with a Google Desktop client file")
        scopes = [SCOPE + "youtube.readonly", SCOPE + "yt-analytics.readonly"]
        if args.monetary:
            scopes.append(SCOPE + "yt-analytics-monetary.readonly")
        flow = InstalledAppFlow.from_client_secrets_file(
            str(args.client), scopes=scopes, autogenerate_code_verifier=True
        )
        cred = flow.run_local_server(
            host="127.0.0.1",
            port=0,
            access_type="offline",
            prompt="consent select_account",
            timeout_seconds=300,
            authorization_prompt_message=None,
        )
        if not cred.refresh_token:
            raise RuntimeError("No refresh token")
        session = flow.authorized_session()
        response = session.get(
            "https://www.googleapis.com/youtube/v3/channels",
            params={"mine": "true", "part": "id"},
            timeout=30,
        )
        response.raise_for_status()
        (channel,) = response.json()["items"]
        config = channels.setdefault(channel["id"], {})
        config.update(
            client_id=cred.client_id,
            client_secret=cred.client_secret,
            refresh_token=cred.refresh_token,
            monetary=args.monetary,
        )
        if args.reach:
            config["reach_job"] = job(session)
        print("Channel", channel["id"])
    secrets["analytics"] = json.dumps(channels)
    encrypted = subprocess.check_output(
        [
            "sops",
            "encrypt",
            "--filename-override",
            str(FILE),
            "--input-type",
            "json",
            "--output-type",
            "yaml",
            "/dev/stdin",
        ],
        input=json.dumps(secrets).encode(),
    )
    if not encrypted or FILE.read_bytes() != original:
        raise RuntimeError("File changed")
    with tempfile.NamedTemporaryFile(dir=FILE.parent, delete=False) as out:
        out.write(encrypted)
    Path(out.name).replace(FILE)


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:  # noqa: BLE001 - prevent OAuth details in tracebacks
        sys.exit("OAuth/SOPS operation failed: " + type(exc).__name__)
