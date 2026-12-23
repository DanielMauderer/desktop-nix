---
name: lis-checks
description: How to run and read the LIS repo's local checks (typos, oxlint, prettier, typecheck, eslint, vitest, migration check, Angular build) in the laboratory-information-system repo and its worktrees, and which failures are known noise. Load before verifying any LIS change, in /ticket step 6, fix-mr-comments, fix-pipeline and after resolving merge conflicts; and whenever `npm run precommit`, `check`, typos, typecheck or a spec run fails in a way that may not be yours.
user-invocable: false
---

# Run and read the LIS checks

Past sessions lost the most time here on one detour. `npm run precommit` stops
at the first step (`typos`) on German words in files nobody touched. The agent
then pulls the steps out of `package.json`, runs them by hand and "proves" the
failure predates its edits with `git stash; typos; git stash pop`. The stash is
shared by all worktrees, so never do that. Use the commands below.

Everything runs in the devShell: prefix `direnv exec . ` unless your shell
already has it.

## The fast path

| What | Command | Notes |
| --- | --- | --- |
| All static checks, in parallel | `direnv exec . check > .cache/check.log 2>&1` | Prints `✓`/`✗` per step (typos, oxlint, fmt-check, typecheck, lint), then the logs of the failed ones (summary: `grep -a -e ✓ -e ✗ .cache/check.log`). Same steps as `npm run precommit`, but it doesn't stop at the first failure. |
| Format | `direnv exec . npx prettier --write <files>` | `fmt` exists, but it always formats the whole repo (`prettier --write . "$@"`). |
| Lint fix | `direnv exec . oxlint --fix <files>` | Use the **devShell** oxlint (pinned 1.86). `npx oxlint` pulls an unpinned 1.97 from the npx cache (Daniel's decision 2026-12-10, though the repo rule still says npx). |
| eslint on files | `direnv exec . npx eslint <files>` | The whole repo: `lint` (cached). |
| Typecheck | `direnv exec . typecheck` | Backend and frontend tsc, incremental. `npm run typecheck` is uncached and can run out of memory. If so, `NODE_OPTIONS=--max-old-space-size=8192`. |
| Specs | `direnv exec . npx vitest run <spec files or module dir>` | Run the specs you touched plus those of the modules you changed. The whole suite only for cross-cutting changes. |
| Angular templates | `direnv exec . npm run frontend:build` | The **only** check that type-checks templates. tsc and the specs don't. Run it after any template change. |
| Migrations | `MIKRO_ORM_MIGRATIONS_SNAPSHOT_NAME=.snapshot-lis direnv exec . npm run database:check-migration` | Without the pin, a worktree compares against its own empty DB and always says "Changes detected". |
| Everything CI checks | `direnv exec . just pipeline` | check + migration check + tests. Main checkout only; in a worktree use the pinned migration check above. |

Write long output to a log under `.cache/` (ignored) and read the relevant part
from there, rather than piping the whole run into the context.

**Run them at the same time, in the background.** `check`, `frontend:build`,
a spec run and the migration check each take one to four minutes and don't
need each other's results. Start them as background commands, each into its own
log, keep working, and read the logs when they report back. Two limits:

- **One spec run per test DB prefix at a time.** Parallel runs keep their own
  database clones (`TEST_DB_RUN_ID`), but share the template database named by
  `POSTGRES_TEST_DB_PREFIX`, which every run recreates at its start. A second
  run at the same time needs its own prefix in the environment: the
  worktree's own prefix (from `.env`) plus `-p<n>`, e.g.
  `POSTGRES_TEST_DB_PREFIX=lis-test-1a2b3c4d-p2 direnv exec . npx vitest run …`.
  `wt rm` (yaam's `d`/`D`) drops every database named `<prefix>-*`, so these
  are cleaned up with the worktree; any other name is left behind.
  The device-gateway template is not covered: `apps/device-gateway/test-db-config.ts`
  hard-codes `device-gateway-test` (the `DEVICE_GATEWAY_TEST_DB_PREFIX` that
  `wt` sets is never read), and every run's global setup recreates it, in
  every worktree. Run gateway specs (`apps/device-gateway/`) one at a time,
  and rerun a gateway DB failure from a parallel run on its own before
  calling it yours. `check` and
  `frontend:build` use no database and can run next to any spec run.
- **Other revisions in scratch worktrees, not by switching.** To check several
  branches (the parts of a stack), give each its own scratch worktree
  (`lis-scratch-worktree`, each run with its own prefix) and run them all at once.
  `git checkout <part> && typecheck`, part after part, in one worktree is
  what made past stack verifications take the longest.

## Verification budget for review fixes

This applies to fix-mr-comments, a fix on an open MR, and carrying a fix up a
stack. The MR's pipeline runs the whole suite, so locally run only:

1. `check` (all static checks).
2. The specs of the modules the fix touches:
   `direnv exec . npx vitest run <module dirs>`.
3. If the fix adds or changes a migration or an entity, the pinned
   `database:check-migration` from the table. Then apply it to the worktree's
   dev DB: `direnv exec . wt db-ensure` the first time, otherwise
   `direnv exec . npm run database:run-migration`.
4. If it changes a template, `frontend:build`.

Don't run the whole suite (`npm run test`, `just pipeline`) for a review fix.
This is true even when the repo's post-change-cleanup rule asks for repo-wide
tests on a `server/database/**` or migration change. Daniel decided this on
2026-12-22, and CI is that run. Say in the report that the full suite was left
to CI. If a fix's specs fail in a way that points elsewhere, run the wider set
then, and say why.

## Known noise (not your failure)

- **typos on untouched files.** Compare against your own files only:
  `direnv exec . typos --force-exclude <changed files>`. Get the list from
  `git diff --name-only origin/main...HEAD` plus `git status --short`. If
  those pass, the rest is pre-existing. Say so, don't fix unrelated files. There is
  no `npx typos`. Without `--force-exclude`, typos ignores the excludes of
  `_typos.toml` for paths named on the command line, and flags the generated
  `.snapshot-lis.json` and German texts under `frontend/`.
- **`ECONNREFUSED 127.0.0.1:9855` at vitest teardown**, with a global-setup
  warning: the device-gateway Postgres is down. LIS specs still run. Report it,
  don't fix infrastructure.
- **DB specs fail to connect at all**: the shared containers are down or lost
  their host ports. Don't start or recreate them from a worktree. Tell Daniel.
  The fix is `podman compose` from the **main checkout** with its
  `docker-compose.override.yml`; without the override there are no published ports.
  They normally run from login on (`systemctl --user status lis-services`). If
  compose fails with "requested access … `lis_lis-rustfs`" or a missing
  rabbitmq image, the local override predates main's move of the dev-only
  services into `docker-compose.override.yml.example`. Tell Daniel to re-copy
  the example.
- **typecheck errors that exist on main.** Check whether the erroring files
  differ from main: `git diff --quiet origin/main -- <file>`. During a merge,
  compare with `MERGE_HEAD`. Unchanged files mean the error is pre-existing.
  Report it with the evidence.
- **Type errors right after a rebase, merge or fast-forward that changed
  `package-lock.json`** (Renovate moves main several times a day): run
  `direnv exec . npm ci` first, then check again.
- **CI only:** `npm error signal SIGKILL` at the end of the test job is the
  runner's memory limit, not a failing test. See fix-pipeline.

## Never

- `npx mikro-orm migration:create --dump` as a "dry run". It writes the
  migration and a `.snapshot-lis_1.json` anyway. Use the pinned
  `database:check-migration`.
- `npm run seed` or `just seed` to get data. `just seed` now drops the dev DB
  first (`migration:fresh --drop-db`), and seeding publishes AMQP events on the
  shared broker.
- `git stash` to compare with the old state. Use `git diff origin/main` or a
  scratch checkout (`lis-scratch-worktree`).
- Edit test expectations to make a failing test pass.

## Prove a new test catches the bug (red check)

For a bug fix, show the test fails without the fix. Revert only the fix in the
working tree (`git diff -- <source file>` and reverse it with the Edit tool),
run the spec, see it fail for the right reason, then restore the fix and run it
green. Mention the red run in the report or MR.

A test that pins one property of new code (the column a query orders by, a key
of a join or of a window's partition) needs its red run against the **new**
code with only that property changed. A run against the previous
implementation shows that the two differ somewhere, not that the test holds the
property. Seen 2026-12-23 (DEV-5866): a case that "fails with the old query"
still passed when the new query was ordered by the wrong column; an independent
reviewer found it. Put the temporary change back with the Edit tool and confirm
with `git diff --quiet -- <source file>`.

A seeder service that needs nothing but the EntityManager (`QcSeederService`
in `development-scripts/db-debug-seeder/`) can be exercised without
`npm run seed`: a throwaway spec under `server/` builds it by hand
(`new QcSeederService(em.fork())`) and runs it against the isolated test
database. Delete the spec before committing. This does not hold for the rest of
`seed.ts`, which publishes events.
