"""Small, fixed projections for local readers, with no arbitrary SQL."""

import argparse
import html
import json
import os
from datetime import date

import psycopg
from psycopg.rows import dict_row

TOTALS = """sum(views) views, sum(engaged) engaged, sum(likes) likes,
sum(comments) comments, sum(shares) shares, sum(minutes) minutes,
sum(gained) gained, sum(lost) lost"""
REPORTS = {
    "accounts": (
        "daily",
        "day",
        "account," + TOTALS,
        "AND publication='' GROUP BY account ORDER BY views DESC",
    ),
    "videos": (
        "daily",
        "day",
        "account,publication," + TOTALS,
        "AND publication<>'' GROUP BY account,publication ORDER BY views DESC",
    ),
    "trend": ("daily", "day", "*", "ORDER BY day DESC,account,publication"),
    "milestones": (
        "milestones",
        "published",
        "*",
        "ORDER BY published DESC,account,publication,horizon",
    ),
    "detail": (
        "observation",
        "last_day",
        "account,publication,first_day,last_day,kind,segment,metrics",
        "AND kind=%(kind)s ORDER BY last_day DESC,account,publication,segment",
    ),
    "retention": (
        "observation",
        "last_day",
        "first_day,last_day,segment::numeric position, metrics->>'audienceWatchRatio' ratio, metrics->>'relativeRetentionPerformance' relative",
        """AND kind='retention' AND last_day=(SELECT max(last_day) FROM observation
           WHERE platform='youtube' AND account=%(account)s AND publication=%(video)s
           AND kind='retention' AND last_day BETWEEN %(start)s AND %(end)s)
           ORDER BY segment::numeric""",
    ),
}


def read(db, args):
    source, day, projection, suffix = REPORTS[args.view]
    filters = ["platform='youtube'", f"{day} BETWEEN %(start)s AND %(end)s"]
    if args.account:
        filters.append("account=%(account)s")
    if args.video or args.view == "trend":
        filters.append("publication=%(video)s")
    statement = f"SELECT {projection} FROM {source} WHERE {' AND '.join(filters)} {suffix} LIMIT %(limit)s"
    return db.execute(statement, vars(args)).fetchall()


def render(view, rows):
    print(
        '<!doctype html><meta charset="utf-8"><title>YouTube</title>'
        "<style>body{font:16px system-ui;margin:4%;color:#16304a}table{border-collapse:collapse}"
        "td,th{padding:.6em;border-bottom:1px solid #ddd;text-align:right}th{background:#edf4fa}"
        "svg{max-width:900px;display:block}</style><h1>YouTube · " + view + "</h1>"
    )
    if not rows:
        print("Aucune donnée")
        return
    if view in ("retention", "trend"):
        points = (
            [
                (float(r["position"]), float(r["ratio"]))
                for r in rows
                if r["ratio"] is not None
            ]
            if view == "retention"
            else [
                (r["day"].toordinal(), float(r["views"]))
                for r in reversed(rows)
                if r["views"] is not None
            ]
        )
        if points:
            lo, hi = (0, 1) if view == "retention" else (points[0][0], points[-1][0])
            top = max(1, max(y for x, y in points))
            path = " ".join(
                f"{65 + 700 * (x - lo) / max(1, hi - lo):.1f},{240 - 210 * y / top:.1f}"
                for x, y in points
            )
            print(
                f'<svg viewBox="0 0 800 280"><path d="M65 30V240H765" fill="none" stroke="#aaa"/>'
                f'<polyline points="{path}" stroke="#0a806b" fill="none" stroke-width="3"/>'
                f'<text x="0" y="30">{top:.3g}</text><text x="35" y="240">0</text>'
                '<text x="65" y="268">'
                + (
                    "Fraction de la vidéo (0 → 1) · ratio de visionnage"
                    if view == "retention"
                    else "Jours · vues"
                )
                + "</text></svg>"
            )
    print(
        "<table><tr>"
        + "".join("<th>" + html.escape(k) + "</th>" for k in rows[0])
        + "</tr>"
    )
    for r in rows:
        print(
            "<tr>"
            + "".join("<td>" + html.escape(str(v)) + "</td>" for v in r.values())
            + "</tr>"
        )
    print("</table>")


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("view", choices=REPORTS)
    p.add_argument("--account")
    p.add_argument("--video", default="")
    p.add_argument("--kind", default="daily")
    p.add_argument("--start", type=date.fromisoformat, default=date(2000, 1, 1))
    p.add_argument("--end", type=date.fromisoformat, default=date.today())
    p.add_argument("--limit", type=int, default=100)
    p.add_argument("--html", action="store_true")
    args = p.parse_args()
    if not 1 <= args.limit <= 500 or (
        args.view == "retention" and not (args.video and args.account)
    ):
        p.error("limit 1..500, retention requires account and video")
    if args.html and args.view == "trend" and not args.account:
        p.error("trend chart requires account")
    with psycopg.connect(os.environ["SOCIAL_DB"], row_factory=dict_row) as db:
        db.read_only = True
        db.execute("SET LOCAL statement_timeout='5s'")
        result = read(db, args)
        if args.html:
            render(args.view, result)
        else:
            print(json.dumps(result, default=str, separators=(",", ":")))
