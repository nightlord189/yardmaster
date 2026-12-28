#!/bin/sh
# Yardmaster helper script — needed only by the App Store version of Yardmaster.
#
# macOS runs scripts from ~/Library/Application Scripts/com.aburavov.yardmaster/ outside the App Sandbox,
# and only you can put a script there. Yardmaster uses it for three things, all limited to Google Chrome:
#   open <Chrome executable> <args…>   hand a link to the running Chrome with --profile-directory
#   launch <Chrome app> <args…>        start Chrome with those arguments when it is not running
#   profiles <file>                    copy Chrome's profile list ("Local State") for Yardmaster to read
set -eu

chrome_only() {
    case "${1:-}" in
        */"Google Chrome.app" | */"Google Chrome.app/Contents/MacOS/Google Chrome") ;;
        *) echo "yardmaster-helper: refusing to run ${1:-nothing}" >&2; exit 65 ;;
    esac
}

command="${1:-}"
[ $# -gt 0 ] && shift

case "$command" in
    open)
        chrome_only "${1:-}"
        exec "$@"
        ;;
    launch)
        chrome_only "${1:-}"
        app="$1"
        shift
        exec /usr/bin/open -a "$app" --args "$@"
        ;;
    profiles)
        # $HOME may point into a container here; ask Directory Services for the real home.
        home=$(/usr/bin/dscl . -read "/Users/$(/usr/bin/id -un)" NFSHomeDirectory | /usr/bin/awk '{print $2}')
        exec /bin/cp "$home/Library/Application Support/Google/Chrome/Local State" "$1"
        ;;
    *)
        echo "usage: yardmaster-helper.sh open|launch|profiles …" >&2
        exit 64
        ;;
esac
