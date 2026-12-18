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
        "${compiler[@]}" Sources/Core/*.swift Sources/CLI/*.swift -o "$work/dashboard"
        app="$work/AI Assistant Dashboard.app"
        icons="$XDG_CACHE_HOME/Dashboard.iconset"
        mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$icons"
        "${compiler[@]}" Scripts/Icon.swift -o "$XDG_CACHE_HOME/draw-icon"
        "$XDG_CACHE_HOME/draw-icon" "$icons"
        iconutil --convert icns "$icons" -o "$app/Contents/Resources/Dashboard.icns"
        "${compiler[@]}" Sources/Core/*.swift Sources/Mac/*.swift -o "$app/Contents/MacOS/Dashboard"
        cp Scripts/PersonalChat.mjs Scripts/PersonalProfile.mjs "$app/Contents/Resources/"
        cp Scripts/Info.plist "$app/Contents/Info.plist"
        codesign --force --sign - "$app"
        codesign --verify --strict "$app"
        touch "$app"
        echo "$app"
        ;;
    *) echo "Usage: $0 build|check|duet-mail [status|enable|disable] [--legacy-driver]" >&2; exit 2 ;;
esac
