---
name: ticket
description: Work a Jira ticket end-to-end in the laboratory-information-system (LIS) repo - read the issue via the Atlassian MCP, name the branch, read the engineering handbook and the code, write a plan and wait for approval, then implement, test, check, push and open a draft GitLab MR. Runs inside a per-ticket `wt` worktree, usually started in the background from yaam (`yaam DEV-1234`, or `n` in its dashboard). Use whenever the user says `/ticket DEV-1234`, "work on DEV-1234", "pick up this ticket", "implement DEV-1234", or pastes a Jira key/link and wants it done in LIS. Also use to resume a ticket in an existing ticket worktree ("continue the ticket", "plan approved, go"). Not for reviewing MRs (code-review), fixing review comments (fix-mr-comments) or fixing CI (fix-pipeline).
---

# Work a Jira ticket in LIS

You take one Jira ticket from "To Do" to a draft merge request, in a git worktree
of its own, while the user works on other things. LIS is a regulated medical
product: correctness, traceability and never losing lab data matter more than
speed. The user reviews your plan before you write code and reviews the MR after;
everything in between should be work they can trust without redoing it.

The flow is: **check the worktree → read the ticket → name the branch → read the
rules and the code → plan → critique → STOP for approval → implement → verify +
code-review → push + draft MR → report.**

## 0. Where you are

The user starts this skill from yaam (`yaam DEV-1234`, or `n` in its
dashboard) as a background session in a worktree of its own. **Load the `yaam`
skill** for how yaam sees this worktree: its role in a stack, branches checked
out elsewhere, the plan file's `Plan page:` line, the `needs input:` last line
and what `d`/`D` do. This skill doesn't repeat it. The session's context
starts with a `yaam:` block (the session-start hook runs `yaam context`):
branch, ticket, role, stopped rebase, plan file and the ticket's other
worktrees. Trust it over guessing. If your context has no `yaam:` block, run
`yaam context` first.

A WorktreeCreate hook (`wt`, local-only, in `<main>/.dev/wt.sh`) has already set up:

- this worktree under `<main>/.claude/worktrees/<slug>`, branched off `origin/main`
  (or the ticket's existing branch),
- its own `node_modules` and a `.env` that is main's `.env` except for the
  databases: own dev DBs (`lis-<slug>`, `device-gateway-<slug>`) and own test DB
  prefixes, so tests here never touch other worktrees,
- the shared Nix devShell via direnv. Node, npm, psql and the `check`/`fmt`/
  `lint`/`typecheck` tools exist only in it, so run commands as
  `direnv exec . <cmd>` unless your shell already has it loaded.

The main checkout is `/home/maudi/git/laboratory-information-system`, the
handbook `/home/maudi/git/handbook`. Don't compute these paths: the worktree
guard of this session refuses `$(git …)` and loops around git. **Load the
`lis-guard-safe-commands` skill before your first command**, since it lists what
the guard accepts and that there is no `python3`.

Reference skills for the repeated chores. Load them instead of working the
procedure out again:

| Chore | Skill |
| --- | --- |
| Reading the handbook (step 3) | `lis-handbook` |
| Running and reading the checks (steps 5–6) | `lis-checks` |
| More than one MR for the ticket (step 7, later review fixes, rebases) | `lis-mr-stack` |
| Conflicts after a fast-forward, merge or restack | `lis-resolve-merge-conflict` |
| MR, thread and pipeline state | `lis-mr-status` |
| Code at another revision, or this worktree switched under you | `lis-scratch-worktree` |
| Does the worker/backend still boot (only when Daniel asks, see the rules below) | `lis-boot-check` |

**Check first:** `.env` contains a line starting with `# wt: copied from`. If it
doesn't, you're not in a `wt` worktree (e.g. someone ran `/ticket` in the main
checkout). Stop and tell the user to start the ticket with `yaam <KEY>`. Working in
the main checkout would share its database and branch with the user.

**The rules of this environment** (each one exists because breaking it hits
another agent or the user):

- Don't start servers (`backend:dev`, `worker:dev`, `frontend:serve`) or touch
  docker/podman. RabbitMQ, Redis and the ports are shared by all worktrees, so a
  worker started here would consume other worktrees' jobs.
- Don't run `wt db-ensure` or `npm run seed`. Seeding publishes real AMQP events
  on the shared broker, and you don't need dev data: tests build their own DBs,
  and migrations are generated from the snapshot file (see step 5).
- Don't `cd` into the main checkout or other worktrees, and don't use `git stash`
  (the stash is shared by all worktrees). Use a WIP commit if you have to set
  work aside.
- Don't spawn subagents with `isolation: "worktree"`. That runs the hook again: a
  full `npm ci` and a new branch off `origin/main` that can't see your changes.
  Plain subagents (e.g. Explore) in this worktree are fine.
- Don't run `npm install <pkg>` unless the approved plan adds a dependency; it
  changes `package-lock.json` for the MR.

**Models and effort.** This session runs on fable/max (the repo's `start` command in the yaam
config). yaam also sets `CLAUDE_CODE_SUBAGENT_MODEL=opus` as a fallback.
The user wants every subagent you spawn on **opus**, with the effort chosen per
task. So on every Agent call, pass `model: "opus"` and an `effort` from this
table (the user asks for this explicitly):

| Subagent task | effort |
| --- | --- |
| Find a file, symbol or usage you can name | `low` |
| Broad Explore sweep (naming conventions, all callers, similar modules) | `medium` |
| Analyse tricky logic: validation rules, state machines, retries, data migrations | `high` |
| Plan critique (step 4), or a data-safety question | `xhigh` |
| Implement a work package of the approved plan (step 5) | `high` |

Never spawn `fork` subagents. A fork always inherits this session's fable/max
and ignores `model`.

**Work in parallel.** You are the coordinator of this ticket, not its only
worker. Past runs did almost everything themselves, in sequence: one subagent
per ticket (the critic), about a thousand shell calls in one ever-growing
context, and every check waited for in the foreground. A four-hour ticket spent
most of its time waiting on things that didn't depend on each other. Before
each step, ask what in it is independent, and start that at once:

- **Several subagents in one message.** Independent reads, sweeps and work
  packages go out together, in a single reply with several Agent calls, not one
  after the other. Give each a narrow brief (what to find or build, which
  files are its own, what it must not touch) and keep for yourself what needs
  the whole picture: decisions, integration, commits, the plan.
- **Long commands in the background.** `check`, `frontend:build`, spec runs
  and migration checks take one to four minutes each. Start them with
  `run_in_background: true`, keep working (read your diff, write the MR text,
  start the code review), and read their logs once they report back. Don't
  `sleep` to wait for them.
- **One spec run per test DB prefix at a time.** Concurrent vitest runs share
  the template database of `POSTGRES_TEST_DB_PREFIX`, which each run recreates
  at its start; a second concurrent run gets the worktree's prefix plus `-p<n>`
  (`lis-checks`). Gateway specs share one template across all worktrees: run
  them one at a time.
  `check` and the frontend build use no database and can run next to a spec
  run. For several revisions at once (the parts of a stack), use a scratch
  worktree per revision (`lis-scratch-worktree`).
- **Never switch this worktree's branch to verify something.** `git checkout
  <part> && typecheck`, part after part, serialises everything and can't run
  next to anything else. Check a part in a scratch worktree instead.
- **Subagents share this worktree.** Give two subagents that edit at the same
  time disjoint files, and let none of them commit, switch branches, rebase,
  run specs, `fmt` (formats the whole repo) or `typecheck`/`check` (concurrent
  incremental tsc races on its build info): you do that once their work is in.
  They may run prettier and oxlint on their own files.

## 1. Read the ticket

Use the Atlassian MCP: `getAccessibleAtlassianResources` for the cloud id, then
`getJiraIssue` for the key. If the MCP isn't signed in, a sign-in from another
window doesn't reach this background session. End with
`needs input: <KEY> Atlassian MCP not signed in - run /mcp in this session (attach it in yaam)`
and wait. Read the summary, description, issue type, status,
acceptance criteria, comments (requirements often get refined there), sub-tasks,
parent/epic and linked issues. Attachments and screenshots in the description
can carry the actual requirement, so look at them when they're referenced.

Requirements are often scattered across the parent and its sub-tasks, so build
the bigger picture before you decide what this ticket covers:

- **Parent** (the story or epic this ticket belongs to): read it like this
  ticket, with description, acceptance criteria and comments. It usually holds
  the feature's goal, the overall design and requirements that apply to all
  sub-tasks.
- **Siblings**: list the parent's other children
  (`searchJiraIssuesUsingJql` with `parent = <PARENT-KEY>`) and skim each one's
  summary, status and description. Together they show what the full feature
  will look like and where this ticket's scope ends. Note which parts belong to
  a sibling, and whether this ticket depends on one that isn't done yet. If a
  sibling is in progress, check `glab mr list --search "<SIBLING-KEY>"` for an
  MR you'd conflict with or build on.
- **Own sub-tasks**, if this ticket is itself a parent: read them, since they
  may define the ticket better than its own description.
- **Linked issues**: skim enough to know how they relate.

Once you have the ticket itself, these reads don't depend on each other: send
the calls for the parent, the sibling search, the own sub-tasks and the linked
issues in one message. Start the handbook fetch of step 3 in the same message;
it needs nothing from Jira.

Don't work the parent or the siblings. When it isn't clear whether something
belongs to this ticket or a sibling, make it an open question rather than
silently doing it or leaving it out.

If the MCP prints a notice about a deprecated endpoint, pass it on to the user
once, in your report.

If the ticket is too vague to plan (no clear expected behaviour), say so in the
plan as an open question instead of inventing requirements.

## 2. Name the branch

The branch must be `<KEY>/<slug>`: the key, a slash, then a short English
kebab-case summary of the ticket (translate German titles), at most ~40
characters, e.g. `DEV-5776/change-disabled-background`.

- If the current branch already starts with `<KEY>/`, keep it: it's a resumed
  ticket.
- If the current branch is the bare key (fresh start from yaam) and has no
  upstream (`git rev-parse --abbrev-ref @{u}` exits 128; that's the expected
  answer, not an error), rename it:
  `git branch -m <KEY>/<slug>`. Renaming is safe: the worktree's DB names are
  stored in `.env`, not derived from the branch.
- If it already has an upstream, don't rename it; mention it in the report.

## 3. Read the rules and the code

Read these in full before planning, not only the parts that look relevant. The
review bot checks MRs against exactly these, and rules often matter where you
wouldn't expect them.

1. `CLAUDE.md` and every file in `.claude/rules/`.
2. The engineering handbook, `origin/main` only, read as the `lis-handbook`
   skill says: fetch, list, then every page in **one** `git show` call, plus
   the example module that matches what you'll build. If the fetch fails, use
   the last fetched `origin/main` and say so.
3. The code the ticket touches: the feature module, its tests, the entities, the
   contracts in `lis-contracts/`, the frontend pages. The handbook wins over
   nearby legacy code: when existing code contradicts it, follow the handbook
   for the parts you change.

Read 1 and 2 yourself: they shape every decision. Hand the code survey of 3 to
Explore subagents, one per area the ticket touches (e.g. the backend module and
its callers, the contracts and the adapters that use them, the frontend pages),
all in one message, while you read the rules. Ask each for the files, the
patterns they follow and the places a change would ripple to, with paths and
line numbers, not for file dumps. Then read the few files the plan hinges on
yourself.

## 4. Plan, then stop

The plan lives **outside the worktree**, in `~/tickets/`: the user reads it
without switching into the worktree, it outlives the worktree (`d` in yaam), and it
doesn't dirty it. In order: write the plan, have it critiqued, publish it as a
page, stop.

**Write** `~/tickets/<KEY>-plan.md`, the source of truth for you and for
resuming. Number the open questions so the user can answer "Q2: …". Write it
once, then change it with edits: a past run rewrote the whole file four times.
Structure:

```markdown
# <KEY>: <summary>

## Understanding
What the ticket asks, in your words, and what "done" looks like (acceptance criteria).

## Context and scope
The bigger feature (parent) in two or three sentences. The siblings, one line
each with key, status and what they cover. What's in scope here, what's
explicitly left to which sibling, and dependencies on unfinished siblings.

## Open questions
Anything about clinical or lab behaviour, data handling or requirements you'd
otherwise have to guess. Ask, don't assume - in LIS a wrong guess can corrupt lab
data. Say what you'd do by default if there's an obvious default.

## Approach
Per layer (contracts → persistence → service → protocol → frontend), following the
handbook's concepts and naming. Name the files you'll add or change.

## Database
Entity changes? Then a new migration (never edit a merged one). Data migration of
existing rows? How existing lab data is kept intact.

## Tests
What gets tested on which level (testing.md: business logic on the service, protocol
tests only for what the protocol adds, factories for entities).

## Size and slicing
Rough estimate of added lines (excluding package-lock.json and YAML). Over ~1000,
propose slices (contracts first, refactoring first, or behind a feature flag) and say
that this run implements part 1 only.

## Work packages
The implementation cut into packages that can be built at the same time, each
with its files and what it waits for, e.g. "A contracts and entity (none) →
B service and its specs (A) ∥ C frontend page (A)". Packages that run at the
same time own disjoint files. Say which ones you'll hand to subagents (step 5).

## How to test (draft)
Step-by-step for a human running the app, as it will appear in the MR.

## Risks
Data safety (losing/duplicating/reordering lab data, orders, results), non-idempotent
retries (BullMQ, RabbitMQ), contract compatibility for adapters.

## Plan review
What the critic found (see below), and for each finding whether you changed the
plan, turned it into an open question, or disagreed and why.
```

**Critique.** Spawn one plain subagent (`model: "opus"`, `effort: "xhigh"`, no isolation, not a
fork). It runs in this worktree and must not edit anything. Give it the ticket
key, the parent key, the plan path and the handbook path. Don't give it your
reasoning: it should read the ticket, its parent and siblings, the handbook (`origin/main`, as in step 3) and the code itself,
so its view doesn't simply mirror yours. Ask it to find only problems, each with
a concrete reason and the file or handbook page it comes from:

- requirements or acceptance criteria the plan misses or misreads, including
  those in the parent ticket,
- scope problems: work that belongs to a sibling sub-task, or something the
  parent needs that no sibling covers either,
- handbook **must**/**should** rules the approach would break (layers, naming,
  repositories, testing.md, migrations),
- data-safety gaps: lost, duplicated or reordered lab data, non-idempotent
  retries, migrations that drop or rewrite existing rows,
- code paths the plan doesn't name but will have to change (callers, consumers,
  contracts, frontend),
- tests that are missing or on the wrong level,
- assumptions about clinical or lab behaviour that should be open questions.

Check every finding against the code yourself before acting on it; the critic can
be wrong too. Then fix the plan, add an open question, or record that you
disagree, and fill in "Plan review". Don't drop a finding without saying why: the
user should see what was challenged. One critic round is enough. Only run a second
one if the first changed the approach substantially.

**Publish** the plan as `~/tickets/<KEY>-plan.html`, a private claude.ai page,
so the user gets a clickable link instead of a file path. The user chose an HTML
**Artifact page** for this, not a Claude Docs document. Use the Artifact tool and
follow its own rules (quickstart and design skill on the first publish), but make
a page, even though a plan would otherwise go to Docs. Keep it plain: render the
Markdown faithfully, with headings, lists and code blocks.

Render it with the script that ships with this skill. Don't write a new one.
Run it from the worktree root so `marked` resolves from `node_modules`:

```bash
direnv exec . node /home/maudi/.claude/skills/ticket/render-plan.mjs /home/maudi/tickets/<KEY>-plan.md /home/maudi/tickets/<KEY>-plan.html <KEY> <branch> "<status sentence>" "plan"
```

The status sentence goes into the page header, e.g. `Waiting for review.` or
`Approved, implementing.` The script already handles the light/dark tokens, the
contents list and the `Q<n>` question tags.

- **First publish:** publish the `.html`, then add `Plan page: <url>` as the
  first line after the title in the `.md` (yaam shows it in the details and opens it on `p`).
- **Revision in the same session:** edit both files and republish the same
  `file_path`. The URL stays the same.
- **Revision in a resumed session:** the session has neither read nor published
  the page. Read it first with `action: "read"` and the URL from the `.md`, then
  publish with that `url`.

If the publish result confirms that this session watches the page, comments the
user leaves there may reach you. Treat them as answers or change requests, not
as approval. If the result doesn't confirm a watch, don't claim one.

**Stop and end your turn.** Keep the reply short: the plan page link, the
numbered open questions, and the size estimate. Don't paste the whole plan into
the terminal. The last line of the reply must be, on its own line:

```
needs input: <KEY> plan ready for review: <plan page url>
```

(Why that line: the `yaam` skill, "Stopping for the user".) If the publish
failed, put the `.md` path in its place and say why the page failed.

Approval to write code counts only when the user gives it in this session
(`claude attach`, or `⏎` in yaam), possibly with changes or answers. Don't edit
source files before that. Exploring and reading are fine; writing code before
the plan is approved wastes work if the approach changes, and the user chose this
checkpoint on purpose.

When the user answers, update the `.md` and the page, then continue. If their
answers change the approach a lot, republish, end with a new `needs input:` line
and stop again.

## 5. Implement

Build from the plan's work packages. Do the first package that others wait for
(usually contracts and entities) yourself, commit it, then hand the packages
that can run at the same time to subagents in one message (`model: "opus"`,
`effort: "high"`, no isolation). Give each: the plan path and its package, the
files it owns, the handbook pages that apply, the limits from step 0
("Subagents share this worktree"), and that it reports the files it changed and
anything it had to decide. While they work, take a package yourself or prepare
the checks. Then read their diffs, format, commit each package as its own
commit and run the checks once for all of them. A small ticket with one
package is just built by you.

- Follow the plan and the handbook. If you need to deviate from a **should**,
  note why (it goes into the MR). Don't deviate from a **must**; stop and ask.
- Commit in logical steps, with messages in the repo's style: a gitmoji, the key,
  a short summary, e.g. `✨ DEV-1234 order-module: lock orders after release`,
  `🐛 DEV-1234 fix …`, `♻️ DEV-1234 …`. Look at `git log origin/main` for more.
- After editing source files, format and lint-fix them (post-change-cleanup
  rule) with the devShell's pinned oxlint, not `npx oxlint`, which pulls an
  unpinned newer one:
  `direnv exec . npx prettier --write <files>` and
  `direnv exec . oxlint --fix <files>`. Then fix what remains.
- `npm run frontend:i18n-translate` writes `messages.json`/`messages.en.json`
  without the trailing newline. Run prettier on both afterwards.
- Before the first edit, and after every `git fetch`, check whether `origin/main`
  moved (`git log --oneline HEAD..origin/main`). While nothing is pushed,
  rebase onto it. If `package-lock.json` changed, `direnv exec . npm ci`.
- A sliced ticket gets one branch per slice, tracked with git-spice from the
  start (`lis-mr-stack`, part A).
- **Migrations**: run `npm run database:generate-migration` (gateway:
  `device-gateway:generate-migration`) with the snapshot name pinned, so that the
  tracked snapshot is updated exactly as when a developer generates it against a
  DB named `lis`:
  ```bash
  MIKRO_ORM_MIGRATIONS_SNAPSHOT_NAME=.snapshot-lis direnv exec . npm run database:generate-migration
  MIKRO_ORM_MIGRATIONS_SNAPSHOT_NAME=.snapshot-device-gateway direnv exec . npm run device-gateway:generate-migration
  ```
  Without the pin, MikroORM writes `.snapshot-<this worktree's DB>.json`
  (ignored locally) and the committed `.snapshot-lis.json` goes stale for
  everyone. Afterwards `git status` must show the tracked snapshot as modified
  next to the new migration file. If it doesn't, stop and report it rather than
  committing a migration without its snapshot. Review the generated SQL: it's
  generated, not necessarily right (renames show up as drop + add, which loses
  data).

## 6. Verify

Run these and fix failures caused by your change. The `lis-checks` skill has
the exact commands and the known noise. Don't re-derive it.

They don't wait for each other. Commit first, then start `check`, the frontend
build (if templates changed) and the spec run in the background at once, each
into its own log; start the migration check after the spec run, since both
use the database. While they run, read your own diff and start the code review
(both below). For a stack, verify each part in its own scratch worktree
(`lis-scratch-worktree`), all parts at once, instead of checking the parts out
here one after another.

- `direnv exec . check > .cache/check.log 2>&1`: typos, oxlint, prettier,
  typecheck and eslint in parallel. If `typos` fails only on files you didn't
  touch, that's pre-existing; say so, don't fix unrelated files.
- After any change to an Angular template: `direnv exec . npm run frontend:build`.
  It's the only check that type-checks templates.
- `direnv exec . npx vitest run <the spec files you added or touched, plus the
  specs of the modules you changed>`. Run the whole suite if the change is
  cross-cutting. A teardown `ECONNREFUSED` on port 9855 means the gateway
  Postgres is down: report it, don't try to fix infrastructure.
- When entities changed, check the migrations with the same snapshot pin as in
  step 5. Without it, MikroORM compares against this worktree's empty dev DB and
  always reports "Changes detected":
  ```bash
  MIKRO_ORM_MIGRATIONS_SNAPSHOT_NAME=.snapshot-lis direnv exec . npm run database:check-migration
  ```
  The gateway has no check script. Its pinned `device-gateway:generate-migration`
  saying "No changes required" is the check.
- Read your own diff (`git diff origin/main...HEAD`) against the handbook and the
  rules, like the review bot will: layers, naming, repository rules, test
  structure, no `.env`/secrets, no edited merged migration, contracts compatible.
  Fix what you find.
- Get an independent review while the checks run: with everything committed,
  invoke the `code-review` skill with the Skill tool and args `high <current branch>`. It
  reviews the whole branch against main and reads the code without your context.
  Use exactly `high`: the user doesn't want `max` or `ultra` here, and no
  `--comment`/`--fix`. For each finding, check it against the code:
  - **real** → fix it, commit (`🐛`/`♻️ <KEY> …`), and rerun `check` and the
    affected specs;
  - **wrong or not worth changing** → note it with a one-line reason; it goes
    into the MR's "Notes" so the reviewer sees it was considered;
  - **needs a decision** (behaviour, scope, clinical) → don't guess. Stop before
    pushing, end with `needs input: <KEY> review question: …`, and wait.

  Rerun the review only if the fixes changed a lot of code.

## 7. Push and open a draft MR

After the plan was approved and step 6 is green, push and open the MR without
asking again. The user allowed this and will review the draft.

For more than one slice, submit the stack as the `lis-mr-stack` skill says
(part B) instead of the single `glab mr create` below. The description template
and the assignee and reviewer rules are the same per MR.

Once the whole stack is submitted and every branch is pushed, detach this
worktree (`git switch --detach`): it stays the ticket's home, and each MR can
get its own worktree and session with `w` (the `yaam` skill, "Roles of a
worktree in a stack"). Say so in the report. A single MR keeps its branch
checked out.

For a UI change the MR needs a screenshot (handbook `merge-requests.md`;
reviewers ask for it). Render the component in a headless browser as the memory
"Look at a LIS component in a headless browser" describes, save the PNG to
`~/tickets/<KEY>-<name>.png`, and say in the MR notes and the report that Daniel
uploads it. glab can't attach images.

```bash
git push -u origin HEAD
ME=$(glab api user | jq -r .username)
glab mr create --draft --target-branch main \
  --title "<gitmoji> <KEY>: <summary>" \
  --description "$(cat .cache/ticket/<KEY>-mr.md)" \
  --assignee "$ME" --remove-source-branch --yes
```

Never use `--no-verify` or skip push hooks. The MR description (write it to
`.cache/ticket/<KEY>-mr.md` first), in English like the team's recent MRs:

```markdown
[<KEY>](https://medicalvalues.atlassian.net/browse/<KEY>) · <why: bug/feature, who is affected>
<"Part 1 of N: …" when sliced>

## What changed

- <short summary per module/component>
- <what reviewers can skip: generated migration, snapshot, moved code>

## How to test

1. <steps a human follows in the running app, with the expected result>

## Notes

- Not tested in the running app by the agent (agents don't start servers);
  please run "How to test" before marking it ready.
- <handbook deviations and why, open questions, follow-ups>
- <code-review findings you didn't adopt, each with the reason>
```

The handbook says the author must test locally and CI must be green before review
is requested. That's why the MR stays a draft and you never mark it ready or
request reviews. The user is the only assignee and the reviewer stays empty: the
user picks reviewers once the MR is ready.

## 8. Report

End with a short report: the MR link, the branch, what was done, what the user
still has to do (run "How to test" in the app, check CI, mark ready), any rule you
knowingly didn't follow and why, and anything surprising (pre-existing failures,
infra down, MCP notices). Update `~/tickets/<KEY>-plan.md` with a "Status" line
(MR link, what's left) so a later session can see where things stand. Republish
the page only if the plan itself changed.

Remind the user to clean up once the MR is merged: `d` on the item in yaam
(for a stack: `d` on each MR's own worktree once it is merged, `D` on the
detached home once all are). Here `wt rm` also drops the worktree's databases.

## Resuming

If invoked in a worktree where work already exists, find out where you are
before doing anything. The `yaam:` block in your context already has the
branch, the role, a stopped rebase, the plan file and the ticket's other
worktrees. Add, in one message: the plan (also `.cache/ticket/<KEY>-plan.md`,
where older runs kept it), `git log origin/main..HEAD`, `git status`, and the
MR state with `lis-mr-status` (for a home, the whole stack). Never switch to a
branch the block lists under the ticket's other worktrees. Continue from the
right step. An existing plan without an approval in this
conversation still needs the user's OK before you write code.
