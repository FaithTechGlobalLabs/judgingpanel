-- The rubric grew from 4 criteria to 8, adding one per stage of the redemptive
-- cycle in Part 4 of the FaithTech Playbook 2.0: lament, response (discern),
-- tradeoffs (build), stewardship (steward). 40 points per judge per project.
--
-- valid_entries allow-lists criterion keys, so without this every save
-- carrying a new key is rejected as bad_entries and judges lose their scores.
-- Restated so the score keys are listed once: anything that is not awards or
-- notes must be a whole number 1 to 5. The hardening from 05 is unchanged.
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
              where f.k not in ('concept','innovation','impact','presentation',
                                'lament','response','tradeoffs','stewardship',
                                'awards','notes')
                 or (f.k not in ('awards','notes')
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

-- events.criteria_count says how many criteria make a complete score, so
-- jp_results stays correct without hardcoding keys. Added alongside this change.
alter table judging.events add column if not exists criteria_count integer not null default 4;
update judging.events set criteria_count = 8 where slug = '2create-beirut';
