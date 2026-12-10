-- Judging panel: schema. Tables are locked down entirely; every read and write
-- goes through a SECURITY DEFINER function that demands a code, so the
-- publishable key shipped in the page grants nothing on its own.

create schema if not exists judging;

create table if not exists judging.events (
  id                uuid primary key default gen_random_uuid(),
  slug              text unique not null,
  name              text not null,
  judge_code        text not null,
  host_code         text not null,
  awards            jsonb not null default '[]'::jsonb,
  judges            jsonb not null default '[]'::jsonb,
  scoring_open      boolean not null default true,
  results_published boolean not null default false,
  created_at        timestamptz not null default now()
);

create table if not exists judging.projects (
  id                uuid primary key default gen_random_uuid(),
  event_id          uuid not null references judging.events(id) on delete cascade,
  ord               integer not null default 1,
  team              text not null default '',
  title             text not null,
  members           text not null default '',
  description       text not null default '',
  project_link      text not null default '',
  presentation_link text not null default ''
);
create index if not exists projects_event_idx on judging.projects(event_id, ord);

create table if not exists judging.scores (
  id          uuid primary key default gen_random_uuid(),
  event_id    uuid not null references judging.events(id) on delete cascade,
  judge_token text not null,
  judge_name  text not null default '',
  entries     jsonb not null default '{}'::jsonb,
  updated_at  timestamptz not null default now(),
  unique (event_id, judge_token)
);
create index if not exists scores_event_idx on judging.scores(event_id);

-- RLS on, and deliberately no policies: direct table access is denied to
-- anon and authenticated alike. The functions below are the only way in.
alter table judging.events   enable row level security;
alter table judging.projects enable row level security;
alter table judging.scores   enable row level security;

revoke all on schema judging from public, anon, authenticated;
revoke all on all tables in schema judging from public, anon, authenticated;
