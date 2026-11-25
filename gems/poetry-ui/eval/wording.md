# The check-wording run

Written 2026-11-25, before any unit was generated.

## The question

The text an agent reads (the AGENTS.md section, the usage skill, the llms.txt
usage rule) ended with one rule: check comes last. Until 2026-11-25 the rule
named `bin/rails poetry:check`, which boots the app. It now names
`bin/poetry check <the files you wrote>`, which gives the same findings
without the boot.

Does the new wording change what an agent does? Three things are read:

1. Whether the agent checks at all, and whether its check comes after its
   last write.
2. The errors left in the page it hands over.
3. What the unit costs: turns, seconds, dollars.

## Where the wording can matter

Only for an agent that has a shell and no MCP server. With the server on its
belt an agent used the MCP `check` tool in 10 to 12 of 12 page-scale briefs
(the `g-control` and `g-treatment` runs), whatever the text said. So this run
uses the shell belt (`POETRY_BENCH_SHELL=1`): `Read,Glob,Grep,Write,Skill`
and two commands, `bin/poetry` and `bin/rails`. No MCP server is configured
and the fixture's own `bin/check` is not written.

Both commands run in the fixture under both wordings:

- `bin/poetry` is the real command line. The fixture has no bundle of its
  own, so the launcher borrows the agent gem's and says where the app is.
- `bin/rails` answers `poetry:check` alone, through the gem checkout's task,
  as `bin/check` does in the standing hosts. Measured in the fixture before
  the run: 1.8 s for that task on one page, 0.7 s for `bin/poetry check`. In
  an app the earlier wording costs the app's own boot.

The fixture's notes say only that the two commands run here. The rule itself
is what tells the agent how to check.

## The arms

One host, two wordings (`POETRY_BENCH_CHECK_WORDING`):

- `rails`: the wording from before 2026-11-25, put back in the three texts.
- `poetry`: the shipped wording.

Everything else is the same: the 12 page-scale briefs
(`POETRY_BENCH_SPEC=pagescale`), the Poetry host only
(`POETRY_BENCH_ARMS=poetry`), the one generation prompt, the model
(`claude-sonnet-5`) and the turn budget (40). Three trials of each wording:
72 units.

There is no judge and no raw-Tailwind arm. The question is what the agent
did and what it left, and both are read mechanically.

## What is read

From each unit's ordered tool calls (the manifest's `trace`):

- **checked**: it ran `bin/poetry check` or `bin/rails poetry:check`.
- **checked last**: its last check came after its last `Write`.
- **which command**.

From the page it wrote: the errors `poetry check` finds in it.

From the manifest: turns, seconds, dollars.

## Predictions, written before the run

Pooled over three trials, 36 units a wording. "No worse" allows a margin of
two units.

- **P1.** Agents given the new wording check last no less often than agents
  given the earlier one.
- **P2.** No more pages with an error left under the new wording than under
  the earlier one.
- **P3.** A unit takes less time under the new wording (median seconds).

What I expect: P1 and P2 hold, with little difference between the wordings.
Earlier runs found that wording alone rarely moves an agent (a conditional
instruction was followed in 3 of 31 runs). P3 is less sure: the check is
faster, but a unit's time is mostly the model's.

A result against the new wording is reported as it is, and the wording goes
back.

## Commands

    # one trial of one wording (six of these: rails-1..3, poetry-1..3)
    POETRY_BENCH_SPEC=pagescale POETRY_BENCH_ARMS=poetry POETRY_BENCH_SHELL=1 \
      POETRY_BENCH_CHECK_WORDING=rails POETRY_BENCH_DATE=2026-11-25-wording/rails-1 \
      POETRY_BENCH_HOSTS=/tmp/ui-eval-wording/rails-1 \
      bundle exec rake eval:benchmark:generate

    # the result, from the six manifests and the pages
    POETRY_WORDING_RUN=2026-11-25-wording bundle exec rake eval:wording:report

Real token cost: about $75 for the 72 units, approved before the run. Never
in CI.

## The result (2026-11-25)

72 units, none errored: three trials of each wording, run alternately.
`eval/results/2026-11-25-wording/` holds the six manifests, the pages and
`results.json`.

