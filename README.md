# FaithTech Judging Panel

A judging tool for hackathons. Judges open one public link, type the event code,
pick their name and score each project. No account and no sign-in. The host sees
every score live behind a separate host code.

Live site: https://faithtechgloballabs.github.io/judgingpanel/
Host dashboard: the same address with `#host` on the end.

## Rubric

Eight criteria, scored 1 to 5, 40 points per judge per project, in two groups.

**The project**

| Criterion | Asks |
|---|---|
| Concept / Product | Does it address the challenge? Is it user-friendly? How far did they get during the event? |
| Innovation | Is the approach creative? Is the need real? Built from scratch or on existing tech? |
| Impact / Execution | How much change could it make? Is it implementable? How hard to scale? |
| Presentation | How well did the team communicate and handle questions? |

**Redemptive practice**, one per stage of the cycle in Part 4 of the FaithTech
Redemptive Technology Playbook 2.0:

| Criterion | Asks |
|---|---|
| Lament: proximity to the pain | Whose pain did they listen to directly? Did it change their understanding, or only confirm their first idea? Have they named the deeper causes? |
| Discern: was building the right response? | Did they weigh whether a product was the answer at all? Did they look to receive or repurpose before building new? Why was creating the faithful response? |
| Build: trade-offs and guardrails | What did they give up: speed, scale, data, control, reach? What guardrails against misuse? Does it strengthen real relationships rather than simulate them? |
| Steward: responsibility after today | Who tends it once the hackathon ends? What would make them stop or hand it on? What fruit would they watch for in people, product and industry? |

The Steward stage of the playbook already asks teams to present whom the product
serves, what transformation could happen, what risks remain and what
responsibility they are taking, so these are things a team should be saying in
the pitch rather than things a judge has to guess at.

Judges can also leave private notes and nominate a project for award categories.

Projects are ranked by **average** judge total: a project's total divided by the
judges who scored every criterion on it. Once every judge has scored every
project this is the same order as ranking by total, but it does not punish a
project one judge skipped.

## Host dashboard (`#host`)

- **Stage and next step**: Set up, Scoring, Locked, Revealed, with the one action
  to take next. Closing scoring and revealing results both ask first.
- **Standings**: average, per-criterion averages, spread between judges (5+
  points is flagged *Split*), and a per-judge breakdown with notes.
- **Who has scored what**: judges by projects, so you can see who to chase, plus
  each judge's average given against the panel's.
- **Award nominations** per category, with ties flagged. Refreshes every 10 s.

## Judge summary

Once a judge has scored every project they land on a summary: their own
ranking, per-criterion squares, nominations, notes, and how they scored overall.
It shows which judges have finished (never their scores) and, once the host
reveals results, the panel standings beside the judge's own scores. The page
refreshes on its own, and a score that fails to save is kept in the browser and
retried until it lands.

Every change reaches the database within a fraction of a second, and at once if
the page is refreshed, closed or put in the background. A refresh never loses
progress: a change that had not been confirmed yet is sent again on reload. The
same judge in two tabs stays in sync, and *Change judge* gives the next judge
their own scorecard instead of reusing the previous one.

## How the data is protected

The Supabase publishable key in `config.js` is meant to be in the page, and on
its own it opens nothing:

- Every table has row level security enabled with **no policies**, so the `anon`
  role cannot read or write any table directly. This is tested, not assumed.
- All access runs through `SECURITY DEFINER` functions with an empty
  `search_path`. Each one demands either the event code or the host code.
- A judge can read back only their own row, keyed by a token their own browser
  generated. The server will not return another judge's scores to them, so
  blind judging is enforced in the database rather than hidden in the interface.
- Results stay hidden from judges until the host publishes them.
- `jp_panel_status` tells judges who has finished, by name and count only.
- `jp_save_scores` accepts only whole-number scores from 1 to 5, a named judge,
  and a browser key of 16+ characters that is never an imported scorecard's
  key, so no one can read or overwrite another scorecard or break the results
  (`supabase/05_validate_saves.sql`).

## Layout

    index.html          the whole app, one file
    config.js           Supabase URL and publishable key
    fonts/              Noi Grotesk and Avril, from the FaithTech design system
    img/                FaithTech logomark and lockup
    supabase/           the SQL that built the backend, for reference

## Running another event

Add a row to `judging.events` with its own slug, name, judge code and host code,
then add that event's projects. Everything else works unchanged.
