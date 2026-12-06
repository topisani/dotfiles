# graft — query the repo's graft/ context graph from Kakoune
#
# :graft <query...> runs `graft ask` and lists the ranked hits in a *graft*
# buffer formatted like grep output, so the usual goto machinery applies:
# <ret> jumps to the hit (jump), jump-next/jump-previous walk the list,
# grep highlighting applies.

require-module jump
require-module fifo
require-module grep

define-command -override -params .. -docstring %{
graft [<query words>...]: query the graft/ context graph (`graft ask`)
All arguments are joined into a single query string. With no arguments, the
current selection is used. Hits open in a *graft* goto buffer; press <ret>
to jump to a hit, like with :grep.
} graft %{
    evaluate-commands -save-regs s %{
        set-register s %val{selection}
        evaluate-commands -try-client %opt{toolsclient} %{
            fifo -name *graft* -script %{
                trap - INT QUIT
                if [ $# -eq 0 ]; then
                    query=$(printf %s "$kak_reg_s" | tr '\n' ' ')
                else
                    query="$*"
                fi
                query=$(printf %s "$query" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
                if [ -z "$query" ]; then
                    echo "graft: empty query"
                    exit
                fi
                if ! command -v graft >/dev/null 2>&1; then
                    echo "graft: command not found"
                    exit
                fi
                # nearest ancestor with a graft/ index (same rule as graft itself)
                root=$PWD
                while [ ! -d "$root/graft" ] && [ "$root" != "/" ]; do
                    root=$(dirname "$root")
                done
                if [ ! -d "$root/graft" ]; then
                    echo "graft: no graft/ index above $PWD — run 'graft build'"
                    exit
                fi
                out=$(graft ask --json -- "$query" "$root" 2>/dev/null | jq -r --arg root "$root/" '
                    def loc: capture("^(?<f>[^:]+)(?::L(?<l>[0-9]+))?")
                         | .f + ":" + (.l // "1");
                    def desc: [.title // "", .snippet // ""]
                         | map(gsub("[[:space:]]+"; " ") | sub("^ | $"; ""))
                         | map(select(length > 0)) | join(" — ");
                    .hits[]?
                    # a pointer may list several comma-separated locations
                    | (.pointer | split(", ")) as $locs
                    | desc as $t
                    | $locs[] | loc + ": " + $t
                ')
                if [ -z "$out" ]; then
                    echo "graft: no hits for: $query — try different words, or 'graft build'"
                else
                    printf '%s\n' "$out"
                fi
            } -- %arg{@}
            set-option buffer filetype grep
            set-option buffer jump_current_line 0
        }
    }
}

define-command -override graft-next-match -docstring %{alias for "jump-next *graft*"} %{
    jump-next -matching \*graft(-.*)?\*
}
define-command -override graft-previous-match -docstring %{alias for "jump-previous *graft*"} %{
    jump-previous -matching \*graft(-.*)?\*
}
