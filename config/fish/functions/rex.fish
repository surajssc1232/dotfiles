function rex --wraps rex --description 'rex, plus "rex kill all"'
    if test (count $argv) -eq 2; and test "$argv[1]" = kill; and test "$argv[2]" = all
        set -l ids (command rex ls --json | jq -r '.. | .session_id? // empty' | sort -u)
        if test (count $ids) -eq 0
            echo "no rex sessions"
            return 0
        end
        command rex kill $ids
        return
    end
    command rex $argv
end
