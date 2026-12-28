#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
export CARGO_TARGET_DIR="$PWD/build/gst-rust" CARGO_PROFILE_DEV_DEBUG=0
if [ -n "${PREFIX:-}" ] && [ -d "build/gst-deps$PREFIX/lib" ]; then
  root=$PWD/build/gst-deps$PREFIX
  if [ -f "$root/lib/libsoup-3.0.so" ] && [ ! -e "$root/lib/libsoup-3.0.so.0" ]; then
    ln -s libsoup-3.0.so "$root/lib/libsoup-3.0.so.0"
  fi
  export GST_REGISTRY="$PWD/build/comparison-registry-$(stat -c %Y "$root/lib/libsoup-3.0.so.0").bin"
  export PKG_CONFIG_PATH="$root/lib/pkgconfig" LIBRARY_PATH="$root/lib"
  export LD_LIBRARY_PATH="$root/lib:$PREFIX/lib" GST_PLUGIN_PATH="$root/lib/gstreamer-1.0" GST_REGISTRY_FORK=no
fi
manifest=windows/comparison/Cargo.toml
cargo test --locked --manifest-path "$manifest" -j 2
export WATCHTO_FIXTURE="file://$PWD/build/ab"
ffmpeg -hide_banner -loglevel error -y -f lavfi -i testsrc2=size=320x180:rate=60000/1001 -f lavfi -i sine=frequency=440:sample_rate=48000 -t 4 -c:v libvpx -deadline realtime -cpu-used 8 -c:a libopus build/ab.webm
ffmpeg -loglevel error -y -i build/ab.webm -an -c copy build/ab-video.webm -vn -c copy build/ab-audio.webm
mkdir -p build/ab-adaptive
ffmpeg -loglevel error -y -i build/ab.webm -c:v libx264 -preset ultrafast -g 60 -c:a aac -f dash -seg_duration 1 -hls_playlist 1 -hls_master_name stream.m3u8 build/ab-adaptive/stream.mpd
python -m http.server 19783 --bind 127.0.0.1 --directory build/ab-adaptive >build/ab-server.log 2>&1 &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
export WATCHTO_ADAPTIVE=http://127.0.0.1:19783
cargo test --locked --manifest-path "$manifest" real_muxed_and_split_playback -- --ignored --nocapture
