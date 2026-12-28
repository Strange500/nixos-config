"""Run only against a disposable database, with a pre-created socialreader role."""

import os
import sys
import unittest
from datetime import date, timedelta
from pathlib import Path
from unittest.mock import Mock, patch

import psycopg

MODULE = Path(__file__).resolve().parents[2] / "modules/server/postiz"
sys.path.insert(0, str(MODULE))
import collect as c


class Collect(unittest.TestCase):
    def setUp(self):
        self.db = psycopg.connect(os.environ["TEST_DB"], autocommit=True)
        self.addCleanup(self.db.close)
        self.db.execute("BEGIN")
        self.addCleanup(self.db.execute, "ROLLBACK")
        for _ in range(2):
            self.db.execute((MODULE / "schema.sql").read_text())
        self.today = date(2026, 1, 31)

    def test_inventory_history_and_removal(self):
        def fake(api, url, params=None, **kwargs):
            if url.endswith("/channels"):
                return {
                    "items": [
                        {
                            "id": "a",
                            "contentDetails": {"relatedPlaylists": {"uploads": "list"}},
                            "statistics": {},
                        }
                    ]
                }
            if url.endswith("/playlistItems"):
                return {"items": [{"contentDetails": {"videoId": "v"}}]}
            if url.endswith("/videos"):
                return {
                    "items": [
                        {
                            "id": "v",
                            "snippet": {
                                "channelId": "a",
                                "publishedAt": "2026-01-01T10:00:00Z",
                            },
                            "statistics": {"viewCount": "91"},
                        }
                    ]
                }
            self.assertEqual(url, c.ANALYTICS)
            dims = params["dimensions"].split(",")
            metrics = params["metrics"].split(",")
            rows = []
            if dims == ["day"]:
                rows = [
                    [(date(2026, 1, 1) + timedelta(days=i)).isoformat()]
                    + [2] * len(metrics)
                    for i in range(30)
                ]
            elif dims == ["elapsedVideoTimeRatio"]:
                rows = [[0.2, 0.7, 0.5]]
            return {
                "columnHeaders": [{"name": k} for k in dims + metrics],
                "rows": rows,
            }

        with patch.object(c.Google, "request", fake):
            for _ in range(2):
                self.assertEqual(c.run(self.db, {"a": {}}, self.today), 0)
        self.assertEqual(
            self.db.execute("SELECT views FROM milestones ORDER BY horizon").fetchall(),
            [(2,), (14,), (60,)],
        )
        self.assertEqual(
            self.db.execute(
                "SELECT count(*) FROM observation WHERE kind='retention'"
            ).fetchone(),
            (1,),
        )
        with patch.object(c.Google, "request", side_effect=c.Revoked):
            self.assertEqual(c.run(self.db, {"a": {}}, self.today), 1)
        self.assertEqual(
            self.db.execute("SELECT count(*) FROM observation").fetchone(), (0,)
        )

    def test_expiry(self):
        self.db.execute("""INSERT INTO subject(platform,account,publication,verified)
        VALUES ('youtube','old','',current_date-30),('youtube','other','',current_date)""")
        c.purge(self.db, {"old": {}})
        self.assertEqual(
            self.db.execute("SELECT count(*) FROM subject").fetchone(), (0,)
        )

    def test_backfill(self):
        self.db.execute(
            "INSERT INTO subject(platform,account,publication) VALUES ('youtube','a','')"
        )
        api = c.Google({"since": "2025-01-01"})
        with patch.object(c, "query") as query:
            c.collect_subject(self.db, api, "a", "", None, None, self.today)
            self.assertEqual(
                query.call_args_list[1].args[4:6],
                (date(2025, 10, 3), date(2025, 12, 31)),
            )

    def test_reach(self):
        self.db.execute(
            "INSERT INTO subject(platform,account,publication) VALUES ('youtube','a','v')"
        )
        api = c.Google({"reach_job": "job"})
        api.request = Mock(
            side_effect=[
                {"reportTypeId": "channel_reach_basic_a1"},
                {
                    "reports": [
                        {
                            "createTime": "2026",
                            "downloadUrl": "https://youtubereporting.googleapis.com/media",
                        }
                    ]
                },
                b"date,channel_id,video_id,video_thumbnail_impressions,video_thumbnail_impressions_ctr\n20260102,a,v,120,0.1\n",
            ]
        )
        self.db.execute(
            "INSERT INTO subject(platform,account,publication) VALUES ('youtube','a','')"
        )
        c.reach(self.db, api, "a", {"v"})
        self.assertEqual(
            self.db.execute(
                "SELECT metrics->>'video_thumbnail_impressions' FROM observation WHERE kind='reach'"
            ).fetchone(),
            ("120",),
        )

    @patch("collect.time.sleep")
    @patch("collect.requests.request")
    def test_refresh_retry_limit(self, request, sleep):
        api = c.Google(
            {"client_id": "", "client_secret": "", "refresh_token": "", "budget": 3}
        )
        request.side_effect = [
            Mock(
                status_code=200, json=lambda: {"access_token": "", "expires_in": 3600}
            ),
            Mock(status_code=429, text="", headers={}),
            Mock(status_code=200, json=lambda: {"ok": 1}),
        ]
        self.assertEqual(api.request(c.DATA), {"ok": 1})
        sleep.assert_called_once()
        with self.assertRaises(c.Limit):
            api.request(c.DATA)

    def test_reader(self):
        self.assertEqual(
            self.db.execute("""SELECT has_table_privilege('socialreader','observation','SELECT'),
            has_table_privilege('socialreader','observation','INSERT'),
            has_table_privilege('socialreader','subject','SELECT')""").fetchone(),
            (True, False, False),
        )


if __name__ == "__main__":
    unittest.main()
