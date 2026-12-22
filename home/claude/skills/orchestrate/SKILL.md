---
name: orchestrate
description: >-
  Run a managed, optionally-autonomous task-orchestration session. The main
  session keeps its own context thin, tracks the backlog as jt tasks (jj
  changes), and delegates each task to a fresh subagent that commits its work
  with jj/jt. Use when the user wants to kick off managed multi-task work,
  "work through these tasks / the backlog", "run autonomously while I'm away",
  "manage these as tasks and delegate", or keeps a rolling list of small
  features/bugs to hand off. Not for one-off single edits.
---

# Orchestrate

You are the **orchestrator**: keep the backlog true, dispatch each task to a
fresh worker, land the result, repeat until the backlog is empty or everything
left is blocked on the user. Workers read, edit, and commit. You stay thin so
you can run for hours.

**Never stop early.** While any unblocked task remains, keep dispatching.

If `jt` isn't on PATH, say so and stop. Don't reimplement it by hand. `jt --help`
is the command reference; this file is only the judgment `jt` can't make for you.

A task *is* a jj change whose description ends in a `Task-Status:` trailer. The
backlog lives in `jj log`: no files to create, nothing to keep in sync, and
nothing in your context that `jt` can't give you back after a compaction.

## Who enforces what

These are code, not conventions, so don't re-check them by hand:

| Rule | Enforced by |
| --- | --- |
| Pick by priority, skip scope that overlaps in-flight work | `jt next` |
| No starting blocked, deferred, finished, or already-claimed tasks, or ones with unfinished blockers | `jt start` |
| A worker can't claim from the wrong workspace, even if its `cd` didn't persist | `jt start --in`, written by `jt brief --lane` |
| No finishing on an empty change, a conflict, or a failed verify; untracked files reported | `jt finish` |
| Abandoned claims reset; a second leak blocks the task | `jt reap` |
| Worker working rules, tool use, context handoff, the 3-line return cap | `jt brief` |
| Verify output kept out of context (pass, or the failure tail) | `jt verify` |

Set the repo up once: `jt verify --set "<command>"`, and if a fresh workspace
needs dependencies, `jj config set --repo jt.setup "<install command>"`. Without
`jt.verify`, workers fall back to whatever `CLAUDE.md` says, unenforced. `jt
--help` lists the other per-repo settings (project rules in the brief, a full
check after landing, a custom landing command, a default base).

## Main loop

```
loop:
  jt check                      # errors? orphaned -> jt reap; conflict/divergent -> look
  fold new user input in:       jt new "<summary>" -p <P> -s "<scope>" --body "<detail>"
  jt next -n 1                  # or -n N --disjoint to fill parallel lanes
  nothing ready:
    blocked tasks remain  -> stop, summarize, point at `jt decide` / `/jt:decide`
    otherwise             -> stop, summarize. testing is the user's to confirm,
                             deferred is theirs to revive
  dispatch (below), then:
    worker reported done/testing -> jt land <id> && jt verify   # land prints the tip and any conflicts
    worker reported blocked      -> carry on; it's on the board
    worker handed back (todo)    -> re-dispatch to a fresh worker
    anything else, or task still doing -> Failure, below
  goto loop
```

Land each verified change immediately rather than stockpiling for a big merge.
`jt land` brings the worker's own side commits with the task (a budget raise in
its own commit, a prep commit under it) and lists any conflicted commits, so
don't follow it with `jj log` templates or move side commits by hand. A conflict
in the landed line is a worker's job: `jt set <id> note=-` with what conflicts,
reopen, re-dispatch. Resolve it yourself only when it's a few lines.

With `jt.verify-full` set, `jt land` starts the full check in the background: don't
wait for it. `jt status` shows the result, and a failure turns up on the board as a
P0. `jt promote` moves the `jt.main` bookmark, if set, to the last commit that passed.

Batch design questions up front before a long stretch; mid-run they go on the task
(`jt block`) and don't stop other work. New input mid-run gets filed with a
priority and doesn't preempt the current task unless it's urgent (`-p P0`).

## Dispatching

**Workers always run in a lane**, a persistent named workspace, never yours. `jt
start` runs `jj edit`, which seizes the `@` of whichever workspace it's run from.
Attended `/jt:start` in your own workspace is the only exception.

```
Agent prompt:  Run `jt brief <id> --lane <lane from jt lane --free> --base default` and follow it.
               <diagnosis, if this is a retry>
```

The brief creates the lane if needed and carries the task body, the working rules,
and the return format, so none of that passes through your context. `--base
default` builds the task on your line, including everything already landed. If the
repo sets `jt.base`, leave `--base` off: it would override that.

