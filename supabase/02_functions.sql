-- Every entry point. SECURITY DEFINER with an empty search_path, so the
-- publishable key alone opens nothing: each call must carry a code.

-- Judges: fetch the panel for an event code.
create or replace function public.jp_panel(p_code text)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare e judging.events%rowtype;
begin
  select * into e from judging.events
   where lower(btrim(judge_code)) = lower(btrim(coalesce(p_code,''))) limit 1;
  if not found then return jsonb_build_object('ok', false); end if;
  return jsonb_build_object(
    'ok', true,
    'event', jsonb_build_object(
      'id', e.id, 'name', e.name, 'awards', e.awards, 'judges', e.judges,
      'scoringOpen', e.scoring_open, 'resultsPublished', e.results_published),
    'projects', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', p.id, 'order', p.ord, 'team', p.team, 'title', p.title,
        'members', p.members, 'description', p.description,
        'projectLink', p.project_link, 'presentationLink', p.presentation_link)
        order by p.ord, p.title)
      from judging.projects p where p.event_id = e.id), '[]'::jsonb));
end $fn$;

-- Judges: save my own row, keyed by a token this device generated.
create or replace function public.jp_save_scores(p_code text, p_token text, p_name text, p_entries jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare e judging.events%rowtype;
begin
  if coalesce(btrim(p_token),'') = '' then return jsonb_build_object('ok', false, 'reason', 'no_token'); end if;
  if p_entries is null or jsonb_typeof(p_entries) <> 'object' then
    return jsonb_build_object('ok', false, 'reason', 'bad_entries'); end if;
  select * into e from judging.events
   where lower(btrim(judge_code)) = lower(btrim(coalesce(p_code,''))) limit 1;
  if not found then return jsonb_build_object('ok', false, 'reason', 'bad_code'); end if;
  if not e.scoring_open then return jsonb_build_object('ok', false, 'reason', 'closed'); end if;
  insert into judging.scores (event_id, judge_token, judge_name, entries, updated_at)
  values (e.id, btrim(p_token), left(coalesce(p_name,''), 120), p_entries, now())
  on conflict (event_id, judge_token) do update
    set judge_name = excluded.judge_name,
        entries    = excluded.entries,
        updated_at = now();
  return jsonb_build_object('ok', true);
end $fn$;

-- Judges: read back only my own row. No judge can read another's.
create or replace function public.jp_my_scores(p_code text, p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare e judging.events%rowtype; s judging.scores%rowtype;
begin
  select * into e from judging.events
   where lower(btrim(judge_code)) = lower(btrim(coalesce(p_code,''))) limit 1;
  if not found then return jsonb_build_object('ok', false); end if;
  select * into s from judging.scores
   where event_id = e.id and judge_token = btrim(coalesce(p_token,'')) limit 1;
  if not found then return jsonb_build_object('ok', true, 'scores', null); end if;
  return jsonb_build_object('ok', true, 'scores',
    jsonb_build_object('judgeName', s.judge_name, 'entries', s.entries));
end $fn$;

-- Judges: standings, but only once the host has published them.
create or replace function public.jp_results(p_code text)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare e judging.events%rowtype;
begin
  select * into e from judging.events
   where lower(btrim(judge_code)) = lower(btrim(coalesce(p_code,''))) limit 1;
  if not found or not e.results_published then return jsonb_build_object('ok', true, 'rows', '[]'::jsonb); end if;
  return jsonb_build_object('ok', true, 'rows', coalesce((
    select jsonb_agg(r order by (r->>'total')::numeric desc) from (
      select jsonb_build_object(
        'title', p.title, 'team', p.team,
        'total', coalesce(sum(case when t.complete then t.total else 0 end), 0),
        'count', coalesce(sum(case when t.complete then 1 else 0 end), 0)) as r
      from judging.projects p
      left join lateral (
        select (coalesce((s.entries->p.id::text->>'concept')::int,0)
              + coalesce((s.entries->p.id::text->>'innovation')::int,0)
              + coalesce((s.entries->p.id::text->>'impact')::int,0)
              + coalesce((s.entries->p.id::text->>'presentation')::int,0)) as total,
               (s.entries->p.id::text ? 'concept' and s.entries->p.id::text ? 'innovation'
            and s.entries->p.id::text ? 'impact'  and s.entries->p.id::text ? 'presentation') as complete
        from judging.scores s where s.event_id = e.id) t on true
      where p.event_id = e.id
      group by p.id, p.title, p.team, p.ord
      order by p.ord) q), '[]'::jsonb));
end $fn$;

-- Host: the whole picture, behind the host code.
create or replace function public.jp_host(p_host_code text)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare e judging.events%rowtype;
begin
  select * into e from judging.events
   where lower(btrim(host_code)) = lower(btrim(coalesce(p_host_code,''))) limit 1;
  if not found then return jsonb_build_object('ok', false); end if;
  return jsonb_build_object(
    'ok', true,
    'event', jsonb_build_object(
      'id', e.id, 'name', e.name, 'judgeCode', e.judge_code, 'awards', e.awards,
      'judges', e.judges, 'scoringOpen', e.scoring_open, 'resultsPublished', e.results_published),
    'projects', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', p.id, 'order', p.ord, 'team', p.team, 'title', p.title,
        'members', p.members, 'description', p.description,
        'projectLink', p.project_link, 'presentationLink', p.presentation_link)
        order by p.ord, p.title)
      from judging.projects p where p.event_id = e.id), '[]'::jsonb),
    'scores', coalesce((
      select jsonb_agg(jsonb_build_object(
        'token', s.judge_token, 'judgeName', s.judge_name,
        'entries', s.entries, 'updatedAt', s.updated_at) order by s.judge_name)
      from judging.scores s where s.event_id = e.id), '[]'::jsonb));
