#!/bin/bash
# A per-user login item for paired Duet mail and the optional Dots evening review.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
mkdir -p .codex/cache .codex/tmp .codex/work
export TMPDIR="$PWD/.codex/tmp" XDG_CACHE_HOME="$PWD/.codex/cache"
app="$PWD/.codex/work/Moa.app"
legacy="$PWD/.codex/work/AI Assistant Dashboard.app/Contents/MacOS/Dashboard"
binary="$app/Contents/MacOS/Dashboard"
label=io.github.king1cell.assistant-dashboard.duet-mail
domain="gui/$(id -u)"
file="$HOME/Library/LaunchAgents/$label.plist"
if [[ -e "$file" || -L "$file" ]]; then
    [[ -f "$file" && ! -L "$file" && -O "$file" &&
       "$(plutil -extract Label raw "$file")" == "$label" &&
       "$(plutil -extract ProgramArguments.1 raw "$file")" == "--check-duet-mail" ]] &&
    registered=$(plutil -extract ProgramArguments.0 raw "$file") &&
    [[ "$registered" == "$binary" || ( "$registered" == "$legacy" && "$legacy" -ef "$binary" ) ]] || {
        echo "Another installation owns this item." >&2
        exit 1
    }
fi
case "${1:-}" in
    enable)
        [[ -x "$binary" ]] && codesign --verify --strict "$app" || exit 1
        if [[ ! -e "$file" ]]; then
            mkdir -p "$HOME/Library/LaunchAgents"
            tmp=$(mktemp "$TMPDIR/duet.XXXXXX")
            trap 'unlink "$tmp"' EXIT
            plutil -create xml1 "$tmp"
            plutil -insert Label -string "$label" "$tmp"
            plutil -insert ProgramArguments -json '[]' "$tmp"
            plutil -insert ProgramArguments.0 -string "$binary" "$tmp"
            plutil -insert ProgramArguments.1 -string "--check-duet-mail" "$tmp"
            plutil -insert RunAtLoad -bool true "$tmp"
            plutil -insert LimitLoadToSessionType -string Aqua "$tmp"
            plutil -insert StartCalendarInterval -json '[{"Minute":0},{"Minute":15},{"Minute":30},{"Minute":45}]' "$tmp"
            plutil -lint "$tmp" >/dev/null
            (set -C; cat "$tmp" > "$file")
        fi
        if ! launchctl print "$domain/$label" >/dev/null 2>&1; then
            launchctl bootstrap "$domain" "$file"
        fi
        launchctl print "$domain/$label" >/dev/null
        echo "Enabled · login and every 15 minutes"
        ;;
    status)
        if launchctl print "$domain/$label" >/dev/null 2>&1; then
            echo "Enabled"
        else
            echo "Not loaded"
        fi
        ;;
    disable)
        [[ -f "$file" ]] || exit 0
        if launchctl print "$domain/$label" >/dev/null 2>&1; then
            launchctl bootout "$domain/$label"
        fi
        unlink "$file"
        echo "Disabled"
        ;;
    *) echo "Usage: $0 enable|status|disable" >&2; exit 2 ;;
esac