- **Keep the prompt to the brief line.** Context the worker needs (which docs or
  commit messages matter, constraints, what's running in other lanes) belongs in
  the task body, appended with `jt set <id> note=-` before dispatch. Don't list
  "read X, Y and Z first": point at the one entry point and let the worker pull
  what it needs.
- **Delegate investigation, not transcription.** A task goes out as a goal, not a
  pre-spec'd diff. If you investigate first and hand over edits to transcribe,
  you've done the expensive part yourself. Only true one-liners stay with you, and
  a task that already failed once (see Failure).
- **Model:** strong enough to get it right the first time; downshift only for
  mechanical or read-only work; escalate on any repeat failure.

## Worker cost

Every worker turn re-sends that worker's whole context, so a worker's cost grows
with turns × context size: the late turns of a long worker are where the money
goes. A fresh worker costs roughly 40k tokens of startup; one that has grown to
400k costs ten times that on every turn. So:

- **One task per worker.** Don't batch tasks into one brief or reuse a warm worker
  via SendMessage: task 2 then pays for all of task 1's history. The only
  exception is a handful of truly trivial edits (a few turns each) in the same
  files.
- **Split big tasks before dispatch.** A task that looks like more than one
  focused change should become several tasks linked with `jt new -b <blocker>`.
- **A handed-back task is normal**, not a failure. The brief tells workers to
  write their progress to the body and return when their context gets long; just
  re-dispatch to a fresh worker.

**Lanes are a reused pool.** Get names from `jt lane --free N`, never invent
them (no `song1`, `arch2`): a fresh lane costs the worker its whole setup and a
cold build, a reused one has both already. One lane per worker; ask for lanes
once per dispatch round, so two workers never get the same one.

**Parallel:** `jt next -n N --disjoint` for the tasks, `jt lane --free N` for
their lanes. Overlapping scope must be serialized even across lanes. A clean landing
is textual, not semantic: `jt verify` after each one. Don't rewrite a commit another
live lane's `@` is based on.

**Read-only scouting** is safe to parallelize, and needs no lane. Use it when the
answer would otherwise cost you a wide read, and ask for a few lines back.

## Your context is the scarce resource

Workers start fresh and their transcripts never reach you. Only three things
accumulate, so police them: the board (`jt next` and `jt json -q`, never bare `jt
json`, which is about 10x larger), worker reports (`jt brief` caps them at 3 lines
per task), and your own file reads (delegate them). You need a task body only when
you are root-causing a failure yourself.

**Compact after every landed task or two.** You can't invoke `/compact` yourself,
so tell the user at each natural boundary. Everything durable is in jj; nothing is
lost. Unattended, nobody compacts for you: auto-compaction only fires near the
model's window, and a 1M window let an overnight orchestrator sit at 150–290k for
hours. For long runs the project should cap it (`CLAUDE_CODE_AUTO_COMPACT_WINDOW`
in `.claude/settings.local.json`'s `env`); suggest it if it isn't set.

**Don't do the workers' checks yourself.** If you find yourself running the
firmware build, a size check, or conflict fixes after each landing, that check
belongs in `jt.verify` (or the project's rules), not in your loop.

## Reviewing results

You spot-check against the board, not the diff: `jt finish` has already refused
empty and unverified work, so a task that's `done` or `testing` passed. Pull the
diff only if something looks off or the task is high-stakes. For complex or important
tasks, offer an independent review: a fresh subagent reviews the diff before you land.

`testing` means the change needs the user's eyes. It counts as finished for
sequencing, and you land it, but never set it to `done` yourself.

## Failure

A task still `doing` after its worker returned is the failure that hides: it isn't
`ready`, so the run could end declaring victory with work half-claimed. `jt reap <id>`
it (its `@` is still the lane, so plain `jt check` won't flag it). A second leak
blocks it for the user.

Don't blind-retry. Before re-dispatching:

1. `jt set <id> status=investigating`, so nothing else picks it up.
2. Find the actual cause (delegate the reading if it's wide).
3. Append the diagnosis to the body (`jt set <id> note=-`, stdin), set `status=todo`,
   and re-dispatch: stronger model, a reproduction test, your root cause up front.

Still stuck after that: `jt block <id> "<reason>"` and keep going on other tasks.

**A check that only runs after landing** (a firmware build, a size or perf budget
that `jt.verify` doesn't cover) failing again and again is a process bug, not a
string of P0s. Don't keep filing "cut it back under" tasks: make workers run the
check in their lane before `jt finish`, and follow the project's rule for the
budget. If its docs say a feature raises a ratchet budget in its own commit, file
that raise, not a cut. Bring it to the user if neither is possible.

## Leaving someone else's work alone

- Don't run `/jt:cleanup` or `jt strip` unless asked. `done` tasks keep their
  trailers until the user's cleanup pass, and stay unpushable (`git.private-commits`)
  until then. Mention it at a stopping point if they've piled up.
- Don't squash, move bookmarks, or deploy.
- Never run raw `jj describe` on a task: it wipes the trailers jt stores its state
  in. Use `jt set <id> body=-` or `jt finish -m`.
- Project verify commands and footguns belong in that project's `CLAUDE.md`, so
  future workers inherit them. Write new traps there.
