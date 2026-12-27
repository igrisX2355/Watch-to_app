# watchto

A new Flutter project.

## Termux arm64 release

With the Flutter SDK, Android SDK and Termux-native NDK r29 installed, run from the repository root:

```sh
flutter pub get
cd android
ANDROID_NDK_HOME="$HOME/android-ndk-r29" ./gradlew assembleRelease \
  -PwatchtoNdk=29.0.14206865 -Ptarget-platform=android-arm64 -Ptarget=lib/main.dart
```

The explicit Gradle project property sets the NDK for both the app and native plugins such as `:jni`. Find the APK at `build/app/outputs/apk/release/app-release.apk` relative to the repository root.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
