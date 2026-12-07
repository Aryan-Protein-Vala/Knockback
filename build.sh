#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
target="$(uname -m)-apple-macos14"
swift_flags=(-swift-version 5 -O -lsqlite3)
mkdir -p build

if [[ "${1:-}" == "--test" ]]; then
    swiftc "${swift_flags[@]}" -target "$target" Sources/{Models,Haptics,NotificationStore,PartnerRelay}.swift Tests/Smoke.swift -o build/knockback-smoke
    node Tests/relay-smoke.mjs "$PWD/build/knockback-smoke"
    exit
fi

open_app=false
universal=false
for flag in "$@"; do
    case "$flag" in
        --open) open_app=true ;;
        --universal) universal=true ;;
        *) printf 'Usage: %s [--open] [--universal] or %s --test\n' "$0" "$0" >&2; exit 2 ;;
    esac
done

app="$PWD/build/Knockback.app"
staging="$(mktemp -d "$PWD/build/staging.XXXXXX")"
trap 'rm -rf "$staging"' EXIT
staged_app="$staging/Knockback.app"
mkdir -p "$staged_app/Contents/MacOS" "$staged_app/Contents/Resources"
cp Info.plist "$staged_app/Contents/Info.plist"
cp LICENSE-NOSPEAKER Resources/* "$staged_app/Contents/Resources/"

if "$universal"; then
    for architecture in arm64 x86_64; do
        swiftc "${swift_flags[@]}" -target "$architecture-apple-macos14" -parse-as-library Sources/*.swift -o "$staging/Knockback-$architecture"
    done
    lipo -create "$staging/Knockback-arm64" "$staging/Knockback-x86_64" -output "$staged_app/Contents/MacOS/Knockback"
else
    swiftc "${swift_flags[@]}" -target "$target" -parse-as-library Sources/*.swift -o "$staged_app/Contents/MacOS/Knockback"
fi
codesign --force --sign "${KNOCKBACK_SIGN_IDENTITY:--}" "$staged_app"
codesign --verify --strict "$staged_app"

if [[ -e "$app" ]]; then mv "$app" "$staging/previous.app"; fi
if ! mv "$staged_app" "$app"; then
    if [[ -e "$staging/previous.app" && ! -e "$app" ]]; then mv "$staging/previous.app" "$app"; fi
    exit 1
fi

printf 'Built %s\n' "$app"
if "$open_app"; then open "$app"; fi