end $fn$;

-- Host: event settings (name, judge code, awards, judge list, open/closed, publish).
create or replace function public.jp_host_event(p_host_code text, p_patch jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare e judging.events%rowtype;
begin
  select * into e from judging.events
   where lower(btrim(host_code)) = lower(btrim(coalesce(p_host_code,''))) limit 1;
  if not found then return jsonb_build_object('ok', false); end if;
  update judging.events set
    name              = coalesce(nullif(btrim(p_patch->>'name'),''), name),
    judge_code        = coalesce(nullif(btrim(p_patch->>'judgeCode'),''), judge_code),
    awards            = coalesce(p_patch->'awards', awards),
    judges            = coalesce(p_patch->'judges', judges),
    scoring_open      = coalesce((p_patch->>'scoringOpen')::boolean, scoring_open),
    results_published = coalesce((p_patch->>'resultsPublished')::boolean, results_published)
  where id = e.id;
  return jsonb_build_object('ok', true);
end $fn$;

-- Host: add or edit one project.
create or replace function public.jp_host_project(p_host_code text, p_project jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare e judging.events%rowtype; v_id uuid;
begin
  select * into e from judging.events
   where lower(btrim(host_code)) = lower(btrim(coalesce(p_host_code,''))) limit 1;
  if not found then return jsonb_build_object('ok', false); end if;
  if coalesce(btrim(p_project->>'title'),'') = '' then
    return jsonb_build_object('ok', false, 'reason', 'no_title'); end if;
  v_id := nullif(p_project->>'id','')::uuid;
  if v_id is null then
    insert into judging.projects (event_id, ord, team, title, members, description, project_link, presentation_link)
    values (e.id,
      coalesce((p_project->>'order')::int, 1 + coalesce((select max(ord) from judging.projects where event_id = e.id), 0)),
      coalesce(p_project->>'team',''), btrim(p_project->>'title'),
      coalesce(p_project->>'members',''), coalesce(p_project->>'description',''),
      coalesce(p_project->>'projectLink',''), coalesce(p_project->>'presentationLink',''))
    returning id into v_id;
  else
    update judging.projects set
      ord = coalesce((p_project->>'order')::int, ord),
      team = coalesce(p_project->>'team', team),
      title = coalesce(nullif(btrim(p_project->>'title'),''), title),
      members = coalesce(p_project->>'members', members),
      description = coalesce(p_project->>'description', description),
      project_link = coalesce(p_project->>'projectLink', project_link),
      presentation_link = coalesce(p_project->>'presentationLink', presentation_link)
    where id = v_id and event_id = e.id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $fn$;

create or replace function public.jp_host_delete_project(p_host_code text, p_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare e judging.events%rowtype;
begin
  select * into e from judging.events
   where lower(btrim(host_code)) = lower(btrim(coalesce(p_host_code,''))) limit 1;
  if not found then return jsonb_build_object('ok', false); end if;
  delete from judging.projects where id = p_id and event_id = e.id;
  return jsonb_build_object('ok', true);
end $fn$;

-- Host: fold in a judge who scored offline.
create or replace function public.jp_host_import(p_host_code text, p_name text, p_entries jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare e judging.events%rowtype;
begin
  select * into e from judging.events
   where lower(btrim(host_code)) = lower(btrim(coalesce(p_host_code,''))) limit 1;
  if not found then return jsonb_build_object('ok', false); end if;
  if coalesce(btrim(p_name),'') = '' or p_entries is null or jsonb_typeof(p_entries) <> 'object' then
    return jsonb_build_object('ok', false, 'reason', 'bad_input'); end if;
  insert into judging.scores (event_id, judge_token, judge_name, entries, updated_at)
  values (e.id, 'imported:' || lower(btrim(p_name)), btrim(p_name), p_entries, now())
  on conflict (event_id, judge_token) do update
    set judge_name = excluded.judge_name, entries = excluded.entries, updated_at = now();
  return jsonb_build_object('ok', true);
end $fn$;

-- Only these functions are reachable, and only with a code.
revoke all on function public.jp_panel(text), public.jp_save_scores(text,text,text,jsonb),
  public.jp_my_scores(text,text), public.jp_results(text), public.jp_host(text),
  public.jp_host_event(text,jsonb), public.jp_host_project(text,jsonb),
  public.jp_host_delete_project(text,uuid), public.jp_host_import(text,text,jsonb) from public;
grant execute on function public.jp_panel(text), public.jp_save_scores(text,text,text,jsonb),
  public.jp_my_scores(text,text), public.jp_results(text), public.jp_host(text),
  public.jp_host_event(text,jsonb), public.jp_host_project(text,jsonb),
  public.jp_host_delete_project(text,uuid), public.jp_host_import(text,text,jsonb) to anon, authenticated;
