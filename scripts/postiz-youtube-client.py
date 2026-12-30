"""Import a Google Web client for Postiz without decrypting other secrets."""

import argparse
import json
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = Path("secrets/postiz-youtube.yaml")
CALLBACK = "https://postiz.qgroget.com/integrations/social/youtube"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("client", type=Path, help="Google OAuth Web client JSON")
    args = parser.parse_args()
    try:
        web = json.loads(args.client.read_text())["web"]
    except (OSError, ValueError, KeyError, TypeError):
        parser.error("Expected a readable Google Web client JSON export")
    if web.get("project_id") != "qgroget-postiz":
        parser.error("Expected the qgroget-postiz project")
    redirects = web.get("redirect_uris")
    if not isinstance(redirects, list) or CALLBACK not in redirects:
        parser.error(f"Missing authorized redirect URI {CALLBACK}")
    if not re.fullmatch(
        r"[0-9]+-[A-Za-z0-9_-]+\.apps\.googleusercontent\.com", web.get("client_id", "")
    ):
        parser.error("Invalid Web client ID")
    if not re.fullmatch(r"[A-Za-z0-9_-]+", web.get("client_secret", "")):
        parser.error("Invalid Web client secret")
    fields = {
        "youtube_client_id": web["client_id"],
        "youtube_client_secret": web["client_secret"],
    }
    encrypted = subprocess.check_output(
        [
            "sops",
            "encrypt",
            "--filename-override",
            str(OUTPUT),
            "--input-type",
            "json",
            "--output-type",
            "yaml",
        ],
        input=json.dumps(fields).encode(),
        cwd=ROOT,
    )
    if not all(key.encode() + b": ENC[" in encrypted for key in fields):
        parser.error("SOPS did not encrypt both fields")
    (ROOT / OUTPUT).write_bytes(encrypted)


if __name__ == "__main__":
    main()
