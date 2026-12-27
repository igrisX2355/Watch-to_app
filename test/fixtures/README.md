The Windows bundle smoke test uses two seconds of black 3840×2160 60 FPS VP9
video and a separate silent AAC track. Regenerate from this directory:

```sh
ffmpeg -f lavfi -i color=black:s=3840x2160:r=60:d=2 -c:v libvpx-vp9 -threads 2 -speed 5 -row-mt 1 -crf 40 -b:v 0 blank-2160p.webm
ffmpeg -f lavfi -i anullsrc=r=48000:cl=stereo -t 2 -c:a aac -movflags +faststart silence.m4a
```

To exercise the Windows HLS relay with extensionless segments, run from the
repository root with FFmpeg, ffprobe and a POSIX shell:

```sh
export WATCHTO_HLS_FIXTURE="$(mktemp -d)"
ffmpeg -f lavfi -i color=black:s=3840x2160:r=60:d=2 -i test/fixtures/silence.m4a \
  -c:v libx264 -threads 3 -preset ultrafast -g 60 -c:a copy -f hls -hls_time 1 \
  -hls_segment_type fmp4 -hls_playlist_type vod "$WATCHTO_HLS_FIXTURE/main.m3u8"
(
  cd "$WATCHTO_HLS_FIXTURE" || exit 1
  sed -E 's/main([01]).m4s/\1/g' main.m3u8 > numbered.m3u8
  cp main0.m4s 0
  cp main1.m4s 1
)
flutter test test/windows_hls_test.dart
```