| | Earlier wording (`bin/rails poetry:check`) | Shipped wording (`bin/poetry check`) |
|---|---|---|
| Units | 36 | 36 |
| Ran a check | 9 | 16 |
| by trial | 1, 4, 4 | 4, 5, 7 |
| Its last check came after its last write | 9 | 16 |
| Tried a check | 9 | 19 |
| Pages with an error left | 1 | 1 |
| Median seconds a unit | 196 | 209 |
| Median turns | 21 | 24 |
| Cost | $28.63 | $32.52 |

- **P1 held.** Agents given the shipped wording checked last more often: 16
  of 36 against 9 of 36, and more in each pair of trials. Three more tried
  and were refused by this harness: they typed `./bin/poetry check`, and the
  belt allows `bin/poetry`. In an app that command runs.
- **P2 held.** One page with errors under each wording. Both came from an
  agent that never checked. No page that was checked had an error left.
- **P3 failed.** A unit took longer under the shipped wording, not less, and
  cost 14% more. More agents checked, and a check is a turn or two. The
  command being faster does not show at this scale.

What I expected was little difference. That was wrong about P1: the wording
moved how often an agent checks. Seven units in 36 is a suggestive
difference, not a settled one (a two-proportion test gives about p = 0.08 for
"ran a check", p = 0.02 for "tried one").

The larger finding is the level, under either wording. With a shell and no
MCP server most agents never ran a check: 27 of 36 under the earlier wording,
20 of 36 under the shipped one. With the MCP `check` tool on the belt, 10 to 12
of 12 did. A rule in a text is followed by some; a tool on the belt is used
by nearly all. The check hook is what covers an agent that does not run the
check itself, and the fixture's shell belt has no hook.

Which command an agent ran followed its text: 7 of the 9 under the earlier
wording ran `bin/rails poetry:check`, 15 of the 16 under the shipped one ran
`bin/poetry check`.

### What the run cost

$61.15 for the 72 units. A further $2.24 was spent on two units that were
run and not kept (a smoke unit, and one whose transcript stopped the first
start of the run), and at most $4.20 on three units that were in flight when
that start stopped and never reported what they spent. At most $67.59 in
all, against the $75 expected.

The stop was the harness's own fault: the trace read a transcript line whose
`message` is plain text as an object. It is fixed, with a test, and the five
units already recorded were kept.

### For the next run on this belt

- Allow `./bin/poetry` and `./bin/rails` as well as the bare paths.
- The belt has no hook. A run with the installed treatment on the shell belt
  would say what an agent without MCP gets from an install as it is.

## The same belt with the hook

Written 2026-11-25, after the result above and before any unit of this run.

The larger finding above was that most agents with a shell and no MCP server
never run the check. An install leaves more than text, though: the check hook
runs after every template an agent writes and once more at its finish, whether
the agent checks or not. This run asks what such an agent gets from an install
as it is.

### The arms

The shell belt as above, with the installed treatment
(`POETRY_BENCH_INSTALLED=1`): the hook script and its registration for Claude
Code, byte for byte what `poetry:editor` writes. The hook calls
`bin/poetry check`, which in this fixture is the command line itself. One
trial of each wording, the 12 page-scale briefs: 24 units, about $25,
approved before the run.

The belt is the one the first run used, `./bin/poetry` still refused, so the
two runs differ by the hook alone.

### What is read

The same as above. And, from the transcripts kept beside each unit's host,
whether the hook sent the agent a report of errors.

### Predictions, written before the run

- **H1.** No page is left with an error.
- **H2.** Where the hook reports an error to the agent, the page it hands
  over has none.
- **H3.** A unit costs no more than 15% above the same wording's units in the
  first run.

### What this run cannot show

Without the hook 2 pages in 72 were left with errors. At that rate 24 units
would hold fewer than one, so "none" here would not show that the hook lowers
it. The run can show that the hook works end to end for this agent, what it
costs, and whether an error it reports gets fixed.

### Commands

    POETRY_BENCH_SPEC=pagescale POETRY_BENCH_ARMS=poetry POETRY_BENCH_SHELL=1 \
      POETRY_BENCH_INSTALLED=1 POETRY_BENCH_CHECK_WORDING=rails \
      POETRY_BENCH_DATE=2026-11-25-wording-hook/rails-1 \
      POETRY_BENCH_HOSTS=/tmp/ui-eval-wording-hook/earlier-1 \
      bundle exec rake eval:benchmark:generate

    POETRY_WORDING_RUN=2026-11-25-wording-hook bundle exec rake eval:wording:report
