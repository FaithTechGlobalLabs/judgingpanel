-- Judges: who on the panel has finished, for the summary a judge sees once
-- they have scored every project. Names and counts only: no scores, totals or
-- notes leave the database, so blind judging holds. Additive; nothing else
-- calls it, and the page hides the panel-progress card if it is missing.
create or replace function public.jp_panel_status(p_code text)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare e judging.events%rowtype; n_proj int;
begin
  select * into e from judging.events
   where lower(btrim(judge_code)) = lower(btrim(coalesce(p_code,''))) limit 1;
  if not found then return jsonb_build_object('ok', false); end if;
  select count(*) into n_proj from judging.projects where event_id = e.id;
  return jsonb_build_object(
    'ok', true,
    'projects', n_proj,
    'scoringOpen', e.scoring_open,
    'resultsPublished', e.results_published,
    'judges', coalesce((
      select jsonb_agg(jsonb_build_object('name', x.judge_name, 'scored', x.scored,
                                          'done', n_proj > 0 and x.scored >= n_proj)
                       order by x.judge_name)
      from (
        select s.judge_name, max((
          select count(*) from judging.projects p
           where p.event_id = e.id
             and s.entries->p.id::text ? 'concept'
             and s.entries->p.id::text ? 'innovation'
             and s.entries->p.id::text ? 'impact'
             and s.entries->p.id::text ? 'presentation')) as scored
        from judging.scores s
        where s.event_id = e.id and btrim(s.judge_name) <> ''
        group by s.judge_name) x), '[]'::jsonb));
end $fn$;

revoke all on function public.jp_panel_status(text) from public;
grant execute on function public.jp_panel_status(text) to anon, authenticated;
