# t: Jira tickets worked by background Claude agents in LIS worktrees (ticket
# skill + the repo's local `wt` hooks). Installed as an autoloaded fish function
# by hosts/work-laptop/default.nix; completions live in t-completions.fish.
#
#   t start <KEY> [-m MODEL] [-e EFFORT]   also: t <KEY>
#   t list                                 also: t
#   t attach|cd|plan|mr|logs [KEY]
#   t serve [-a] [KEY]
#   t done [KEY]  /  t discard [KEY]
#
# KEY may be omitted inside a ticket worktree, and is case-insensitive.

function t --description 'Jira tickets in LIS worktrees: start, list, attach, cd, plan, mr, logs, serve, done, discard'
    set -l sub $argv[1]
    set -e argv[1]
    switch "$sub"
        case start
            __t_start $argv
        case list ''
            __t_list
        case attach
            __t_attach $argv
        case cd
            __t_cd $argv
        case plan
            __t_plan $argv
        case mr
            __t_mr $argv
        case logs
            __t_logs $argv
        case serve
            __t_serve $argv
        case done
            __t_done $argv
        case discard
            __t_discard $argv
        case help -h --help
            __t_help
        case '*'
            # `t DEV-1234` stays a shortcut for `t start DEV-1234`.
            if string match -qir '^[A-Z][A-Z0-9]+-[0-9]+$' -- $sub
                __t_start $sub $argv
            else
                __t_help >&2
                return 1
            end
    end
end

function __t_help
    echo 't: Jira tickets worked by background Claude agents in LIS worktrees

  t start KEY [-m MODEL] [-e EFFORT]  start an agent on a ticket (default: fable, max)
  t list                              tickets: agent state, MR, plan page
  t attach [KEY]                      open the ticket\'s agent session
  t cd [KEY]                          cd into the ticket\'s worktree
  t plan [KEY]                        open the plan page in the browser
  t mr [KEY]                          MR state + pipeline, open it in the browser
  t logs [KEY]                        recent output of the ticket\'s agent
  t serve [-a] [KEY]                  backend + frontend of the worktree (-a: + worker)
  t done [KEY]                        MR merged: remove session, worktree, DBs, branch
  t discard [KEY]                     abandon: same, throwing away local work

KEY is optional inside a ticket worktree. `t KEY` = `t start KEY`, `t` = `t list`.'
end

