"""Owner-authorized YouTube statistics. Never log response bodies or tokens."""

import csv
import gzip
import io
import json
import os
import sys
import time
from datetime import date, datetime, timedelta
from pathlib import Path
from urllib.parse import urlparse
from zoneinfo import ZoneInfo

import psycopg
import requests
from psycopg.types.json import Jsonb

PACIFIC = ZoneInfo("America/Los_Angeles")
DAY = timedelta(days=1)
DATA = "https://www.googleapis.com/youtube/v3/"
ANALYTICS = "https://youtubeanalytics.googleapis.com/v2/reports"
REPORTING = "https://youtubereporting.googleapis.com/v1/jobs"
TOKEN = "https://oauth2.googleapis.com/token"
DAILY = (
    "views",
    "engagedViews",
    "estimatedMinutesWatched,averageViewDuration,averageViewPercentage",
    "likes,comments,shares",
    "subscribersGained,subscribersLost",
)
MONEY = "estimatedRevenue,estimatedAdRevenue,adImpressions,monetizedPlaybacks,cpm,playbackBasedCpm"


class Revoked(Exception):
    pass


class Limit(Exception):
    pass


class Unavailable(Exception):
    pass


class Google:
    def __init__(self, cfg):
        self.cfg = cfg
        self.expires = 0
        self.remaining = min(8000, int(cfg.get("budget", 500)))
        self.partial = False

    def request(self, url, params=None, *, form=None, download=False):
        for attempt in range(5):
            headers = {}
            if not form:
                if time.monotonic() >= self.expires:
                    token = self.request(
                        TOKEN,
                        form={
                            "grant_type": "refresh_token",
                            **{
                                k: self.cfg[k]
                                for k in ("client_id", "client_secret", "refresh_token")
                            },
                        },
                    )
                    self.access = token["access_token"]
                    self.expires = time.monotonic() + token["expires_in"] - 90
                headers["Authorization"] = "Bearer " + self.access
            if self.remaining <= 0:
                raise Limit()
            self.remaining -= 1
            delay = 2**attempt
            try:
                r = requests.request(
                    "POST" if form else "GET",
                    url,
                    headers=headers,
                    data=form,
                    params=params,
                    timeout=(10, 60),
                )
                if r.status_code == 200:
                    return r.content if download else r.json()
                if form and "invalid_grant" in r.text:
                    raise Revoked()
                if r.status_code == 401 and not form:
                    self.expires = 0
                elif "quotaExceeded" in r.text or "dailyLimitExceeded" in r.text:
                    raise Limit()
                elif (
                    r.status_code == 429
                    or r.status_code >= 500
                    or "rateLimitExceeded" in r.text
                ):
                    retry = r.headers.get("Retry-After", "")
                    if retry.isdigit():
                        delay = max(delay, int(retry))
                        if delay > 120:
                            raise Limit()
                elif r.status_code in (400, 403, 404):
                    raise Unavailable()
                else:
                    raise RuntimeError("HTTP failure")
            except requests.RequestException:
                pass
            if attempt < 4:
                time.sleep(delay)
        raise RuntimeError("retry exhaustion")

    def pages(self, url, key, **params):
        while True:
            result = self.request(url, params)
            yield from result.get(key, [])
            if not result.get("nextPageToken"):
                break
            params["pageToken"] = result["nextPageToken"]


def save(db, account, video, kind, start, end, segment, metrics):
    db.execute(
        """INSERT INTO observation VALUES ('youtube',%s,%s,%s,%s,%s,%s,%s)
                  ON CONFLICT (platform,account,publication,kind,first_day,last_day,segment)
                  DO UPDATE SET metrics=CASE WHEN EXCLUDED.kind='daily'
                  THEN observation.metrics || EXCLUDED.metrics ELSE EXCLUDED.metrics END""",
        (account, video, kind, start, end, segment, Jsonb(metrics)),
    )


