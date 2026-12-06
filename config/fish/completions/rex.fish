# Rex's own completions, generated from the installed version so they stay current.
command rex completion fish | source

# Rex doesn't suggest session names itself, so list them from the server.
function __rex_sessions
    command rex ls --json 2>/dev/null | jq -r '.sessions[] | "\(.label // .session_id)\tsession"'
end

# rex kill <Tab>: "all" (handled by ~/.config/fish/functions/rex.fish) and session names
complete -c rex -n '__fish_seen_subcommand_from kill' -f -a all -d 'Kill every session'
complete -c rex -n '__fish_seen_subcommand_from kill' -f -a '(__rex_sessions)'

# -s/--session SESSION on any subcommand
complete -c rex -n '__fish_prev_arg_in -s --session' -f -a '(__rex_sessions)'
