---
name: lis-resolve-merge-conflict
description: Resolve git merge, rebase or restack conflicts in the laboratory-information-system (LIS) repo - read the state, print only the conflict hunks, resolve the LIS-typical cases (imports, locale messages JSON, feature flag list, tRPC router, renames on main, duplicated tests), then verify and stop at staging unless told to commit or push. Load whenever the user says "fix the conflicts", a merge/rebase/git-spice restack stops on conflicts, or an MR shows "has conflicts" with main or its parent branch.
user-invocable: false
---

# Resolve merge conflicts in LIS

"Please fix the conflicts" was the most common request in past sessions, and
each one worked these steps out again. Follow them in order.

## 1. Read the state, then re-check it before writing

Daniel works in the same checkout in parallel. He may have committed the merge
or started another one since the request. So look first, and look again right
before `git add`/`git commit`.

```bash
git status --short --branch
git diff --name-only --diff-filter=U
git log -1 --format='%h %s' MERGE_HEAD          # a merge; for a rebase: REBASE_HEAD
```

`git rev-parse --git-dir` tells you where `MERGE_HEAD` / `REBASE_HEAD` /
`rebase-merge/` live in a worktree.

## 2. Look only at the hunks, and at what each side meant

```bash
awk '/^<<<<<<< /{p=1} p{print FILENAME":"NR": "$0} /^>>>>>>> /{p=0}' <file>
git log --oneline -3 MERGE_HEAD -- <file>                 # what main did to it
git diff <merge-base sha> MERGE_HEAD -- <file>            # their change in full
git diff <merge-base sha> HEAD -- <file>                  # our change in full
```

Get the merge base with `git merge-base HEAD MERGE_HEAD` first, in its own call.
In a background session, don't put `$(…)` around git (`lis-guard-safe-commands`).

## 3. Resolve: the LIS-typical cases

Edit with the Edit tool. There is no python3 here, and a failed script chained
with `git add` has staged files that still had conflict markers.

| Conflict | Resolution |
| --- | --- |
| Import blocks, NestJS `providers`/`imports` arrays, `beforeEach` setup lines | Union of both sides, deduplicated; `import type` for types. |
| `apps/frontend/src/locale/messages.json` / `messages.en.json` | Keep both sides' keys, sorted alphabetically like the file. Then validate: `node -e 'JSON.parse(require("fs").readFileSync("apps/frontend/src/locale/messages.json","utf8"))'` (both files). Keep the trailing newline. |
| `featureFlags` in `apps/frontend/src/app/environments/environment.ts` | main empties the list when flags are released. Keep main's list plus only this branch's own flag. |
| `server/lis-api/trpc/trpc.router.ts` import and router blocks | Union: both new routers stay. |
| Spec route tables / test routers | Keep both sides' entries. |
| main's side is a subset of ours (the branch already contains main's change, e.g. after the lower MR was squash-merged) | Take ours: `git checkout --ours -- <file>`, then confirm with `git diff MERGE_HEAD -- <file>` that only our additions remain. |
| main renamed something (`createOrder`→`create`, `getOrder`→`get`, `SampleIntakeModule`→`OrderSampleModule`) | Resolve the hunk, then grep the **whole** branch for the old name. Callers outside the hunks merged "cleanly" and now break. |
| The lower branch was reworked before it landed on main (many files conflict) | Per file, 3-way merge with the branch's old copy of that commit as base: `git show <old lower sha>:<f> > .cache/base`, `git show HEAD:<f> > .cache/ours`, `git show MERGE_HEAD:<f> > .cache/theirs`, `git merge-file -p .cache/ours .cache/base .cache/theirs > <f>`. In the past most files then merged cleanly. |
| Behaviour conflicts (both sides changed the same logic differently) | Don't pick one. Ask, with both versions side by side. |

Also check what git merged **without** a conflict: an auto-merge can duplicate
a block or an `it(...)` test.
`grep -oE "\b(it|describe)\(['\"][^'\"]+" <spec> | sort | uniq -d` lists
repeated test names. Look at each one: the same name in two different
`describe` blocks is fine, a copied block is not.

## 4. Verify

```bash
git diff --check                                    # leftover markers / whitespace
grep -rn -E '^(<<<<<<<|=======|>>>>>>>)( |$)' <resolved files>
direnv exec . npm ci                                # only if package-lock.json changed
direnv exec . npx prettier --write <resolved files>
direnv exec . oxlint <resolved files>
direnv exec . typecheck
direnv exec . npx vitest run <modules touched by either side>
```

Typecheck catches the semantic conflicts that textual resolution misses (a field
main added to a DTO, a renamed method). If typecheck fails in files this branch
doesn't touch, check whether main itself has the error (`lis-checks`, "Known
noise").

## 5. Stage, then stop unless told otherwise

- Merge: `git add <files>`. Commit (`git commit --no-edit`) and push only if the
  request said so ("fix and push", "then commit"). Otherwise stop staged and give
  the next command.
- Rebase or git-spice restack: `git add <files>`, then `git rebase --continue`
  or `GIT_EDITOR=true git-spice rebase continue --no-prompt`. Continuing a rebase
  is part of resolving it. Pushing a rebased branch is not (`lis-mr-stack`).
- In a stack, after resolving on one branch, the branches above need the same
  merge (`lis-mr-stack`, part C).

Report per file: which side was kept or how both were combined, and anything
you were unsure about.
