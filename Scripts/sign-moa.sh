#!/bin/bash
# Sign only the staged Moa bundle. A clean checkout needs no developer account.
set -euo pipefail
candidate=$1
installed=$2
mode=$3
identifier=io.github.king1cell.assistant-dashboard
requirement='identifier "io.github.king1cell.assistant-dashboard" and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
team=
previous=
fail() { echo "$1" >&2; exit 1; }
check_bundle() {
    [[ ! -L "$1" && "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist")" == "$identifier" ]] ||
        fail "Expected a Moa app bundle."
}
check_bundle "$candidate"
if [[ -e "$installed" || -L "$installed" ]]; then
    check_bundle "$installed"
    /usr/bin/codesign --verify --strict "$installed"
    details=$(/usr/bin/codesign -dv "$installed" 2>&1)
    if ! grep -q '^Signature=adhoc$' <<< "$details"; then
        /usr/bin/codesign --verify --strict -R="$requirement" "$installed"
        team=$(sed -n 's/^TeamIdentifier=//p' <<< "$details")
        previous=$(/usr/bin/codesign -dr - "$installed" 2>&1 | sed -n 's/^designated => //p')
        [[ "$team" =~ ^[A-Z0-9]{10}$ && -n "$previous" ]] || fail "Could not verify the installed Moa identity."
        mode=developer-id
    fi
fi
case "$mode" in
    developer-id)
        identity=$(/usr/bin/security find-identity -v -p codesigning |
            awk -v team="$team" '/"Developer ID Application:/ && (team == "" || index($0, "(" team ")\"")) {print $2}')
        [[ "$identity" =~ ^[A-Fa-f0-9]{40}$ ]] ||
            fail "One matching Developer ID Application identity is required. Moa was not replaced."
        /usr/bin/codesign --force --sign "$identity" --options runtime --timestamp "$candidate"
        /usr/bin/codesign --verify --strict -R="$requirement" "$candidate"
        if [[ -n "$previous" ]]; then
            /usr/bin/codesign --verify --strict -R="$previous" "$candidate"
            current=$(/usr/bin/codesign -dr - "$candidate" 2>&1 | sed -n 's/^designated => //p')
            [[ "$current" == "$previous" ]] || fail "The designated requirement changed. Moa was not replaced."
        fi
        ;;
    adhoc) /usr/bin/codesign --force --sign - "$candidate" ;;
    *) fail "Unknown signing mode." ;;
esac
/usr/bin/codesign --verify --strict "$candidate"
