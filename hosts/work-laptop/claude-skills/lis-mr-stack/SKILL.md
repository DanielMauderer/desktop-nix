---
name: lis-mr-stack
description: Build, submit, update and rebase a stack of dependent GitLab MRs with git-spice in the laboratory-information-system (LIS) repo - cutting a ticket into stacked branches, submitting them as draft MRs, putting a review fix on the branch that owns the comment and carrying it up the stack, bringing the stack up to date with main after a lower MR was squash-merged, and "rebase/restack the stack" requests. Load whenever a LIS ticket has (or should get) more than one MR, or the user mentions a stack, restack, rebase, the parent/lower/upper MR, or "update the stack".
user-invocable: false
---

# Stacked MRs in LIS (git-spice)

git-spice 0.33 is installed as `git-spice` (nixpkgs' `gs` collides with
Ghostscript), logged in to GitLab, and the repo is initialised. Its state is a
git ref, so there's no `.git/spice` directory. Pass `--no-prompt` on every call,
or it may wait for input.

The one rule everything below follows: **rewrite history only before the first
push. After that, update branches with merges.** Daniel reviews and others
check out these branches, his dev servers often run on the top one, and a
background session must not force-push.

Before every step that writes, re-check `git status --short --branch`. Daniel
works in the same worktree in parallel (merges main, commits "fix thread",
switches branches). If the worktree is on another branch, use a scratch checkout
(`lis-scratch-worktree`).

## See the stack

```bash
git-spice log short                       # tracked branches and their bases
glab mr list --search "<KEY>" -F json | jq -r '.[] | "\(.iid) \(.source_branch) -> \(.target_branch) draft=\(.draft)"'
```

For each MR's state (merged? conflicts?) see `lis-mr-status`.

## A. Before the first push: build the stack

1. Cut each part as soon as its commits exist, and **track it immediately**.
   Untracked branches had to be moved by hand with `git rebase --onto` four
   times in one session.
   ```bash
   git branch <KEY>/<part-1> <sha>
   git-spice branch track <KEY>/<part-1> --base main --no-prompt
   git-spice branch track <KEY>/<part-2> --base <KEY>/<part-1> --no-prompt
   ```
2. Fold a fix into the part it belongs to:
   `git commit --fixup=<sha of the commit it fixes>` and then
   `git rebase --autosquash origin/main` (non-interactive; the guard accepts it).
3. Bring the whole stack onto the newest main: `git fetch origin`, then
   `git-spice stack restack --no-prompt`. Unpushed branches may be rebased
   freely. git-spice's trunk is the **local** `main`, which nobody pulls from a
   ticket worktree: if `git rev-parse main origin/main` differ, the restack
   lands on the stale one. Then run `git rebase origin/main <bottom branch>`
   and `git-spice upstack restack --no-prompt` from the bottom branch; submit
   accepts the result.
4. Verify each part on its own (`lis-checks`): every branch must build and pass
   its specs, not only the top.

## B. Submit (first push)

Main moves several times an hour (Renovate). git-spice refuses an outdated
branch with "needs to be restacked" / "refusing to submit outdated branch". So
**restack and submit right away, bottom-up, then verify the pushed state.** Don't
loop verify → restack → verify.

```bash
git-spice stack restack --no-prompt
git-spice branch submit --branch <KEY>/<part-1> --no-prompt --draft --title "<gitmoji> <KEY>: <summary> (1/<n>)" --body "Description follows." --assign <username>
git-spice branch submit --branch <KEY>/<part-2> --no-prompt --draft --title "<gitmoji> <KEY>: <summary> (2/<n>)" --body "Description follows." --assign <username>
glab mr update <iid> --description "$(cat .cache/ticket/<KEY>-mr-<n>.md)"
```

- `<username>`: `glab api user | jq -r .username`.
- No `--reviewer`: Daniel picks reviewers when the MR is ready.
- The worktree guard refuses `--body "$(cat …)"` on git-spice. That's why the
  placeholder body is used and the real description is set with `glab mr update`
  (accepted).
- Never `--force` (it's a force push) or `--no-verify` (it skips the LFS pre-push
  hook).
- Each description says "Part i of n" and links the MR below it.
- If the restack pulled a lockfile change: `direnv exec . npm ci` before
  verifying.
- Before submitting, check the top branch still merges onto main:
  `git merge-tree --write-tree --name-only origin/main <top branch>`.

## C. After the MRs are open: merges only

### A review fix

1. Find the branch whose MR got the comment (comments can be on any MR of the
   stack). Say up front which branch each fix goes to.
2. Switch to that branch, commit the fix there (own commit, no amend), push it:
   `git push`.
