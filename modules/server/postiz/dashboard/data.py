from datetime import datetime, timedelta
from zoneinfo import ZoneInfo
import psycopg
from psycopg.rows import dict_row

DB = "host=/run/postgresql port=55432 dbname=socialstats connect_timeout=3 options='-c statement_timeout=8000'"
SUMMARY = """
WITH totals AS (
 SELECT account,publication,max(first_day) FILTER(WHERE metrics->>'views' IS NOT NULL) AS through,
 count(metrics->>'views') AS days,
 jsonb_build_object(
 'views',max(first_day) FILTER(WHERE metrics->>'views' IS NOT NULL),
 'engagedViews',max(first_day) FILTER(WHERE metrics->>'engagedViews' IS NOT NULL),
 'estimatedMinutesWatched',max(first_day) FILTER(WHERE metrics->>'estimatedMinutesWatched' IS NOT NULL),
 'averageViewDuration',max(first_day) FILTER(WHERE metrics->>'averageViewDuration' IS NOT NULL),
 'averageViewPercentage',max(first_day) FILTER(WHERE metrics->>'averageViewPercentage' IS NOT NULL),
 'likes',max(first_day) FILTER(WHERE metrics->>'likes' IS NOT NULL),
 'comments',max(first_day) FILTER(WHERE metrics->>'comments' IS NOT NULL),
 'shares',max(first_day) FILTER(WHERE metrics->>'shares' IS NOT NULL),
 'subscribersGained',max(first_day) FILTER(WHERE metrics->>'subscribersGained' IS NOT NULL),
 'subscribersLost',max(first_day) FILTER(WHERE metrics->>'subscribersLost' IS NOT NULL)) AS available,

 sum((metrics->>'views')::bigint)::bigint AS views,
 sum((metrics->>'engagedViews')::bigint)::bigint AS engaged,
 sum((metrics->>'estimatedMinutesWatched')::numeric)::float AS minutes,
 sum((metrics->>'subscribersGained')::int) AS gained,
 sum((metrics->>'subscribersLost')::int) AS lost,
 sum((metrics->>'likes')::int) AS likes,
 sum((metrics->>'comments')::int) AS comments,
 sum((metrics->>'shares')::int) AS shares
 FROM observation WHERE platform='youtube' AND kind='daily' AND first_day BETWEEN %s AND %s
 GROUP BY account,publication
), latest AS (
 SELECT DISTINCT ON(account,publication) account,publication,metrics
 FROM observation WHERE platform='youtube' AND kind='snapshot'
 ORDER BY account,publication,last_day DESC
)
SELECT account,publication,published,verified,collected,available,through,days,views,engaged,minutes,gained,lost,
 likes,comments,shares,metrics->>'title' AS title,metrics->>'subscriberCount' AS subscribers,
 swipe::float,updated_at
FROM dashboard_subject LEFT JOIN totals USING(account,publication)
LEFT JOIN latest USING(account,publication)
LEFT JOIN manual_swipe USING(platform,account,publication)
WHERE platform='youtube' AND verified > current_date-29
ORDER BY views DESC NULLS LAST,published DESC
"""


def query(tool, args):
    with psycopg.connect(DB, row_factory=dict_row) as db:
        if tool == 'overview':
            end = datetime.now(ZoneInfo('America/Los_Angeles')).date() - timedelta(days=1)
            start = end - timedelta(days=args.get('days', 28)-1)
            result = db.execute(SUMMARY, (start, end)).fetchall()
            trend = db.execute("""
                SELECT account,day,views FROM daily JOIN dashboard_subject USING(platform,account,publication)
                WHERE platform='youtube' AND publication='' AND day BETWEEN %s AND %s
                AND verified > current_date-29 ORDER BY day
            """, (start, end)).fetchall()
            diagnostics = db.execute("""
                SELECT account,report,checked,first_day,last_day,status,row_count
                FROM report_status JOIN dashboard_subject USING(platform,account,publication)
                WHERE publication='' AND report NOT LIKE 'history:%'
                ORDER BY account,report
            """).fetchall()
            last = db.execute("SELECT started,finished,status FROM collection_run").fetchone()
            return dict(start=start, end=end, rows=result, trend=trend,
                        diagnostics=diagnostics, collection=last)
        key = args['account'], args['publication']
        if tool == 'retention':
            return db.execute("""
                SELECT first_day,last_day,segment::float AS x,
                (metrics->>'audienceWatchRatio')::float AS y,
                (metrics->>'relativeRetentionPerformance')::float AS relative
                FROM observation JOIN dashboard_subject USING(platform,account,publication)
                WHERE platform='youtube' AND account=%s AND publication=%s
                AND kind='retention' AND verified > current_date-29 ORDER BY x
            """, key).fetchall()
        if args['swipe'] is None:
            db.execute("DELETE FROM manual_swipe WHERE account=%s AND publication=%s", key)
        else:
            db.execute("""INSERT INTO manual_swipe(account,publication,swipe) VALUES (%s,%s,%s)
                ON CONFLICT(platform,account,publication) DO UPDATE SET
                swipe=excluded.swipe, updated_at=now()""", (*key, args['swipe']))
        return dict(saved=True)
