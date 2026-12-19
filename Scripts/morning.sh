#!/bin/bash
# Optional per-user start for an existing dashboard. This never creates a Muse task.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
mkdir -p .codex/cache .codex/tmp .codex/work
export TMPDIR="$PWD/.codex/tmp" XDG_CACHE_HOME="$PWD/.codex/cache"
app="$PWD/.codex/work/Moa.app"
legacy="$PWD/.codex/work/AI Assistant Dashboard.app"
label=io.github.king1cell.assistant-dashboard.morning
domain="gui/$(id -u)"
file="$HOME/Library/LaunchAgents/$label.plist"
if [[ -e "$file" || -L "$file" ]]; then
    [[ -f "$file" && ! -L "$file" && -O "$file" &&
       "$(plutil -extract Label raw "$file")" == "$label" ]] &&
    registered=$(plutil -extract ProgramArguments.4 raw "$file") &&
    [[ "$registered" == "$app" || ( "$registered" == "$legacy" && "$legacy" -ef "$app" ) ]] || {
        echo "An existing registration belongs to another location." >&2
        exit 1
    }
fi
case "${1:-}" in
    enable)
        [[ -x "$app/Contents/MacOS/Dashboard" ]] && codesign --verify --strict "$app" || exit 1
        if [[ ! -e "$file" ]]; then
            mkdir -p "$HOME/Library/LaunchAgents"
            tmp=$(mktemp "$TMPDIR/morning.XXXXXX")
            trap 'unlink "$tmp"' EXIT
            plutil -create xml1 "$tmp"
            plutil -insert Label -string "$label" "$tmp"
            plutil -insert StartCalendarInterval -json '{"Hour":9,"Minute":5}' "$tmp"
            # Pass the bundle as an argument, never interpolate a path into shell source.
            plutil -insert ProgramArguments -json '["/bin/bash","-c"]' "$tmp"
            plutil -insert ProgramArguments.2 -string '
                while IFS= read -r executable; do
                    [[ "$executable" -ef "$1/Contents/MacOS/Dashboard" ]] && exit 0
                done < <(/bin/ps -x -o comm= | /usr/bin/grep -F "/Contents/MacOS/Dashboard")
                exec /usr/bin/open -gj "$1"' "$tmp"
            plutil -insert ProgramArguments.3 -string "$label" "$tmp"
            plutil -insert ProgramArguments.4 -string "$app" "$tmp"
            plutil -lint "$tmp" >/dev/null
            (set -C; cat "$tmp" > "$file")
        fi
        if ! launchctl print "$domain/$label" >/dev/null 2>&1; then
            launchctl bootstrap "$domain" "$file"
        fi
        launchctl print "$domain/$label" >/dev/null
        echo "Enabled · 09:05 local time"
        ;;
    disable)
        [[ -f "$file" ]] || exit 0
        if launchctl print "$domain/$label" >/dev/null 2>&1; then
            launchctl bootout "$domain/$label"
        fi
        unlink "$file"
        echo "Disabled"
        ;;
    *) echo "Usage: $0 enable|disable" >&2; exit 2 ;;
esac
