#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
manifest=windows/playback/Cargo.toml
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$PWD/build/playback-test}"
export CARGO_PROFILE_TEST_DEBUG=0 CARGO_PROFILE_DEV_DEBUG=0
unset WATCHTO_TEST_PUBLIC_VIDEO WATCHTO_TEST_HEIGHT WATCHTO_TEST_DELIVERY PUBLIC_QUALITY

case "${1:-offline}:$#" in
    offline:0|offline:1) mode=offline ;;
    resolve:2|play:2) mode=$1 ;;
    *) echo 'Usage: sh tool/check_windows_playback.sh [offline | resolve VIDEO_ID | play VIDEO_ID]' >&2; exit 2 ;;
esac

if [ "$mode" != offline ]; then
    case "$2" in
        *[!a-zA-Z0-9_-]*|'') echo 'Expected a video ID, not a URL' >&2; exit 2 ;;
    esac
    [ "${#2}" -eq 11 ] || { echo 'Expected an 11-character video ID' >&2; exit 2; }
    export WATCHTO_TEST_YTDLP="${WATCHTO_TEST_YTDLP:-$PWD/build/yt-dlp}"
    pinned=$(sed -n "s/^ *\$version = '\([^']*\)'$/\1/p" .github/workflows/windows.yml)
    installed=$(python3 "$WATCHTO_TEST_YTDLP" --ignore-config --no-plugin-dirs --version)
    [ -n "$pinned" ] && [ "$installed" = "$pinned" ] || { echo 'Helper does not match Windows pin' >&2; exit 1; }
    export WATCHTO_TEST_PUBLIC_VIDEO="$2"
fi

if [ "$mode" = resolve ]; then
    output=$(cargo test --offline --locked --lib --manifest-path "$manifest" -j 3 -- --exact streams::tests::acquisition_preflight --nocapture) || { printf '%s\n' "$output"; exit 1; }
    printf '%s\n' "$output"
    printf '%s\n' "$output" | grep -q 'Public acquisition passed:'
    exit
fi

export WATCHTO_TEST_MPV="${WATCHTO_TEST_MPV:-$PWD/build/termux-mpv/root${PREFIX:-/usr}/lib/libmpv.so}"
[ -r "$WATCHTO_TEST_MPV" ] || { echo 'Set WATCHTO_TEST_MPV to a local libmpv.so' >&2; exit 1; }
export LD_LIBRARY_PATH="$(dirname "$WATCHTO_TEST_MPV"):$PWD/build/compat-test/debug${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
if [ "$mode" = offline ]; then
    cargo fmt --manifest-path "$manifest" --check
    cargo test --offline --locked --lib --manifest-path "$manifest" -j 3 -- --include-ignored
    exit
fi

cargo build --offline --locked --manifest-path "$manifest" -j 3
export WATCHTO_TEST_PLANNER="$CARGO_TARGET_DIR/debug/libwatchto_playback.so"
output=$(flutter test --no-pub --reporter expanded test/windows_playback_test.dart --plain-name 'opt-in signed-out acquisition and playback through the Rust relay') || { printf '%s\n' "$output"; exit 1; }
printf '%s\n' "$output"
printf '%s\n' "$output" | grep -q 'A/V probe'
