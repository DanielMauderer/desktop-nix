# Completions for `t` (hosts/work-laptop/fish/t.fish).

# Load t.fish (autoload) so its __t_* helpers exist.
functions -q t

# KEY<tab>branch for every ticket worktree.
function __t_complete_keys
    set -l root (__t_root 2>/dev/null); or return
    for line in (__t_worktrees $root)
        set -l f (string split \t -- $line)
        printf '%s\t%s\n' $f[1] $f[3]
    end
end

set -l subs start list attach cd plan mr logs serve done discard help
set -l keyed attach cd plan mr logs serve done discard

complete -c t -f
complete -c t -n "not __fish_seen_subcommand_from $subs" -a start -d 'Start an agent on a Jira ticket'
complete -c t -n "not __fish_seen_subcommand_from $subs" -a list -d 'Tickets: agent state, MR, plan page'
complete -c t -n "not __fish_seen_subcommand_from $subs" -a attach -d "Open the ticket's agent session"
complete -c t -n "not __fish_seen_subcommand_from $subs" -a cd -d "cd into the ticket's worktree"
complete -c t -n "not __fish_seen_subcommand_from $subs" -a plan -d 'Open the plan page'
complete -c t -n "not __fish_seen_subcommand_from $subs" -a mr -d 'MR state + pipeline, open in browser'
complete -c t -n "not __fish_seen_subcommand_from $subs" -a logs -d "Recent output of the ticket's agent"
complete -c t -n "not __fish_seen_subcommand_from $subs" -a serve -d "Serve the ticket's worktree (backend + frontend)"
complete -c t -n "not __fish_seen_subcommand_from $subs" -a done-d 'MR merged: remove session, worktree, DBs, branch'
complete -c t -n "not __fish_seen_subcommand_from $subs" -a discard -d 'Abandon: remove everything local, incl. unpushed work'
complete -c t -n "not __fish_seen_subcommand_from $subs" -a help -d 'Show usage'

complete -c t -n "__fish_seen_subcommand_from $keyed" -a '(__t_complete_keys)'
complete -c t -n '__fish_seen_subcommand_from start' -s m -l model -x -a 'fable opus sonnet haiku' -d Model
complete -c t -n '__fish_seen_subcommand_from serve' -s a -l all -d 'Also start the worker'
complete -c t -n '__fish_seen_subcommand_from start' -s e-l effort -x -a 'low medium high xhigh max' -d Effort
