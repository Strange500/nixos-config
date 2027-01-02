REVOKE ALL ON DATABASE socialstats FROM PUBLIC;
GRANT CONNECT ON DATABASE socialstats TO socialreader;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;

-- An empty publication identifies the channel. Never mix channel and video totals.
CREATE TABLE IF NOT EXISTS subject (
  platform text NOT NULL, account text NOT NULL, publication text NOT NULL,
  published date, verified date NOT NULL DEFAULT current_date,
  collected timestamptz, cursor_day date,
  PRIMARY KEY (platform, account, publication)
);
CREATE TABLE IF NOT EXISTS observation (
  platform text NOT NULL, account text NOT NULL, publication text NOT NULL,
  kind text NOT NULL, first_day date NOT NULL, last_day date NOT NULL,
  segment text NOT NULL, metrics jsonb NOT NULL,
  PRIMARY KEY (platform, account, publication, kind, first_day, last_day, segment),
  FOREIGN KEY (platform, account, publication) REFERENCES subject ON DELETE CASCADE,
  CHECK (first_day <= last_day)
);
CREATE OR REPLACE VIEW daily AS
SELECT platform, account, publication, first_day AS day,
  (metrics->>'views')::bigint AS views,
  (metrics->>'engagedViews')::bigint AS engaged,
  (metrics->>'likes')::bigint AS likes,
  (metrics->>'comments')::bigint AS comments,
  (metrics->>'shares')::bigint AS shares,
  (metrics->>'subscribersGained')::bigint AS gained,
  (metrics->>'subscribersLost')::bigint AS lost,
  (metrics->>'estimatedMinutesWatched')::numeric AS minutes
FROM observation WHERE kind='daily';

CREATE OR REPLACE VIEW milestones AS
SELECT platform, account, publication, published, horizon,
  count(*) AS reported_days, sum(views) AS views, sum(engaged) AS engaged,
  sum(likes) AS likes, sum(comments) AS comments, sum(shares) AS shares,
  sum(minutes) AS minutes, sum(gained) AS gained, sum(lost) AS lost
FROM daily JOIN subject USING(platform,account,publication)
CROSS JOIN (VALUES (1),(7),(30)) AS h(horizon)
WHERE day >= published AND day < published + horizon
  AND published + horizon <= (now() AT TIME ZONE 'America/Los_Angeles')::date
GROUP BY platform, account, publication, published, horizon;

GRANT SELECT ON observation,daily,milestones TO socialreader;

CREATE TABLE IF NOT EXISTS manual_swipe (
  platform text NOT NULL DEFAULT 'youtube' CHECK(platform='youtube'),
  account text NOT NULL, publication text NOT NULL CHECK(publication <> ''),
  swipe numeric(5,2) NOT NULL CHECK(swipe BETWEEN 0 AND 100),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(platform,account,publication),
  FOREIGN KEY(platform,account,publication) REFERENCES subject ON DELETE CASCADE
);
GRANT SELECT,INSERT,UPDATE,DELETE ON manual_swipe TO socialreader;

CREATE TABLE IF NOT EXISTS report_status (
 platform text NOT NULL DEFAULT 'youtube', account text NOT NULL, publication text NOT NULL,
 report text NOT NULL, checked timestamptz NOT NULL DEFAULT clock_timestamp(),
 first_day date NOT NULL, last_day date NOT NULL, status text NOT NULL, row_count int,
 PRIMARY KEY(platform,account,publication,report),
 FOREIGN KEY(platform,account,publication) REFERENCES subject ON DELETE CASCADE
);
CREATE TABLE IF NOT EXISTS collection_run (
 singleton boolean PRIMARY KEY CHECK(singleton), started timestamptz NOT NULL,
 finished timestamptz, status text NOT NULL
);
GRANT SELECT ON report_status,collection_run TO socialreader;
CREATE OR REPLACE VIEW dashboard_subject AS
 SELECT platform,account,publication,published,verified,collected FROM subject
 WHERE platform='youtube' AND verified > current_date-29;
GRANT SELECT ON dashboard_subject TO socialreader;
REVOKE SELECT ON subject FROM socialreader;
