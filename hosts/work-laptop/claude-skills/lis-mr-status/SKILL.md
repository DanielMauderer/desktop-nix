---
name: lis-mr-status
description: Ready-made glab + jq recipes to read the state of LIS GitLab merge requests - draft/merged/conflicts/pipeline, the whole stack of a ticket, all review threads including the claude-mv bot's review note, approvals, pipelines and job logs. Load before acting on an MR in the laboratory-information-system repo (fixing comments, requesting review, pushing a fix, rebasing a stack, fixing CI) or when asked "what's the state of my MR(s)".
user-invocable: false
---

# Read LIS merge request state

`glab` is authenticated. Run it from the repo or a worktree so `:id` resolves
to the project from the `origin` remote. Always pass explicit arguments: several glab commands go
interactive without them and hang. `glab api` has **no `--jq`**, so pipe to
`jq`. `glab mr view` and `glab mr list` take `-F json`.

## First: is the MR still open?

Check this before fixing, pushing or offering "request another review". One past
session offered a review round on an MR that had already auto-merged.

```bash
glab api "projects/:id/merge_requests/<iid>" | jq '{iid,state,draft,detailed_merge_status,has_conflicts,pipeline:.head_pipeline.status,source_branch,target_branch,merged_at,merged_by:.merged_by.username}'
```

`state` is `opened`/`merged`/`closed`. `detailed_merge_status` says why it
can't merge (`draft_status`, `conflict`, `ci_still_running`, …).

## Find MRs

```bash
glab mr list --author=@me -F json | jq -r '.[] | "\(.iid)  \(.source_branch) -> \(.target_branch)  draft=\(.draft)"'
glab mr list --source-branch <branch> -F json | jq -r '.[] | "\(.iid) \(.state) \(.web_url)"'
glab mr list --search "<KEY>" -F json | jq -r '.[] | "\(.iid) \(.source_branch) -> \(.target_branch)"'
```

**A stack** is a chain of MRs whose `target_branch` is the next one's
`source_branch`, ending at `main`. Comments on a stacked ticket can sit on any
MR of the chain, not only the checked-out one. Walk the chain from
`glab mr list --search "<KEY>"`.

## Review threads, including the bot

`glab mr view <iid> --unresolved -F json` gives unresolved threads under
`.Discussions`, but it **misses the review bot's main note**. `claude-mv` posts
its full review as one non-resolvable note with a findings list (F1, F2, …;
inline threads are tagged `claude-review-finding:F<n>`). Read all notes:

```bash
glab api "projects/:id/merge_requests/<iid>/discussions?per_page=100" | jq '[.[] | {id, notes:[.notes[] | select(.system==false) | {author:.author.username, resolvable, resolved, path:.position.new_path, line:.position.new_line, body}]} | select(.notes|length>0)]'
```

- `system: true` notes are GitLab's "changed this line in version N".
- Notes by the MR author ("done", "fixed in parent mr") mean the thread is
  probably handled. Check the code before acting.
- Is a finding fixed on another branch of the stack? `git show origin/<branch>:<file>`.
- The bot reviews after each push and when the MR is marked ready; new threads
  appear within minutes. Re-read after pushing a fix.
- After a fix it reviews again once the pipeline of the push has finished
  (seen 2026-12-22: about 12 minutes after the push). It resolves its own
  thread with a reply "Fixed in `<sha>`" when it accepts the fix, and its new
  main note lists what is fixed, still open and new. So after a fix only the
  threads it left open need Daniel.

Agents never reply, resolve or approve on GitLab unless Daniel explicitly asks.

## Description, approvals, project rules

```bash
glab api "projects/:id/merge_requests/<iid>" | jq -r .description
glab mr update <iid> --description "$(cat <file>)"
glab api "projects/:id/merge_requests/<iid>/approvals" | jq '{approved, approved_by:[.approved_by[].user.username]}'
```

- MRs are squash-merged. Merge rules (approvals after a push, blocking
  threads/pipelines) come from the project: read them with
  `glab api "projects/:id/approvals"` and `glab api "projects/:id"` when they
  matter. Don't assume.
- `glab mr update --remove-source-branch` toggles the setting. Read it first.
- Pushing to an already-approved MR is Daniel's call. Ask.

## Pipelines and jobs

```bash
glab ci get --branch <branch> --with-job-details --output json | jq '{id:.id,status:.status,jobs:[.jobs[]? | {id,name,stage,status}]}'
glab api "projects/:id/pipelines/<pipeline id>/jobs?include_retried=true&per_page=100" | jq -r '.[] | "\(.id) \(.name) \(.status) \(.created_at)"'
glab ci trace <job id> > .cache/job-<job id>.log 2>&1
```

`include_retried=true` shows earlier attempts. A retry can fail for an
unrelated reason (e.g. an expired CI image) while the first run holds the
real failure. Read job logs from the file (tail plus the error sections), not
whole.

## Sibling GitLab repos without cloning

```bash
glab api "projects/<id or url-encoded path>/search?scope=blobs&search=<term>"
glab api "projects/<id>/repository/files/<url-encoded path>/raw?ref=main"
```
