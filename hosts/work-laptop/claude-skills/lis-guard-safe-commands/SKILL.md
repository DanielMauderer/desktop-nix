---
name: lis-guard-safe-commands
description: Command shapes that the worktree guard of a background (`claude -w --bg`, started from yaam) session accepts in the laboratory-information-system (LIS) repo and its `.claude/worktrees/*` ticket worktrees, plus fixed paths and missing tools on this machine. Load before running git, glab, git-spice or shell commands in a LIS ticket worktree, or after a command was refused by the guard. Also says what to use instead of python3, which does not exist here.
user-invocable: false
---

# Guard-safe commands in LIS worktrees

A `claude -w … --bg` session (every `/ticket` run, and fix-mr-comments /
fix-pipeline runs inside a ticket worktree) runs behind a worktree guard. It
refuses commands it can't prove stay inside the worktree. A refused command costs
a round trip and often a confused retry, so write commands in shapes it accepts
from the start.

## Fixed paths

Use these literally. Don't compute them.

- Main checkout: `/home/maudi/git/laboratory-information-system`
- Handbook: `/home/maudi/git/handbook` (read it with the `lis-handbook` skill)
- Ticket worktrees: `/home/maudi/git/laboratory-information-system/.claude/worktrees/<slug>`
- Plans: `~/tickets/<KEY>-plan.md`
- Scratch checkouts: under the session's job tmp dir (`~/.claude/jobs/<id>/tmp/`)
  or scratchpad, **never** under `.claude/worktrees/` (refused).

## Refused

These were all refused in past runs:

- `$(…)` around git or around a `/home/maudi/git/…` path:
  `dirname "$(git rev-parse --path-format=absolute --git-common-dir)"`,
  `X=$(git rev-parse …)`.
- A `/home/maudi/git/…` path held in a variable (`H=/home/maudi/git/handbook; git -C "$H" …`)
  or used in `${PIPESTATUS…}` constructs.
- Relative escapes: `git -C ../../../../handbook …`, `cd ../handbook`.
- `cd <abs path> && …` chains, and `for f in …; do git … ; done` loops around git.
- `--body "$(cat file)"` on a **git-spice** command. The same `"$(cat file)"` on
  `glab mr update --description` is accepted.
- A script that writes into the main checkout or another worktree. Writing
  `~/tickets/` and the job tmp dir is fine; the ticket skill's
  `direnv exec . node …/render-plan.mjs` has run that way many times.

## Accepted

- One plain command per call, with literal absolute paths.
- Many objects in **one** git call, instead of a loop:
  `git -C /home/maudi/git/handbook show origin/main:README.md origin/main:general-rules.md …`
- `git -C <literal path> …` for the handbook or a scratch checkout.
- Redirect to a log file when you need the exit code or long output, then read
  the log in the next call: `direnv exec . check > .cache/check.log 2>&1`.
- `git merge-tree --write-tree --name-only origin/main <branch>`,
  `git commit --fixup=<sha>`, `git rebase --autosquash origin/main`, and
  `git worktree add --detach <job tmp>/<name> <ref>`.
- `glab api user | jq -r .username` (`glab api` has no `--jq`; only `glab mr view` does).

## Expected non-zero exits (not failures)

- `git rev-parse --abbrev-ref @{u}` exits 128 on a branch without an upstream.
  That's the answer ("no upstream"), not an error.
- `test -f …`, `grep -q …` returning 1.

## Missing tools on this machine

- **No `python3`** (NixOS, nothing language-specific on PATH). Don't try a
  `python3 - <<EOF` heredoc. It fails with exit 127, and anything chained after
  it (e.g. `&& git add`) can stage half-done work. Use the Edit tool for file
  edits, `jq` for JSON, `node -e` or an `.mjs` script for scripted transforms.
- Multi-line `perl -0pi` edits have failed repeatedly; prefer Edit.
- `npx typos` doesn't exist. `typos`, `oxlint`, `check`, `fmt`, `lint`,
  `typecheck`, psql and node live in the devShell: `direnv exec . <cmd>`.

## Don't

- `git stash`: the stash is shared by all worktrees. Use a WIP commit.
- `git fetch origin --prune` from a worktree: it prunes the shared clone's
  remote refs for everyone. Use `git fetch origin`.
- Force-push from a background session. See `lis-mr-stack`.
