# upm-mobile

Flutter mobile client for Utama Project Management.

## Requirements

- Flutter 3.47.2 or a compatible stable release
- Dart 3.13 or newer
- Xcode and CocoaPods for iOS development
- Android Studio/Android SDK for Android development

## Set up a new development machine

```bash
git clone https://github.com/kangcepu/upm-mobile.git
cd upm-mobile
flutter pub get
flutter doctor -v
```

### Run on iOS

Connect and trust the iPhone, enable Developer Mode, then run:

```bash
cd ios
pod install
cd ..
flutter devices
flutter run -d <ios-device-id>
```

For a normal release installation, configure Apple signing in Xcode and run:

```bash
flutter build ios --release
```

The generated app is available at `build/ios/iphoneos/Runner.app`.

### Run on Android

Connect an Android device with USB debugging enabled, then run:

```bash
flutter devices
flutter run -d <android-device-id>
```

The Gradle wrapper is committed, so Android builds do not depend on a globally
installed Gradle version.

## Android release signing

Release credentials are intentionally not stored in Git. Transfer the existing
keystore through a secure channel, place it at
`android/app/upm-release-key.jks`, then create the local configuration:

```bash
cp android/key.properties.example android/key.properties
```

Replace the placeholders in `android/key.properties` with the real signing
values. Never commit either of these private files.

## Files intentionally excluded from Git

- `build/`, `.dart_tool/`, Pods, and generated Flutter artifacts: recreated by
  `flutter pub get`, `pod install`, or a build command.
- `android/local.properties`: generated locally by Flutter/Android Studio.
- `android/key.properties` and `*.jks`: private Android release credentials.
- Xcode user data and provisioning profiles: generated for each Apple account
  and development machine.

Application source, platform projects, dependency lockfiles, Gradle wrapper,
assets, and tests are committed to the repository.
