#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cache="${GRADLE_USER_HOME:-$HOME/.gradle}/caches/modules-2/files-2.1"
jar() { find "$cache/$1" -name '*.jar' -print | sort | head -1; }
compiler=$(jar org.jetbrains.kotlin/kotlin-compiler-embeddable/2.3.20)
stdlib=$(jar org.jetbrains.kotlin/kotlin-stdlib/2.3.20)
reflect=$(jar org.jetbrains.kotlin/kotlin-reflect)
coroutines=$(jar org.jetbrains.kotlinx/kotlinx-coroutines-core-jvm/1.8.0)
annotations=$(jar org.jetbrains/annotations/23.0.0)
androidx=$(jar androidx.annotation/annotation-jvm)
junit=$(jar junit/junit/4.13.2)
hamcrest=$(jar org.hamcrest/hamcrest-core/1.3)
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-${PREFIX:-/opt}/opt/android-sdk}}"
android="$sdk/platforms/android-36/android.jar"
test -f "$android"
output=$(mktemp -d "${TMPDIR:-/tmp}/watchto-voice-frames.XXXXXX")
trap 'rm -rf "$output"' EXIT HUP INT TERM
java -Dkotlin.colors.enabled=false -cp "$compiler:$stdlib:$reflect:$coroutines:$annotations" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler \
  -no-stdlib -no-reflect -jvm-target 17 \
  -classpath "$stdlib:$annotations:$androidx:$android:$junit" -d "$output" \
  "$root/android/app/src/main/kotlin/app/watchto/watchto/PartyMedia.kt" \
  "$root/android/app/src/main/kotlin/app/watchto/watchto/ScreenPacket.kt" \
  "$root/android/app/src/test/kotlin/app/watchto/watchto/ScreenPacketTest.kt" \
  "$root/android/app/src/test/kotlin/app/watchto/watchto/VoiceFramesTest.kt"
java -cp "$output:$stdlib:$junit:$hamcrest" org.junit.runner.JUnitCore app.watchto.watchto.VoiceFramesTest app.watchto.watchto.ScreenPacketTest
if [ -n "${VOICE_RUST_CACHE:-}" ]; then
  test -d "$VOICE_RUST_CACHE"
  set -- --test --cfg watchto_voice_frames --edition=2021 --crate-name watchto_voice_frames "$root/framework/media/src/voice_frames.rs" -o "$output/voice-readers"
  for directory in $(find "$VOICE_RUST_CACHE" -type d -name out); do
    set -- "$@" -L "dependency=$directory" -L "native=$directory"
  done
  for library in opus quinn rustls thiserror moq_net moq_tokio tokio bytes anyhow base64 url serde_json uuid jni rcgen; do
    artifact=$(find "$VOICE_RUST_CACHE" -name "lib$library-*.rlib" -print | head -1)
    test -n "$artifact"
    set -- "$@" --extern "$library=$artifact"
  done
  rustc "$@"
  "$output/voice-readers" --nocapture
fi