3. Carry it up one level at a time, pushing each:
   ```bash
   git switch <next branch up>
   git merge --no-edit <branch below>
   git push
   ```
   Resolve conflicts with `lis-resolve-merge-conflict`. Run the specs of the
   touched module on each level before pushing. Do the merges first, then
   verify the levels at the same time in scratch worktrees (`lis-checks`, "Run
   them at the same time"), then push bottom-up.

#### When MRs have worktrees of their own

After submitting, the ticket's worktree is detached and yaam's `w` may have
given MRs their own worktree and session (`.claude/worktrees/<branch slug>-mr`).
The `yaam:` block at the start of the session lists the ticket's worktrees
(the `yaam` skill explains the roles). Git refuses to switch to a branch that
is checked out in another worktree, so when in doubt run `git worktree list`:

- A fix for an MR whose branch has its own worktree belongs to the session
  there. Don't switch to it or commit to it from here; say which MR it is.
- In an MR's own worktree, commit and push the fix on its branch as above. To
  carry it up, the next branch up is merged where that branch is checked out:
  in its own worktree (its session, or Daniel) with
  `git merge --no-edit <branch below>`, or, when it has none, here with the
  usual `git switch`/`git merge`, then switch back to this worktree's branch.
  Never leave this worktree on another MR's branch.
- Report which levels are carried up and which are left for another worktree.

Committing and pushing still needs Daniel's OK per request. When asked, he has
so far always chosen "commit and update the stack", so offer that first.

#### Two sessions carrying fixes up the same stack

Seen 2026-12-22 (DEV-7730): the session of a lower MR carried its fix up
through the branches above while the session of a middle MR did the same from
its level. Nothing was lost, because both only pushed fast-forwards, but it
was only noticed when a branch tip had moved between two fetches.

- Before the first push, look for the other side: `git worktree list` shows
  its scratch checkouts under another job's tmp dir
  (`~/.claude/jobs/<other id>/tmp/…`), `ListAgents` its session.
- `git fetch origin` right before every push, and compare all tips of the
  stack with the ones you started from. A tip that moved is the other
  session's work: merge it, never push over it.
- Tell the peer what you pushed (`SendMessage`: branches, old and new SHAs,
  files; facts, no instructions). Remove a scratch checkout that holds a local
  branch as soon as it is pushed, so the branch is free for the other side.
- Four pipelines of the stack at once were already too much for the runner:
  `SIGKILL` in `test: [test]`, 10 s timeouts in unrelated specs, visual tests
  that lost the browser, an e2e RabbitMQ container that exited. The review bot
  then lowers its verdict to "Changes suggested" without a finding. Say that
  the jobs need a re-run; the other session's next push re-runs them anyway.

### New work on an open stack

A new feature asked for during review (not a fix of an existing part) becomes a
**new top part**, not a commit on an existing one:

```bash
git switch -c <KEY>/<new-part> <top branch>
git push -u origin HEAD
glab mr create --draft --target-branch <top branch> --title "<gitmoji> <KEY>: <summary> (<n+1>/<n+1>)" --description "$(cat .cache/ticket/<KEY>-mr-<n+1>.md)" --assignee <username> --remove-source-branch --yes
git-spice branch track <KEY>/<new-part> --base <top branch> --no-prompt
```

Then renumber the titles and "Part i of n" texts of all MRs in the stack. When
retitling a draft, keep the `Draft:` prefix in the new title, or the MR turns
ready.

### The lower MR was squash-merged into main

The next branch now targets main (GitLab retargets it) but still carries the
lower branch's original commits. Merge main into it:

```bash
git fetch origin
git merge-tree --write-tree --name-only origin/main <next branch>   # preview conflicts, touches nothing
git switch <next branch>
git merge --no-edit origin/main
```

Expect conflicts in every file both parts changed. Usually keep the upper
branch's version, since it builds on the lower one. A new module also conflicts
on the import block of `server/lis-api/trpc/trpc.router.ts`. Verify, push, then
merge the result into the branch above, and so on up.

### main moved and the MR shows conflicts

Same as above: `git merge origin/main` into the conflicting branch, then up the
stack.

### "Rebase the stack" / "restack" on pushed branches

A rebase of a pushed branch needs a force-push, which a background session
must not do. Rebase locally, verify, then offer two options and let Daniel pick:

1. **He pushes it** (offer first):
   `git push --force-with-lease=<branch>:<sha before the rebase> origin <branch>`.
   Record the old SHAs (`git rev-parse <branch>`) **before** rebasing, so the
   lease is exact.
2. **Merge main instead**: drop the local rebase and use the merges above.

The rebase itself:

- One branch whose lower part was squash-merged:
  `git rebase --onto origin/main <merged lower branch> <branch>`.
- The whole tracked stack: `git-spice upstack restack --skip-start --no-prompt`
  from the bottom branch, or `git-spice stack restack --no-prompt`.
- On a conflict: resolve (`lis-resolve-merge-conflict`), `git add`, then
  `GIT_EDITOR=true git-spice rebase continue --no-prompt`.
- `git-spice branch submit --update-only` reported success without pushing in
  one session. After any submit, compare `git rev-parse <branch>` with
  `git rev-parse origin/<branch>`.

#### Restack while Daniel's dev servers run from the worktree

Seen 2026-12-10 (DEV-4749). A restack in the served worktree checks out every
branch of the stack in turn, so his backend and frontend rebuild through all of
them, and the `npm ci` for main's new lockfile would remove `node_modules` from
under them. Do it in a scratch checkout instead:

1. Save the leases and each part's diffstat to the job tmp dir:
   `git log --no-walk --format='%H %D' <branches>`, and
   `git diff --stat=200 <base> <part>` per part.
2. In the served worktree, `git switch --detach`. It stays on the same commit
   and no files change, but its branch can now be rebased elsewhere.
3. Create the scratch checkout and its packages:
   - `git worktree add --detach <job tmp>/wt-restack origin/main`;
   - link only `.env`;
   - run `npm ci` there and add the Sass wrapper. Give it its own `node_modules`,
     never a symlink: `npm ci` through a link wipes the served one.
4. Restack there:
   - `git-spice -C <scratch> upstack restack --branch <bottom branch> --no-prompt`.
     The scratch HEAD is detached, so `stack restack` has no branch to start from.
   - On a conflict: resolve in the scratch, `git -C <scratch> add …`, then
     `GIT_EDITOR=true git-spice -C <scratch> rebase continue --no-prompt`.
   - Merge commits from earlier merge-ups are dropped, and a fix that came in
     through them is skipped as already applied. The history becomes linear.
   - After merge-ups, git-spice's recorded base of a part is older than its
     parent's tip, so the restack also replays the parent's commits that came
     in through the merges (`rebase-merge/git-rebase-todo` of the scratch shows
     them). Most drop as already applied. One that conflicts with the part's
     own change (seen 2026-12-11: a doc comment both had changed) is already in
     the new base: `git checkout --ours <file>`, check `git diff HEAD` is
     empty, `git rebase --skip`. git-spice then reports "no rebase in progress"
     on `rebase continue`; run `upstack restack --branch <next part>` instead.
5. Check that nothing got lost or added: each restacked part's tree must equal
   its old tree merged onto the new main,
   `git merge-tree --write-tree origin/main <old part sha>` against
   `git diff --stat <that tree> <part>`. The guard refuses shell loops and
   process substitution, so loop in a small node script (job tmp dir).
6. Verify each part in detached checkouts of the scratch: both typechecks and
   the specs of its modules, at every part's tip, not only the top. A replay
   without conflicts can still break a part: on 2026-12-11 a fix in part 5 used
   a spec fixture that part 7's first commit renames, and git merged it
   cleanly. Fold such an adaptation into the replayed commit that needs it
   (`git commit --fixup=<sha>`, `git rebase --autosquash <parent part>`).
   - If `npm ci` in the scratch gets 404 "Project not found" or 401 from the
     GitLab npm registry, the token in `/run/secrets/npmrc` has expired
     (`npm view @medicalvalues/better-logging versions` shows 401). Tell
     Daniel; for the checks, link the served `node_modules` (never run npm
     through the link) and take a baseline at the restacked top before any
     fix, because main's new packages are missing from it.
7. Remove the scratch: first the `.env` link, then `git worktree remove --force`.
8. Leave the served worktree detached. Daniel stops mprocs, switches to the
   branch, runs `npm ci`, adds the Sass wrapper and starts `just serve` again.
9. Give the leases bottom-up, and suggest spacing the pushes: seven pipelines
   at once got memory-killed.

### Branches someone else owns

If an upper branch belongs to someone else (a colleague stacked on Daniel's
branch), never rebase or force-push it. Merge the lower branch into it in a
scratch checkout and push as a fast-forward, or leave it to its owner and say so.

## After every stack update

- `direnv exec . npm ci` if `package-lock.json` changed.
- Check each pushed branch: `git rev-parse <b>` equals `git rev-parse origin/<b>`.
- Re-read the MRs' threads after a few minutes: the review bot re-reviews on
  push (`lis-mr-status`).
- Report per branch: what was committed or merged, pushed yes/no, and conflicts
  and how they were resolved.