def inventory(db, api, account, today):
    channel = api.request(
        DATA + "channels", {"part": "contentDetails,statistics,snippet", "mine": "true"}
    )["items"]
    if len(channel) != 1 or channel[0]["id"] != account:
        raise Revoked()

    def register(video, published, stats):
        db.execute(
            """INSERT INTO subject(platform,account,publication,published)
                      VALUES ('youtube',%s,%s,%s) ON CONFLICT (platform,account,publication)
                      DO UPDATE SET verified=current_date,published=EXCLUDED.published""",
            (account, video, published),
        )
        save(db, account, video, "snapshot", today, today, "", stats)

    register("", None, dict(channel[0]["statistics"], title=channel[0].get("snippet", {}).get("title")))
    playlist = channel[0]["contentDetails"]["relatedPlaylists"]["uploads"]
    ids = set()
    for item in api.pages(
        DATA + "playlistItems",
        "items",
        playlistId=playlist,
        part="contentDetails",
        maxResults=50,
    ):
        ids.add(item["contentDetails"]["videoId"])
    found = [""]
    ordered = sorted(ids)
    for i in range(0, len(ids), 50):
        result = api.request(
            DATA + "videos",
            {
                "id": ",".join(ordered[i : i + 50]),
                "part": "snippet,statistics",
                "maxResults": 50,
            },
        )
        for video in result["items"]:
            info = video["snippet"]
            if info["channelId"] == account:
                published = (
                    datetime.fromisoformat(info["publishedAt"])
                    .astimezone(PACIFIC)
                    .date()
                )
                register(video["id"], published, dict(video.get("statistics", {}), title=info.get("title")))
                found.append(video["id"])
    db.execute(
        """DELETE FROM subject WHERE platform='youtube' AND account=%s
                  AND NOT (publication=ANY(%s))""",
        (account, found),
    )
    return set(found)


def query(db, api, account, video, start, end, kind, dims, metrics, extra="", history=False):
    report = ("history:" if history else "") + (metrics if kind == "daily" else kind)
    def record(status, count=None):
        db.execute("""INSERT INTO report_status
            (account,publication,report,first_day,last_day,status,row_count)
            VALUES (%s,%s,%s,%s,%s,%s,%s)
            ON CONFLICT(platform,account,publication,report) DO UPDATE SET
            checked=clock_timestamp(),first_day=excluded.first_day,last_day=excluded.last_day,
            status=excluded.status,row_count=excluded.row_count""",
            (account,video,report,start,end,status,count))
        if status != "ok":
            print("analytics", account, video or "channel", report, start, end, status, file=sys.stderr)
    try:
        count = fetch_report(db, api, account, video, start, end, kind, dims, metrics, extra)
    except Revoked:
        raise
    except Exception as exc:
        record(type(exc).__name__)
        raise
    record("ok" if count else "empty", count)


def fetch_report(db, api, account, video, start, end, kind, dims, metrics, extra):
    filters = ([f"video=={video}"] if video else []) + ([extra] if extra else [])
    args = {
        "ids": "channel==MINE",
        "startDate": str(start),
        "endDate": str(end),
        "dimensions": dims,
        "metrics": metrics,
    }
    if filters:
        args["filters"] = ";".join(filters)
    if kind == "search":
        args.update(sort="-views", maxResults=25)
    result = api.request(ANALYTICS, args)
    if not result.get("rows"):
        return 0
    columns = [c["name"] for c in result["columnHeaders"]]
    with db.transaction():
        if "day" not in dims.split(","):
            db.execute(
                """DELETE FROM observation WHERE platform='youtube' AND account=%s
                          AND publication=%s AND kind=%s AND first_day=%s AND last_day=%s""",
                (account, video, kind, start, end),
            )
        for row in result.get("rows", []):
            data = dict(zip(columns, row, strict=True))
            day = data.pop("day", None)
            label = "|".join(str(data.pop(d)) for d in dims.split(",") if d != "day")
            save(db, account, video, kind, day or start, day or end, label, data)
    return len(result["rows"])


def collect_subject(db, api, account, video, published, cursor, today):
    end = today - DAY
    earliest = max(
        published or date(2000, 1, 1),
        date.fromisoformat(api.cfg.get("since", str(today - 90 * DAY))),
    )
    if end < earliest:
        return
    start = max(earliest, today - 30 * DAY)
    def daily(lo, hi, history=False):
        complete = True
        for group in DAILY:
            try:
                query(db, api, account, video, lo, hi, "daily", "day", group, history=history)
            except Unavailable:
                api.partial = True
                complete = False
        return complete

    daily(start, end)
    before = min(cursor or start, start)
    if before > earliest:
        back = max(earliest, before - 90 * DAY)
        if daily(back, before - DAY, True):
            before = back
    db.execute(
        """UPDATE subject SET cursor_day=%s,collected=now()
                  WHERE platform='youtube' AND account=%s AND publication=%s""",
        (before, account, video),
    )
    reports = [
        (
            "type",
            "day,creatorContentType",
            "views,engagedViews,estimatedMinutesWatched",
        ),
        (
            "traffic",
            "insightTrafficSourceType",
            "views,engagedViews,estimatedMinutesWatched",
        ),
        (
            "search",
            "insightTrafficSourceDetail",
            "views",
            "insightTrafficSourceType==YT_SEARCH",
        ),
        ("country", "country", "views,estimatedMinutesWatched"),
        ("device", "deviceType", "views,estimatedMinutesWatched"),
        ("audience", "ageGroup,gender", "viewerPercentage"),
    ]
    if video:
        reports.append(
            (
                "retention",
                "elapsedVideoTimeRatio",
                "audienceWatchRatio,relativeRetentionPerformance",
            )
        )
    if api.cfg.get("monetary"):
        reports.append(("revenue", "day", MONEY))
    for report in reports:
        try:
            query(db, api, account, video, start, end, *report)
        except Unavailable:
            print("rapport indisponible", report[0], file=sys.stderr)
            api.partial = True


