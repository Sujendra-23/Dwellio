# Dwellio AI

Native interior-design apps: **Kotlin + Jetpack Compose for Android** and **Swift + SwiftUI for iOS**. Projects, photos and history stay on the device. Optional accounts save your country and shopping address; room projects stay on the device with no project sync. Optional AI processing is off by default.

## Test on Android

The source repository and test release are private. Sign in to the GitHub account with repository access to download the APK. Local builds are generated under `output/` and are excluded from Git.

Install [Dwellio-test.apk](https://github.com/Sujendra-23/Dwellio/releases/download/v0.9.0/Dwellio-test.apk), version **0.9.0 (9)**, on Android 7.0 or later. Install as an update to retain rooms from the earlier app. Export a `.dwellio` backup before uninstalling or changing phones. This uses the existing development signing key and is a test build. [Testing guide](docs/ANDROID_TEST.md).

Start with **Live camera**: mark floor corners and a ceiling edge, review the estimated wall dimensions, choose a budget, then try furniture and style colors over the moving camera. Save locally without taking a photo, or choose Snapshot explicitly. [Guided scan instructions and limitations](docs/AR_TESTING.md). **New room** remains available for manual measurements/photo projects. Tap furniture to open its lowest listed exact-product seller.

## Simpler setup

Start with Live camera as a guest. Account signup asks only for email and password; adding a full address is a separate optional action. Manual setup shows width, length and height, with names, style, budget, postal details and photos under optional controls. Scan review reuses defaults, with Change and Wall measurements available when needed. Guest country choices in Discover are remembered locally; a fresh install starts from the device region where the catalog is available.

## Available features

- Create account, email verification, login, password recovery, secure sessions and account deletion. Saved country/address tailors Discover and new-room shopping defaults. [Account setup](docs/ACCOUNTS.md).

- Native camera capture and system photo picker; resized, metadata-stripped room photos.
- Local room briefs, style, dimensions, door clearance, budget and shopping region.
- Catalog of 24 source-linked IKEA products across India and the US.
- Budget-aware layout suggestions that preserve fixed existing furniture and obstacles.
- Draggable plan with 5 cm snapping, rotation, replacement, removal and editable photo product tags.
- Interactive 3D dimension models with orbit/zoom. These are approximate models, not retailer replicas.
- Fit checks for scanned floor polygons (including concave spaces), bounds, heights, overlap and measured door clearance. Unknown dimensions stay unverified.
- Immutable history, undo/redo, restoring branches, duplication and archiving.
- Complete `.dwellio` backup transfer with photos/history and no service credentials.
- Live camera with guided floor-outline/ceiling-height scanning, wall-face review, dimension/budget-aware suggestions, instant style colors, full layout or one-piece placement, local saves and explicit snapshots. [AR testing](docs/AR_TESTING.md).
- Live multilingual speech/text conversation, interruption, local transcripts and room-edit review cards. Hosted personal test service available; no Mac or USB dependency. Free-hosted voice sessions run for up to two minutes.
- Reviewed voice/text commands for layout, budget, style, undo/redo and fit; spoken fit reports.
- Light/dark appearance, scalable text, tablet layouts and native platform navigation.
- Optional AI photo previews, original-photo comparison, persisted request IDs and recovery. Uses the hosted processor, with the OpenAI key stored only on the server. [Hosted setup](docs/HOSTED_AI.md); [local development](docs/AI_PROCESSOR.md).
- iOS RoomPlan on supported LiDAR hardware, with review of estimated bounding dimensions. Manual measurement works on both platforms.

Prices are item prices among connected sellers, not a market-wide cheapest-price guarantee. Fresh exact-SKU prices take priority. Recorded prices show their dates. Shipping, tax, stock and delivery require seller confirmation. Additional sellers need authorized feeds.

Camera AR and live conversation are implemented in both native apps. Hosted synthetic-image and Realtime audio checks pass, and the OnePlus 9R is configured for HTTPS use over Wi-Fi/mobile data. The new 0.9.0 update must be installed on the phone to use the guided scan. Physical AR tracking/measurement accuracy, LiDAR and microphone acoustics still need device checks. Collaboration is outside the local-only project design.

## Build the native apps

```sh
./tool/native android             # verified APK/checksum in output/android
./tool/native android --install   # update a connected Android device
./tool/native android-test        # native unit/UI/storage tests
./tool/native ios                 # iOS simulator build
./tool/native ios-device          # unsigned iPhone/iPad build
./tool/native swift-test          # Swift core tests
```

Requires JDK 17 and Android SDK 36 for Android; Xcode with iOS SDK for Apple builds. The helper stages sources outside iCloud Desktop and keeps generated output in the local cache. It reads only allowlisted public Supabase account settings from `.env`; provider/admin credentials are never bundled. Open `native/android` in Android Studio and [Dwellio.xcodeproj](native/ios/Dwellio.xcodeproj) in Xcode. Set your Apple signing team to install on a real iPhone. Debug uses a separate `.dev` app ID; release retains `com.dwellio.dwellio` and the previous local format.

The deployed personal AI service is documented in [Hosted AI](docs/HOSTED_AI.md). Room libraries remain local; generated results are retained temporarily for download, with scheduled cleanup.

The earlier Flutter implementation in `lib/`, `android/` and `ios/` remains as a migration reference. Current native apps contain no Flutter runtime or Supabase SDK. [Verification and limitations](docs/VERIFICATION.md).

Physical phones use their own cameras. Android Emulator can map the Mac webcam; iOS Simulator has an explicit debug-only localhost bridge. See [native camera testing](docs/NATIVE_CAMERA.md).
