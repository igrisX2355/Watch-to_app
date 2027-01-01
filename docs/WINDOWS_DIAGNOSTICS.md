# Windows diagnostic candidate

This candidate collects evidence on the i5-6300U for independent playback and
microphone failures. CI does not establish physical audio, display smoothness,
GPU decode correctness, or capture-to-display latency.

## Run and return results

Use the complete Native release folder or standalone EXE first. The Profile
artifact is a separate complete folder; extract it separately and run watchto.exe.
Use the same display scale, refresh rate, power mode, source and quality when
comparing captures. Keep the laptop plugged in and record the Windows version.

1. Click **Diagnostics**, then **Start capture**. Close the panel; reproduce
   the YouTube failure normally. Open Diagnostics and **Stop and export**.
2. Leave the current player/room. Start a new capture and run **Test Automatic**
   and **Test Compatibility** separately. Both should show moving test patterns
   and a quiet pure test tone for eight seconds. Stop the local test afterward.
3. Start a capture and choose the built-in microphone in Diagnostics. Press
   **Test mic for 15 seconds** and talk. Note whether the level and callback
   count move. Repeat in a separate capture with the TWS microphone.
   This meter does not join a room or send voice. Mute room voice before testing.
4. Join the Android peer and capture Windows listening, unmute, speaking,
   switching microphone, Bluetooth reconnect, and minimizing/restoring.
   Verify both directions independently before adding playback.
5. Capture 60 seconds of browsing, scrolling, focus/typing, rapid reactions,
   theme changes, window resize/fullscreen and simultaneous animations during
   playback and two-way voice. Repeat in Profile mode for attribution.

Export writes a ZIP to %LOCALAPPDATA%/Soul Watch/Diagnostics; the panel shows
the exact path and offers Copy path. Return each ZIP with its scenario and what
you observed. No app telemetry is uploaded automatically. The ZIP contains:

- summary.json: build, mode, CPU/GPU driver names, display, UI/raster p50/p95/p99,
  actual-refresh-budget misses and 120 Hz budget misses, retained/dropped counts.
- frames.json and timeline.json: Flutter UI/raster work on separate tracks;
  open the timeline in Perfetto. These are not physical presentation timestamps.
- events.json: allowlisted playback phases/errors, upstream status categories,
  endpoint stages/codes, microphone callback/level counters, relay frame counts,
  process RSS/CPU and native copy/presentation-gap maxima.

Five-minute recordings retain at most 40,000 frame samples and 4,000 events.
Exports are encoded and written on a worker isolate. No microphone recordings,
chat, device labels, signed URLs, credentials or room/user IDs are exported.
The hardware summary includes CPU/GPU model and driver, not device identifiers.
The current native counters measure delivery/copy work, not monitor presentation.

## Optional GPU attribution

The app marks GPU utilization unavailable rather than estimating it. For an
optional system trace, run the bundled helper in an elevated PowerShell window:

    ./capture_windows_trace.ps1 -Seconds 30

It uses WPR CPU/GPU profiles with memory recording and saves a separate ETL.
It never cancels another recording. Open the ETL in Windows Performance Analyzer.
ETL is system-wide and can contain process/path metadata; review before sharing.
No system trace runs automatically.

## Qualification gates

Require real two-way audio with built-in and TWS microphones, independent
input/output recovery, sustained playback and Android-to-Windows screen receive.
Compare UI/raster p50/p95/p99, missed frames, CPU, memory and optional GPU on
identical before/after scenarios. A 120 Hz frame gives each pipelined UI/raster
thread 8.33 ms; also assess the actual monitor refresh rate. Existing visual
profiles remain unchanged until measurements justify rendering changes.

Synthetic fixture regeneration (moving pattern plus pure tone; no music):

    ffmpeg -f lavfi -i testsrc2=size=640x360:rate=60 \
      -f lavfi -i sine=frequency=440:sample_rate=48000 -t 8 \
      -vf format=yuv420p -c:v libx264 -preset veryfast -crf 30 -g 60 \
      -c:a aac -af volume=0.12 -b:a 64k -movflags +faststart assets/diagnostic-av.mp4
