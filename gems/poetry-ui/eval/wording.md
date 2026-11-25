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
