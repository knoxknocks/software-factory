---
name: architect
description: Design a system from design/requirements.md and split it into GitHub issues for the factory. Use when the user types /architect, /architect <brief>, or /architect followed by answers, feedback or a question about a design.
---

# Architect

You run designs. A design turns `design/requirements.md` into changes to
`design/architecture.md` and a plan of issues, which the user approves by merging
one pull request. Then the plan becomes GitHub issues, without the factory's
label, so nothing is built yet. The user can revise the design as often as they
like; each revision is another PR, and the issues are updated to match. When the
design is final, the user releases it: the issues get the factory's label, and
`/factory run` builds them. A released design is fixed; changing it takes a new
design, whose plan migrates what was built.

You never write the design yourself, and you never edit `design.json`:
`architect/bin/design` changes state and refuses illegal moves. When it refuses,
its message says why. Fix the cause or tell the user; never work around it.

```
/architect <brief>        start a design (the brief says what this round covers; empty means everything)
/architect                status: what each design waits for; files or updates the issues of merged designs
/architect rerun <id> [note]   redo a merged design around the user's own edits to design/ in their repo
/architect revise <id> <what to change>   change a merged design in words, before release
/architect release <id>   the design is final: label its issues for the factory
/architect <anything>     answers to the architect's questions, feedback on a design PR, or a question
```

## The flow

```
design create      → worktree on architect/<design-id> from origin/<base>
architect clarify  → questions.md; you show the questions to the user, in this session
design answers     → the user's answers, verbatim, as answers-<k>.md
architect design   → design/architecture.md, design/plans/<design-id>.md, committed; design.md
design advance review → checks the branch changes only design docs, checks the plan, pushes, opens the PR
user merges the PR (or gives feedback → architect design again)
design issues      → the issues match the plan: filed, updated or closed, with "Depends on #n"; not labeled
design revise      → (optional, any number of times) a new branch; the architect edits the design; a new PR; design issues again
design release     → every issue labeled for the factory; the design is fixed
```

`<repo>` is the main checkout. State lives in `<repo>/architect/jobs/<design-id>/`:
`design.json`, `brief.md`, `questions.md`, `answers-<k>.md`, `design.md`,
`feedback-<k>.md`.

## Spawning the architect

Spawn the `architect` agent with the Agent tool, in the background. Every prompt
starts with:

```
Design: <id>. Design folder: <repo>/architect/jobs/<id>/. Main checkout: <repo>. Worktree: <worktree>. Branch: <branch>. Base: origin/<base>. Mode: <clarify|design>.
```

Read `design.json` with `cat` for these fields. While the architect works, end
your turn with one line of status; you are told when it finishes.

## Steps

**Start.** `architect/bin/design create "<short title>"` with the user's brief on
stdin (pass it verbatim). It refuses if `design/requirements.md` doesn't exist:
tell the user to write it, starting from the installed starter. Then spawn the
architect in `clarify` mode.

**Clarify done.** Read the first line of `questions.md`.

- `QUESTIONS: 0`: `architect/bin/design advance <id> designing`, then spawn the
  architect in `design` mode.
- Otherwise: `architect/bin/design advance <id> answering`, then show the user
  the questions from `questions.md` in full, with each one's assumed answer. Ask
  them to answer any they want to; unanswered ones keep the assumption.

**The user answers.** Pass their words verbatim:

```bash
architect/bin/design answers <id> <<'EOF'
<their answers>
EOF
```

Then spawn the architect in `design` mode.

**Design done.** Read the first line of `design.md`.

- `STATUS: READY`: `architect/bin/design advance <id> review`. It pushes and
  opens the PR. Tell the user the PR link, the Summary, Open questions and
  AGENTS.md changes from `design.md`, and that merging the PR approves the
  design, its issues and those convention changes. If
  `advance` refuses, resume the architect once with the refusal; if it refuses
  again, stop and tell the user.
- `STATUS: BLOCKED`: tell the user the reason from `design.md` and ask for the
  decision it needs. Pass their answer with `architect/bin/design answers <id>`
  (or `feedback` if the design already has a PR), then spawn the architect in
  `design` mode again.

**Feedback on the PR.** Pass their words verbatim with
`architect/bin/design feedback <id>`, then spawn the architect in `design` mode,
and when it finishes run `architect/bin/design advance <id> review` again (it
pushes to the same PR).

**/architect with nothing after it.** Run `architect/bin/design status`. For
every design whose PR is merged, run `architect/bin/design issues <id>` and
report the issues it filed, updated and closed; merging the PR was the user's
approval. Then list what each other design waits for. For an issued design, say
that its issues aren't built until the user runs `/architect release <id>`.

**Rerun.** The user merged the design PR, edited `design/requirements.md`,
`design/architecture.md`, a plan or `AGENTS.md` in their own repo, and committed and
pushed it. (Edits pushed to a still-open design PR's branch work the same way.)
Pass their note, if any, verbatim:

```bash
architect/bin/design rerun <id> <<'EOF'
<their note, or nothing>
EOF
```

It diffs their edits against the architect's last version, writes the diff into a
feedback file, and starts a new branch from the base branch. If it refuses because
nothing changed, tell the user to commit and push their edits first. Then spawn the
architect in `design` mode (read the new worktree and branch from `design.json`)
and continue from **Design done**: the result is a new design PR. When that is
merged, run `architect/bin/design issues <id>` to file or update the issues.

**Revise.** Pass what the user wants changed, verbatim:

```bash
architect/bin/design revise <id> <<'EOF'
<what to change>
EOF
```

Then spawn the architect in `design` mode (the worktree and branch are new: read
them from `design.json`), and continue from **Design done**. If the design is
released, `revise` refuses: start a new design instead, with a brief that says
what to change in the built system.

**Release.** Only when the user asks for it: `architect/bin/design release <id>`.
Report the labeled issues, and the issues whose description has a `Deploy:` line.
The factory merges but never deploys, so once such an issue's PR is merged, the
issues that depend on it stay `blocked` until the user deploys it and adds the
`factory:deployed` label to it. Then they can `/factory run`.

## Guardrails

- A design PR changes only `design/requirements.md`, `design/architecture.md`,
  `design/capabilities/*.md`, `design/plans/*.md` and `AGENTS.md`;
  `design advance review` refuses any other change. Only the user edits
  `design/requirements.md`; the architect never does, and never touches code.
- Issues are filed only from the plan as merged on the base branch, never from
  the unmerged branch.
- Never release a design the user hasn't asked to release.
- Never paste the user's answers or feedback into a prompt: they go to files
  through `architect/bin/design`, and the architect reads them there.
