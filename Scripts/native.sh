#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p "$PWD/.codex/cache" "$PWD/.codex/tmp" "$PWD/.codex/work"
export TMPDIR="$PWD/.codex/tmp" XDG_CACHE_HOME="$PWD/.codex/cache"
export CLANG_MODULE_CACHE_PATH="$XDG_CACHE_HOME/ModuleCache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
umask 077
work="$PWD/.codex/work"
compiler=(xcrun swiftc)
if [[ "$*" == *"--legacy-driver"* ]]; then
    compiler+=(-disallow-use-new-driver)
fi
compiler+=(-target "$(uname -m)-apple-macos14.0" -module-cache-path "$CLANG_MODULE_CACHE_PATH" -whole-module-optimization)
case "${1:-}" in
    check)
        "${compiler[@]}" Sources/Core/*.swift Checks/*.swift -o "$work/Checks"
        "$work/Checks" "$work"
        ;;
    duet-mail)
        "${compiler[@]}" Sources/Core/*.swift Scripts/DuetMailSetup.swift -o "$work/DuetMailSetup"
        "$work/DuetMailSetup" "${2:-status}"
        ;;
    build)
        mode=adhoc
        for flag in "${@:2}"; do
            case "$flag" in
                --developer-id) mode=developer-id ;;
                --legacy-driver) ;;
                *) echo "Unknown build option: $flag" >&2; exit 2 ;;
            esac
        done
        live="$work/Moa.app"
        require_stopped() {
            if [[ -e "$live" ]] && /usr/sbin/lsof -t "$live/Contents/MacOS/Dashboard" >/dev/null 2>&1; then
                echo "Quit Moa and wait for any background check to finish." >&2
                exit 1
            fi
        }
        require_stopped
        stage=$(mktemp -d "$work/.moa-build.XXXXXXXX")
        trap 'rm -rf "$stage"' EXIT
        "${compiler[@]}" Sources/Core/*.swift Sources/CLI/*.swift -o "$stage/dashboard"
        app="$stage/Moa.app"
        icons="$XDG_CACHE_HOME/Moa.iconset"
        mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$icons"
        "${compiler[@]}" Scripts/Icon.swift -o "$XDG_CACHE_HOME/draw-icon"
        "$XDG_CACHE_HOME/draw-icon" "$icons"
        iconutil --convert icns "$icons" -o "$app/Contents/Resources/Moa.icns"
        "${compiler[@]}" Sources/Core/*.swift Sources/Mac/*.swift -o "$app/Contents/MacOS/Dashboard"
        cp Scripts/PersonalChat.mjs Scripts/PersonalProfile.mjs "$app/Contents/Resources/"
        cp Scripts/Info.plist "$app/Contents/Info.plist"
        bash Scripts/sign-moa.sh "$app" "$live" "$mode"
        touch "$app"
        require_stopped
        # Preserve the old bundle if the swap fails. Never clean up a failed rollback.
        trap - EXIT
        if [[ -e "$live" ]]; then mv "$live" "$stage/previous.app"; fi
        if ! mv "$app" "$live" || ! mv -f "$stage/dashboard" "$work/dashboard"; then
            if [[ ! -e "$app" ]]; then mv "$live" "$app"; fi
            if [[ -e "$stage/previous.app" ]]; then mv "$stage/previous.app" "$live"; fi
            exit 1
        fi
        rm -rf "$stage"
        echo "$live"
        ;;
    *) echo "Usage: $0 build [--developer-id] | check | duet-mail [status|enable|disable|review-enable|review-disable] [--legacy-driver]" >&2; exit 2 ;;
esac
