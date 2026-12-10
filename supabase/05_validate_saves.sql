-- Hardening from the QA pass. Replaces jp_save_scores, jp_my_scores and
-- jp_host_import; nothing else changes.
--
-- 1. Scores must be whole numbers 1 to 5. Before this, anyone with the judge
--    code could save "abc" or 3.5, and the ::int cast in jp_results would then
--    fail for everyone once results were revealed; or 99, to skew standings.
-- 2. A judge's key must look like one this page generates (16+ characters)
--    and can never be an imported scorecard's key ('imported:<name>'), which is
--    guessable from the public judge list. Before this, anyone with the judge
--    code could read or overwrite an imported scorecard.
-- 3. A scorecard needs a judge name, so standings and published results agree.

create or replace function judging.valid_entries(p jsonb)
returns boolean language sql immutable set search_path = '' as $fn$
  select p is not null
     and jsonb_typeof(p) = 'object'
     and octet_length(p::text) <= 200000
     and not exists (
       select 1 from jsonb_each(p) as pe(pid, e)
        where jsonb_typeof(pe.e) <> 'object'
           or exists (
             select 1 from jsonb_each(pe.e) as f(k, v)
              where f.k not in ('concept','innovation','impact','presentation','awards','notes')
                 or (f.k in ('concept','innovation','impact','presentation')
                     and not (jsonb_typeof(f.v) = 'number' and f.v::text ~ '^[1-5]$'))
                 or (f.k = 'awards'
                     and (jsonb_typeof(f.v) <> 'array'
                          or jsonb_array_length(f.v) > 50
                          or exists (select 1 from jsonb_array_elements(f.v) a(x)
                                      where jsonb_typeof(a.x) <> 'string' or length(a.x #>> '{}') > 120)))
                 or (f.k = 'notes'
                     and (jsonb_typeof(f.v) <> 'string' or length(f.v #>> '{}') > 10000))));
$fn$;
revoke all on function judging.valid_entries(jsonb) from public, anon, authenticated;

create or replace function judging.valid_token(p text)
returns boolean language sql immutable set search_path = '' as $fn$
  select p is not null and length(btrim(p)) between 16 and 100 and btrim(p) not like 'imported:%';
$fn$;
revoke all on function judging.valid_token(text) from public, anon, authenticated;

create or replace function public.jp_save_scores(p_code text, p_token text, p_name text, p_entries jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare e judging.events%rowtype;
begin
  if not judging.valid_token(p_token) then return jsonb_build_object('ok', false, 'reason', 'bad_token'); end if;
  if not judging.valid_entries(p_entries) then return jsonb_build_object('ok', false, 'reason', 'bad_entries'); end if;
  select * into e from judging.events
   where lower(btrim(judge_code)) = lower(btrim(coalesce(p_code,''))) limit 1;
  if not found then return jsonb_build_object('ok', false, 'reason', 'bad_code'); end if;
  if not e.scoring_open then return jsonb_build_object('ok', false, 'reason', 'closed'); end if;
  if coalesce(btrim(p_name),'') = '' then return jsonb_build_object('ok', false, 'reason', 'no_name'); end if;
  insert into judging.scores (event_id, judge_token, judge_name, entries, updated_at)
  values (e.id, btrim(p_token), left(btrim(p_name), 120), p_entries, now())
  on conflict (event_id, judge_token) do update
    set judge_name = excluded.judge_name,
        entries    = excluded.entries,
        updated_at = now();
  return jsonb_build_object('ok', true);
end $fn$;

create or replace function public.jp_my_scores(p_code text, p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare e judging.events%rowtype; s judging.scores%rowtype;
begin
  select * into e from judging.events
   where lower(btrim(judge_code)) = lower(btrim(coalesce(p_code,''))) limit 1;
  if not found then return jsonb_build_object('ok', false); end if;
  if not judging.valid_token(p_token) then return jsonb_build_object('ok', true, 'scores', null); end if;
  select * into s from judging.scores
   where event_id = e.id and judge_token = btrim(p_token) limit 1;
  if not found then return jsonb_build_object('ok', true, 'scores', null); end if;
  return jsonb_build_object('ok', true, 'scores',
    jsonb_build_object('judgeName', s.judge_name, 'entries', s.entries));
end $fn$;

create or replace function public.jp_host_import(p_host_code text, p_name text, p_entries jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare e judging.events%rowtype;
begin
  select * into e from judging.events
   where lower(btrim(host_code)) = lower(btrim(coalesce(p_host_code,''))) limit 1;
  if not found then return jsonb_build_object('ok', false); end if;
  if coalesce(btrim(p_name),'') = '' or not judging.valid_entries(p_entries) then
    return jsonb_build_object('ok', false, 'reason', 'bad_input'); end if;
  insert into judging.scores (event_id, judge_token, judge_name, entries, updated_at)
  values (e.id, 'imported:' || lower(btrim(p_name)), btrim(p_name), p_entries, now())
  on conflict (event_id, judge_token) do update
    set judge_name = excluded.judge_name, entries = excluded.entries, updated_at = now();
  return jsonb_build_object('ok', true);
end $fn$;

-- Same grants as before (create or replace keeps them; restated for a fresh install).
revoke all on function public.jp_save_scores(text,text,text,jsonb), public.jp_my_scores(text,text),
  public.jp_host_import(text,text,jsonb) from public;
grant execute on function public.jp_save_scores(text,text,text,jsonb), public.jp_my_scores(text,text),
  public.jp_host_import(text,text,jsonb) to anon, authenticated;
