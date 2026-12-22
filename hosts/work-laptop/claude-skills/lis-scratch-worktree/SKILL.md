---
name: lis-scratch-worktree
description: Run LIS code at another commit or branch (old vs new behaviour, a parent branch of a stack, a branch Daniel has checked out, a red/green check against main) in a throwaway detached git worktree with working node_modules, .env and isolated test databases, without touching Daniel's checkout or a ticket worktree; plus clean-up. Load when you need to build, test or inspect a second revision of the laboratory-information-system repo, or when the checkout you work in is on another branch or mid-merge.
user-invocable: false
---

# Scratch worktree for a second LIS revision

Use this when you need code at another revision running: tests on the parent
branch, "did this fail before?", a branch that's checked out elsewhere, or when
the ticket worktree was switched to another branch under you. Never use
`git stash` or a `git switch` in a checkout someone else uses for this.

For only **reading** a file at another revision, skip all of this:
`git show <ref>:<path>`, or `git diff <a> <b> -- <path>`.

Also use it in an MR's own worktree (`.claude/worktrees/<slug>-mr`). Seen
2026-12-22: such a worktree had no `.envrc`, `.env`, `node_modules` or
`justfile` (it is not made by `wt new`), and auto mode refused `npm ci` in it.
Don't set it up. Build and verify in a scratch checkout of the MR's branch that
takes `node_modules`, `.env` and the devShell from the ticket's stack worktree
(the stack shares one lockfile), then bring the diff back with `git apply`. Tell
Daniel the worktree has no setup.

## Create

Location: the session's job tmp dir (`~/.claude/jobs/<id>/tmp/`) or the
scratchpad. **Not** under `.claude/worktrees/`: the worktree guard refuses that,
and `wt` owns that directory.

```bash
git worktree add --detach <tmp>/scratch <ref>
ln -s <source checkout>/node_modules <tmp>/scratch/node_modules
cp <source checkout>/.env <tmp>/scratch/.env
```

- **Detached**, so the branch stays free for Daniel to check out.
- `node_modules` is ignored, so the symlink doesn't show up in git. If the
  revision has a different `package-lock.json`, the symlinked modules may not
  match. Say so if results look off, or run `npm ci` in the scratch dir instead
  (slow, about 2 min).
- `.env` is required: vitest loads `<root>/.env` (`vitest.config.ts`). Without
  it every DB spec fails ("tests fail only because the scratch worktree has no
  .env").

There is no `.envrc` in the scratch dir, so take the devShell from the source
checkout: run tools as `direnv exec <source checkout> <cmd>` with the scratch
dir as the working directory, and git as `git -C <tmp>/scratch …`.

If `git worktree add` is not possible (HEAD moving under you, guard refusal),
`git archive <ref> | tar -x -C <tmp>/scratch` gives a plain copy for reading and
running specs (no git operations).

## Run tests without colliding with other runs

The test DBs are named after `POSTGRES_TEST_DB_PREFIX`. The global setup
**recreates** the template DB `<prefix>` (`migration:fresh --drop-db`) on every
run, so two runs with the same prefix destroy each other's template. Give the
scratch run its own prefix. The environment wins over `.env` (dotenv doesn't
override set variables):

```bash
cd <tmp>/scratch && POSTGRES_TEST_DB_PREFIX=lis-scratch-<short id> direnv exec <source checkout> npx vitest run <specs>
```

Keep the prefix short, since Postgres names max out at 63 characters (the run
adds `-<run id>-<n>`).

## Get a change back

- From scratch to the real branch:
  `git -C <tmp>/scratch diff --output=<tmp>/change.patch`, then
  `git apply <tmp>/change.patch` in the real checkout once it's back on the
  branch and clean.
- If it stays away: commit in the scratch checkout and
  `git -C <tmp>/scratch push origin HEAD:refs/heads/<branch>` (only a
  fast-forward, never forced, and only with Daniel's OK to push).

## Clean up

```bash
rm <tmp>/scratch/node_modules          # the symlink first, so nothing follows it
git worktree remove --force <tmp>/scratch
```

The vitest teardown drops the run's clone DBs but leaves the template DB
`<prefix>`. Drop it (only your own prefix, never `lis-test*` of others):

```bash
podman exec lis_postgres_1 psql -U <user from POSTGRES_URL> -d postgres -c 'DROP DATABASE IF EXISTS "lis-scratch-<short id>" WITH (FORCE)'
```

In a `/ticket` background session (its rules forbid touching podman), skip the drop. Name the
leftover DB in the report instead.

Say in the report that a scratch checkout was used and that it's removed.
