---
name: build-incremental
description: Build a job's spec in thin, verifiable slices - plan the slices, then implement, test, verify and commit one at a time, touching only what the spec needs.
---

# Incremental implementation

Adapted from agent-skills' `incremental-implementation` (github.com/addyosmani/agent-skills,
commit e997ac5, MIT, see `LICENSE-agent-skills`). Rewritten for the software factory's
`builder`: nobody answers questions while you work, and your plan and notes go in
`build.md`, never in the repo.

## Plan the slices first

Before you write code, break the spec into slices and write them under `## Plan` in
`build.md`. A slice is the smallest piece that leaves the branch working and
testable. For each one give:

- what it does, in one line
- the acceptance criteria from `spec.md` it satisfies (by number)
- how you'll verify it: the test, command or page check
- the files you expect to touch

Order them so each builds on the last. Prefer, in this order:

1. **Vertical slices**: one complete path through the stack (data, logic, UI) per
   slice, so each delivers something that works end to end.
2. **Risk first**: when one part is uncertain (an unfamiliar API, a tricky query),
   make it the first slice, so a dead end shows up before the rest is built on it.
3. **Contract first**: when the change spans a boundary (an API and its client),
   define the types or interface first, then build each side against it.

One slice is fine for a small change. Every acceptance criterion must belong to a
slice. On later rounds, add slices for the fixes instead of rewriting the plan.

## The cycle, for each slice

1. **Implement** the smallest complete piece.
2. **Test**: write the test first, as the `build-tdd` skill says, then run the
   tests that cover it.
3. **Verify**: the slice's tests pass, the build still succeeds, and the criterion
   holds.
4. **Commit** the slice on its own, with a one-line message.
5. Tick it off in `## Plan` and move to the next. Carry forward; don't restart.

## Rules

- **Simplicity first.** Before writing, ask what the simplest thing that works is.
  After writing, ask: could this be fewer lines? Is each abstraction earning its
  keep? Am I building for the spec, or for a future that may never come? Three
  similar lines beat a premature abstraction. A generic event bus for one
  notification, or a config-driven form builder for three forms, is wrong.
- **Scope discipline.** Touch only what the spec requires. Don't tidy code next to
  your change, reorder imports in files you aren't changing, delete comments you
  don't understand, modernise syntax in files you only read, or add things that
  "seem useful". When you notice something worth fixing outside the spec, list it
  under `## Noticed, not touched` in `build.md` and leave it.
- **One thing per slice.** A slice changes one logical thing. A new component, a
  refactor of an old one and a build-config change are three commits, not one.
- **Keep it working.** After every slice the project builds and the existing tests
  pass. Never leave the branch broken between slices.
- **No feature flags** unless the spec asks for one. The PR lands as a whole once
  it is reviewed, so unfinished slices never reach users.
- **Safe defaults.** New behaviour defaults to the conservative choice: off,
  opt-in, least access.
- **Easy to revert.** Keep changes to existing code small and focused. Don't delete
  something and add its replacement in the same commit. A migration that the
  repo's conventions say needs a rollback gets one.

## Checks after each slice

Use the repo's own commands (from `AGENTS.md` and `factory/checks.sh`), not
defaults you assume:

- the slice does one thing, completely
- existing tests pass, the build succeeds, type checks and lint pass where the repo
  has them
- the new behaviour works
- the slice is committed

Run a command again only after the code has changed. Re-running it on unchanged
code tells you nothing.

## Red flags

- more than about 100 lines written without running a test
- unrelated changes in one slice, or "while I'm here" edits outside the spec
- skipping the test or verify step to go faster
- a broken build or failing tests between slices
- large uncommitted changes piling up
- an abstraction before the third use needs it, or a new utility file for a
  one-off

## Before you finish

- every slice in `## Plan` is ticked, and each was tested and committed
- the full `factory/checks.sh` passes
- every acceptance criterion holds, with evidence in `build.md`
- `git status --porcelain` prints nothing