# Main checkout of the LIS repo: the repo you're in if it has the wt tooling,
# else the usual clone.
function __t_root
    set -l common (git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
    if test -n "$common"; and test -f (path dirname $common)/.dev/wt.sh
        path dirname $common
    else if test -f ~/git/laboratory-information-system/.dev/wt.sh
        echo ~/git/laboratory-information-system
    else
        echo "t: can't find the LIS checkout" >&2
        return 1
    end
end

# One line per ticket worktree: KEY \t path \t branch.
function __t_worktrees -a root
    set -l wt
    for line in (git -C $root worktree list --porcelain)
        switch $line
            case 'worktree *'
                set wt (string sub -s 10 -- $line)
            case 'branch refs/heads/*'
                set -l br (string sub -s 19 -- $line)
                set -l key (string match -r '^[A-Z][A-Z0-9]+-[0-9]+' -- $br)
                if test -n "$key"; and string match -q "$root/.claude/worktrees/*" -- $wt
                    printf '%s\t%s\t%s\n' $key $wt $br
                end
        end
    end
end

# KEY (or the worktree you're in) -> key, worktree path, branch, main root.
function __t_resolve
    set -l root (__t_root); or return 1
    set -l want (string upper -- "$argv[1]")
    for line in (__t_worktrees $root)
        set -l f (string split \t -- $line)
        if test -n "$want"
            test "$f[1]" = "$want"; or continue
        else if not string match -q "$f[2]" -- $PWD; and not string match -q "$f[2]/*" -- $PWD
            continue
        end
        printf '%s\n' $f $root
        return 0
    end
    if test -n "$want"
        echo "t: no worktree for $want (see 't list')" >&2
    else
        echo "t: not inside a ticket worktree, pass a KEY" >&2
    end
    return 1
end

# Newest agent session (from `claude agents --json` on stdin) whose cwd is in
# worktree $wt: prints its $field, or $default if there is none.
function __t_agent_field -a wt field default
    jq -r --arg w $wt --arg f $field --arg d "$default" '
        [.[] | select((.cwd // "") as $c | $c == $w or ($c | startswith($w + "/")))]
        | sort_by(.startedAt) | last | if . then .[$f] else $d end'
end

# Session id of the worktree's agent, if any.
function __t_session -a wt
    claude agents --json --all 2>/dev/null | __t_agent_field $wt id ''
end

# How to continue a ticket whose agent session is gone.
function __t_continue_hint -a key
    echo "   continue in its worktree with:" >&2
    echo "   t cd $key; and CLAUDE_CODE_SUBAGENT_MODEL=opus claude -c --model fable --effort max" >&2
end

function __t_plan_url -a key
    set -l plan ~/tickets/$key-plan.md
    test -f $plan; and string match -rg '^Plan page:\s*(\S+)' <$plan | head -1
end

function __t_start
    argparse -n 't start' 'm/model=' 'e/effort=' -- $argv; or return 1
    set -q _flag_model; or set -l _flag_model fable
    set -q _flag_effort; or set -l _flag_effort max
    if test (count $argv) -ne 1; or not string match -qir '^[A-Z][A-Z0-9]+-[0-9]+$' -- $argv[1]
        echo "usage: t start [-m MODEL] [-e EFFORT] <JIRA-KEY>   e.g. t start DEV-1234" >&2
        echo "       defaults: -m fable -e max" >&2
        return 1
    end
    set -l key (string upper -- $argv[1])
    set -l flags --model $_flag_model --effort $_flag_effort
    set -l root (__t_root); or return 1

    # A worktree for this ticket already exists: don't create a second one.
    set -l r (__t_resolve $key 2>/dev/null)
    if test -n "$r"
        echo "t: $key already has a worktree: $r[2]" >&2
        echo "   't attach $key' opens its agent; if it has none," >&2
        __t_continue_hint $key
        return 1
    end

    git -C $root fetch --quiet origin
    set -l branch (git -C $root for-each-ref --format='%(refname:lstrip=2)' "refs/heads/$key/*" "refs/heads/$key")
    test -n "$branch"; or set branch (git -C $root for-each-ref --format='%(refname:lstrip=3)' "refs/remotes/origin/$key/*" "refs/remotes/origin/$key")
    if test (count $branch) -gt 1
        echo "t: several branches for $key, start the one you want with:" >&2
        echo "   env -C $root CLAUDE_CODE_SUBAGENT_MODEL=opus claude -w <branch> --bg $flags \"/ticket $key\"" >&2
        printf '   %s\n' $branch >&2
        return 1
    end
    test -n "$branch"; or set branch $key

    env -C $root CLAUDE_CODE_SUBAGENT_MODEL=opus claude -w $branch --bg $flags "/ticket $key"
end

function __t_list
    set -l root (__t_root); or return 1
    set -l lines (__t_worktrees $root)
    if test (count $lines) -eq 0
        echo "no ticket worktrees; start one with: t start KEY"
        return 0
    end
    set -l agents (claude agents --json --all 2>/dev/null; or echo '[]')
    set -l mrs (env -C $root glab mr list --author=@me --all -P 100 -F json 2>/dev/null; or echo '[]')
    printf '%-10s  %-9s  %-14s  %-44s  %s\n' KEY AGENT MR BRANCH PLAN
    for line in $lines
        set -l f (string split \t -- $line)
        set -l agent (printf '%s\n' $agents | __t_agent_field $f[2] state -)
        set -l mr (printf '%s\n' $mrs | jq -r --arg b $f[3] '
            [.[] | select(.source_branch == $b)] | sort_by(.iid) | last
            | if . then "!\(.iid) \(if .draft and .state == "opened" then "draft" else .state end)" else "-" end')
        set -l plan (__t_plan_url $f[1])
        test -n "$plan"; or set plan -
        printf '%-10s  %-9s  %-14s  %-44s  %s\n' $f[1] $agent $mr (string shorten -m 44 -- $f[3]) $plan
    end
end

function __t_attach
    set -l r (__t_resolve $argv[1]); or return 1
    set -l id (__t_session $r[2])
    if test -z "$id"
        echo "t: no agent session for $r[1];" >&2
        __t_continue_hint $r[1]
        return 1
    end
    claude attach $id
end

function __t_cd
    set -l r (__t_resolve $argv[1]); or return 1
    cd $r[2]
end

function __t_plan
    set -l r (__t_resolve $argv[1]); or return 1
    set -l url (__t_plan_url $r[1])
    if test -n "$url"
        xdg-open $url >/dev/null 2>&1 &
        disown
        echo $url
    else if test -f ~/tickets/$r[1]-plan.md
        echo "t: $r[1] has no plan page yet: ~/tickets/$r[1]-plan.md" >&2
        return 1
    else
        echo "t: $r[1] has no plan yet" >&2
        return 1
    end
end

function __t_mr
    set -l r (__t_resolve $argv[1]); or return 1
    set -l mr (env -C $r[4] glab mr view $r[3] -F json 2>/dev/null)
    if test -z "$mr"
        echo "t: no MR for $r[3] yet" >&2
        return 1
    end
    printf '%s\n' $mr | jq -r '"!\(.iid) \(.state)\(if .draft then " (draft)" else "" end) · pipeline: \(.head_pipeline.status // "none") · \(.web_url)"'
    xdg-open (printf '%s\n' $mr | jq -r .web_url) >/dev/null 2>&1 &
    disown
end

# `just serve` in the worktree: compose from the main checkout, then `wt serve`
# (proxy config, own vhost + Redis db, seeded DB, mprocs). Only one checkout can
# serve at a time; wt names whatever holds the ports.
function __t_serve
    argparse -n 't serve' a/all -- $argv; or return 1
    set -l r (__t_resolve $argv[1]); or return 1
    set -l recipe serve
    set -q _flag_all; and set recipe serve-all
    env -C $r[2] direnv exec . just $recipe
end

function __t_logs
    set -l r (__t_resolve $argv[1]); or return 1
    set -l id (__t_session $r[2])
    if test -z "$id"
        echo "t: no agent session for $r[1]" >&2
        return 1
    end
    claude logs $id
end

# Stop the ticket's agent (so it can't write while we remove things) and print
# its session id, if it has one.
function __t_stop -a wt
    set -l id (__t_session $wt)
    if test -n "$id"
        claude stop $id >/dev/null 2>&1
        echo $id
    end
end

# Shared by done/discard, after __t_stop: park the worktree on origin/main so
# `wt rm` finds nothing unpushed, remove it (+ DBs), then the session (removed
# last, as `claude rm` keeps hook-managed worktrees), then the branch.
function __t_remove -a key wt br root id
    # Don't leave the shell in a directory that's about to disappear.
    if string match -q "$wt" -- $PWD; or string match -q "$wt/*" -- $PWD
        cd $root
    end
    git -C $wt checkout --quiet --detach origin/main; or return 1
    env -C $root direnv exec . wt rm (path basename $wt); or return 1
    if test -n "$id"
        claude rm $id >/dev/null; or echo "t: worktree removed, but agent session $id is left; remove it with: claude rm $id" >&2
    end
    git -C $root branch -D $br
end

function __t_done
    set -l r (__t_resolve $argv[1]); or return 1
    set -l key $r[1]
    set -l wt $r[2]
    set -l br $r[3]
    set -l root $r[4]
    git -C $root fetch --quiet origin

    set -l mr (env -C $root glab mr view $br -F json 2>/dev/null)
    if test -z "$mr"
        echo "t: no MR for $br; use 't discard $key' to abandon the ticket" >&2
        return 1
    end
    set -l state (printf '%s\n' $mr | jq -r .state)
    set -l sha (printf '%s\n' $mr | jq -r .sha)
    set -l iid (printf '%s\n' $mr | jq -r .iid)
    if test "$state" != merged
        echo "t: !$iid is $state, not merged; keeping $key" >&2
        return 1
    end
    set -l dirty (git -C $wt status --porcelain)
    if test -n "$dirty"
        echo "t: $wt has uncommitted changes, keeping it:" >&2
        printf '   %s\n' $dirty >&2
        return 1
    end
    set -l head (git -C $wt rev-parse HEAD)
    if test "$head" != "$sha"
        echo "t: HEAD of $key ($head) is not what !$iid merged ($sha); commits after the merge?" >&2
        git -C $wt log --oneline $sha..HEAD 2>/dev/null | sed 's/^/   /' >&2
        echo "   keeping it. If GitLab rebased the MR before merging, the merged commits" >&2
        echo "   differ from yours: check 'git -C $wt log', then 't discard $key' if nothing's left" >&2
        return 1
    end

    set -l id (__t_stop $wt)
    __t_remove $key $wt $br $root "$id"; or return 1
    echo "t: $key done (!$iid merged): session, worktree, DBs and branch $br removed"
end

function __t_discard
    set -l r (__t_resolve $argv[1]); or return 1
    set -l key $r[1]
    set -l wt $r[2]
    set -l br $r[3]
    set -l root $r[4]
    git -C $root fetch --quiet origin

    echo "Discarding $key ($br) in $wt"
    set -l dirty (git -C $wt status --short)
    set -l unpushed (git -C $wt log --oneline HEAD --not --remotes)
    if test -n "$dirty"
        echo "Uncommitted changes that will be lost:"
        printf '   %s\n' $dirty
    end
    if test -n "$unpushed"
        echo "Commits on no remote that will be lost:"
        printf '   %s\n' $unpushed
    end
    test -z "$dirty$unpushed"; and echo "No local-only work; everything is pushed."
    read -l -P "Type $key to discard it: " answer
    if test "$answer" != $key
        echo "t: not discarded" >&2
        return 1
    end

    # Stop the agent first, so it can't write files while they're thrown away.
    set -l id (__t_stop $wt)
    git -C $wt reset --quiet --hard; or return 1
    git -C $wt clean -fdq; or return 1
    __t_remove $key $wt $br $root "$id"; or return 1
    echo "t: $key discarded locally"

    # GitLab is left alone on purpose.
    set -l mr (env -C $root glab mr view $br -F json 2>/dev/null)
    set -l open (test -n "$mr"; and printf '%s\n' $mr | jq -r 'select(.state == "opened") | .iid')
    set -l remote (git -C $root ls-remote --heads origin $br)
    if test -n "$open$remote"
        echo "Still on GitLab (not touched):"
        test -n "$open"; and echo "   MR !$open open:   glab mr close $open"
        test -n "$remote"; and echo "   remote branch:  git push origin --delete $br"
    end
end
