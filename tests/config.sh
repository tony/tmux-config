#!/bin/sh
set -eu

root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd)
if [ "${1-}" != "--current" ]; then
    tool=vfox:libtmux/mise-tmux
    versions=$(mise ls-remote "$tool")
    [ -n "$versions" ] || { echo "mise-tmux returned no versions" >&2; exit 1; }
    for version in $versions; do
        mise exec "$tool@$version" -- sh "$root/tests/config.sh" --current "$version"
    done
    exit 0
fi

version=$(tmux -V)
case ${2-} in
    ''|preview) ;;
    *) [ "$version" = "tmux $2" ] || { echo "Requested $2, got $version" >&2; exit 1; } ;;
esac

dir=$(mktemp -d)
server() { tmux -S "$dir/server" "$@"; }
trap 'server kill-server >/dev/null 2>&1 || :; rm -rf "$dir"' EXIT
trap 'exit 1' HUP INT TERM
unset TMUX
server -f "$root/.tmux.conf" new-session -d -s config-test cat

check_option() {
    value=$(server show-options -gv "$1" 2>/dev/null) || return 0
    if [ "$value" != "$2" ]; then
        echo "$version expected $1=$2, got $value" >&2
        exit 1
    fi
}

# Confirm startup applied the config before a reload can mask a parse error.
for pass in startup reload reload; do
    if [ "$pass" = reload ]; then
        server source-file "$root/.tmux.conf"
    fi
    check_option prefix C-a
    check_option allow-passthrough on
    check_option copy-mode-line-numbers hybrid
    if server show-options -gv pane-scrollbars-timeout >/dev/null 2>&1; then
        check_option pane-scrollbars auto-hide
    else
        check_option pane-scrollbars off
    fi
    if features=$(server show-options -s terminal-features 2>/dev/null); then
        if [ "$pass" = startup ]; then
            original=$features
        elif [ "$features" != "$original" ]; then
            echo "$version changed terminal-features on reload" >&2
            exit 1
        fi
    fi
done
printf '%s passed startup and two reloads\n' "$version"
