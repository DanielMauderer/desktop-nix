---
name: lis-handbook
description: Read the medicalvalues LIS engineering handbook (origin/main of /home/maudi/git/handbook) completely in two or three tool calls, without touching its checkout. Load whenever the LIS coding-guidelines rule asks for the handbook (before writing or changing LIS code, an MR or a test), in /ticket, fix-mr-comments and fix-pipeline runs, and for any question about LIS conventions (layers, naming, repositories, testing, merge requests, adapters, routes).
user-invocable: false
---

# Read the LIS handbook fast

The repo rule (`.claude/rules/coding-guidelines.md`) requires reading the
**whole** handbook from `origin/main` before code changes. Past sessions spent
10–25 calls on it: a `for` loop the worktree guard refused, then one `git show`
per page, sometimes only `head -60` of each page (which breaks the rule). Do it
like this instead.

The handbook is at `/home/maudi/git/handbook`, a sibling of the **main
checkout** (not of a ticket worktree, so `../handbook` is wrong there). Never
check out, pull, stash or reset in it. It may hold Daniel's own work.

## 1. Fetch and list

```bash
git -C /home/maudi/git/handbook fetch origin main
git -C /home/maudi/git/handbook ls-tree -r --name-only origin/main
```

If the fetch fails (offline), use the last fetched `origin/main` and say so.

## 2. Read every page in one call

Pass every top-level `.md` from the listing to a single `git show`. Take the
list from step 1, since new pages appear without README links. As of
2026-12-22 that is (README says: `module.md` first):

```bash
git -C /home/maudi/git/handbook show origin/main:README.md origin/main:module.md origin/main:router.md origin/main:consumer.md origin/main:service.md origin/main:repository.md origin/main:general-rules.md origin/main:testing.md origin/main:merge-requests.md origin/main:adapter.md origin/main:routes.md origin/main:command-naming-convention.md origin/main:examples/README.md origin/main:examples/general/README.md origin/main:examples/shared-feature/README.md
```

That's about 1,800 lines. Read the output completely; don't truncate it with
`head`. (`.claude-review.md` in that repo is the review bot's instructions for
handbook MRs, not a page. Skip it.)

**Review fixes read less.** In fix-mr-comments, a fix on an open MR, or
fix-pipeline, the whole handbook was already read when the MR was written.
Read only `README.md`, `general-rules.md` and the pages of the layers the fix
changes:

| The fix changes | Pages |
| --- | --- |
| A router or DTO | `router.md` |
| A consumer | `consumer.md` |
| A service | `service.md` |
| An entity, repository or migration | `repository.md` |
| A spec | `testing.md` |

Pass them to one `git show`. Skip step 3 unless the comment points at a
pattern from the examples. Daniel decided this on 2026-12-22; the repo rule's
"whole handbook" stays in force for new work (/ticket).

## 3. Read the example that matches the work

One more `git show` with all files of the matching example:

| You are writing | Example |
| --- | --- |
| A feature module (router → service → repository) | `examples/general/order/` |
| A consumer of AMQP events | `examples/general/order-validation/` |
| Code shared by feature modules, transactions | `examples/shared-feature/` (and its `shared/notification/`) |
| Entities, factories | `examples/general/database/` |

List the files with `ls-tree` and pass them all to one `git show`.

## Applying it

- **must** is required. **should** is the default; state the reason when you
  deviate (it goes into the MR notes).
- The handbook wins over nearby legacy code for the parts you change.
- Before finishing, check your diff against it the way the review bot will.

A handbook change itself: branch off `origin/main` in a **scratch** worktree of
the handbook repo (not Daniel's checkout). Check the page renders into the combined
file with `sh scripts/build-handbook-file.sh <out>` run in that worktree. Open a
draft MR with Daniel as assignee and no reviewer.