def reach(db, api, account, found):
    job = api.cfg.get("reach_job")
    if not job:
        return
    if not job.replace("-", "").replace("_", "").isalnum():
        raise ValueError()
    base = REPORTING + "/" + job
    if api.request(base)["reportTypeId"] != "channel_reach_basic_a1":
        raise ValueError()
    reports = sorted(
        api.pages(base + "/reports", "reports"), key=lambda r: r["createTime"]
    )
    for report in reports:
        stamp = report["createTime"]
        if db.execute(
            """SELECT 1 FROM observation WHERE platform='youtube' AND account=%s
                        AND publication='' AND kind='import' AND segment=%s""",
            (account, stamp),
        ).fetchone():
            continue
        if api.remaining < 15:
            break
        url = report["downloadUrl"]
        if (
            urlparse(url).scheme != "https"
            or urlparse(url).hostname != "youtubereporting.googleapis.com"
        ):
            raise ValueError()
        data = api.request(url, download=True)
        if data.startswith(b"\x1f\x8b"):
            data = gzip.decompress(data)
        with db.transaction():
            for row in csv.DictReader(io.StringIO(data.decode("utf-8-sig"))):
                video = row["video_id"]
                if row["channel_id"] == account and video and video in found:
                    day = date.fromisoformat(row["date"])
                    save(
                        db,
                        account,
                        video,
                        "reach",
                        day,
                        day,
                        "",
                        {
                            k: v
                            for k, v in row.items()
                            if k.startswith("video_thumbnail_")
                        },
                    )

            day = date.today()
            save(db, account, "", "import", day, day, stamp, {})


def purge(db, accounts):
    db.execute("""DELETE FROM observation WHERE platform='youtube'
                  AND kind='import' AND last_day < current_date-65""")
    db.execute(
        """DELETE FROM subject WHERE platform='youtube'
                  AND (verified <= current_date-29 OR NOT (account=ANY(%s::text[])))""",
        (list(accounts),),
    )


def run(db, accounts, today):
    if not isinstance(accounts, dict):
        raise TypeError()
    purge(db, accounts)
    failed = False
    for account, cfg in accounts.items():
        try:
            api = Google(cfg)
            with db.transaction():
                found = inventory(db, api, account, today)
            try:
                reach(db, api, account, found)
            except (Unavailable, KeyError, ValueError, OSError):
                failed = True
                print("rapport Reach indisponible", file=sys.stderr)
            queue = db.execute(
                """SELECT publication,published,cursor_day FROM subject
                WHERE platform='youtube' AND account=%s
                ORDER BY (publication='') DESC, collected NULLS FIRST, published DESC, publication""",
                (account,),
            ).fetchall()
            for args in queue:
                if api.remaining < 18:
                    break
                try:
                    collect_subject(db, api, account, *args, today)
                except Unavailable:
                    failed = True
                    print("rapport quotidien indisponible", file=sys.stderr)
            failed |= api.partial
            if api.remaining < 18:
                failed = True
                print("budget atteint, reprise au prochain passage", file=sys.stderr)
        except Revoked:
            db.execute(
                "DELETE FROM subject WHERE platform='youtube' AND account=%s",
                (account,),
            )
            failed = True
            print("autorisation invalide, données supprimées", file=sys.stderr)
        except (
            KeyError,
            ValueError,
            TypeError,
            RuntimeError,
            Limit,
            Unavailable,
            psycopg.Error,
            OSError,
        ) as exc:
            failed = True
            print("échec de collecte", type(exc).__name__, file=sys.stderr)
    return int(failed)


if __name__ == "__main__":
    with psycopg.connect(os.environ["SOCIAL_DB"], autocommit=True) as db:
        with db.transaction():
            db.execute(Path(sys.argv[1]).read_text())
        channels = json.loads(
            (Path(os.environ["CREDENTIALS_DIRECTORY"]) / "channels").read_text()
        )
        db.execute("""INSERT INTO collection_run VALUES (true,clock_timestamp(),NULL,'running')
            ON CONFLICT(singleton) DO UPDATE SET started=excluded.started, finished=NULL,status='running'""")
        status = "error"
        try:
            code = run(db, channels, datetime.now(PACIFIC).date())
            status = "partial" if code else "ok"
        finally:
            db.execute("UPDATE collection_run SET finished=clock_timestamp(),status=%s", (status,))
        sys.exit(code)
