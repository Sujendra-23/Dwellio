# Dwellio AI

Dwellio is a Flutter app for **Android and iOS**. The supplied roadmap is reference material; the user's mobile requirement replaces its web-first frontend plan.

## Available in the app

- Capture or import a room photo; store projects privately on the device.
- Enter room/door dimensions in metres or feet, shopping country/postal code, style, budget and keep/avoid notes.
- Create a dimension-based furniture layout and edit it in a draggable floor plan.
- Browse 24 source-linked IKEA offers across India and the United States. Recorded prices, dimensions and source dates are shown; stock and postal delivery are unverified.
- Tap products in the photo, plan, 3D view or catalog to open the lowest recently checked exact-product listing; recorded prices are labeled when live checks are unavailable. Editing stays available through each item’s Edit button.
- Add, replace, rotate and remove furniture. Add measured furniture you already own or fixed obstacles.
- Inspect a perspective 3D view with orbit and zoom. Geometry uses dimension blocks, not photoreal product models.
- Check room bounds, furniture overlap, height and entered door clearance. Unknown measurements remain unverified.
- Review voice transcripts or type commands, then run supported editor actions. Read fit reports aloud.
- Undo, redo, restore immutable versions, compare an AI preview to the original, archive rooms, and export/import a complete `.dwellio` project.
- Use native Android/iOS navigation, light/dark appearance and scalable text.

**Prepared for credentials:** Supabase email accounts, private photo/project sync, cross-device history merging, password recovery and account deletion; authenticated OpenAI room analysis and image edits through a FastAPI server; durable jobs with idempotency and restart recovery. These live integrations have not been verified against your account yet. Follow [cloud setup](docs/CLOUD_SETUP.md).

**Hardware path:** Apple RoomPlan capture is implemented behind supported LiDAR hardware and iOS 16+. Imported sizes are estimated bounding rectangles requiring manual correction. It compiles for iOS but needs physical-device accuracy testing. Manual entry works on both platforms. AR preview, authorized live retailer feeds, realtime multilingual dialogue and collaboration remain advanced work.

## Install on your Android phone

The updated test package is [output/android/Dwellio-test.apk](output/android/Dwellio-test.apk). It uses the development signing key and runs local features without credentials. Install over the previous test build to retain its data.

Enable USB debugging, connect and authorize the phone, then:

```sh
adb -d install -r output/android/Dwellio-test.apk
```

Alternatively transfer the APK to the phone and open it in Files. A real phone uses its own camera.

## Connect Supabase and OpenAI

The necessary fields were added to `.env`, preserving existing settings. Fill the blank credential values using [`.env.example`](.env.example), apply the [Supabase SQL migration](supabase/migrations/202611210001_dwellio.sql), and allow the auth redirect `dwellio://auth-callback`.

```sh
./tool/run_server
# In a second terminal; use the ID from flutter devices:
./tool/run_app -d emulator-5554
```

`tool/run_app` injects only public configuration. OpenAI and Supabase service credentials remain on the server. For an Android phone over USB, run `adb -d reverse tcp:8877 tcp:8877` and use `DWELLIO_API_URL=http://localhost:8877` in a debug build. The helper maps localhost to `10.0.2.2` for Android emulators. Physical iPhones and distributed builds need an HTTPS server. See [full setup and live acceptance steps](docs/CLOUD_SETUP.md).

## Run and build

Use Flutter **3.41.9 / Dart 3.11.5**, pinned in CI. Android SDK 36, Java 17, Xcode 26.6, iOS 26.5 simulators and CocoaPods are installed on this Mac.

```sh
flutter pub get
flutter devices
./tool/flutter_native run -d DEVICE_ID
./tool/flutter_native build apk --release
./tool/flutter_native build ios --simulator --debug
```

On this Mac, Desktop's file provider adds metadata that breaks iOS signing. The helper syncs source to `~/Library/Caches/Dwellio/native-source` without those attributes, excluding `.env`, server code and generated files. Restart it after source edits to sync changes. The workspace `build` symlink exposes native build artifacts.

A physical iPhone also needs an Apple development team configured in `ios/Runner.xcworkspace`. Final store identities, icons, signing and distribution remain separate from local test builds.

## MacBook camera testing

```sh
./tool/test_camera android --home
./tool/test_camera ios --home
```

Press **Open camera**. Android maps the webcam by name; the iOS Simulator uses an authenticated debug-only loopback feed. Physical devices and release builds always use their native cameras. The feed keeps frames in memory without audio and releases the camera after five seconds without requests. A room photo is saved only when you explicitly capture it into a project.

## Verification

```sh
dart format --output=none --set-exit-if-changed lib test integration_test test_driver
flutter analyze
flutter test
python3 -m unittest discover -s test -p 'test_*.py'
server/.venv/bin/python -m unittest server.test_api server.test_catalog server.test_offers
./tool/flutter_native drive --driver=test_driver/integration_test.dart --target=integration_test/core_flow_test.dart -d DEVICE_ID
```

Shared tests cover geometry, budget/country filtering, fixed objects, immutable history/merges, photo validation, backup recovery, import and voice commands. Server tests use mocked providers for auth isolation, idempotency, account deletion, image edits, vision analysis and secret-key exclusion. Native journey checks cover product replacement, existing furniture, undo/redo, history, room forms, 3D, dark mode and enlarged text.

Native screenshots are written under the build copy's `output/validation/device`; reviewed copies are in this workspace's [output/validation](output/validation). See [verification notes](docs/VERIFICATION.md) for the actual results and limits. CI is configured but has not run remotely. Live Supabase policies, paid AI calls, physical-device speech/scanning accuracy and store builds require further verification.

## Source map

| Path | Purpose |
| --- | --- |
| `lib/domain.dart` | Room geometry, catalog records, fit, planning, history and voice intents |
| `lib/repository.dart` | Atomic local storage, photo validation, backup and project transfer |
| `lib/cloud.dart`, `lib/app_store.dart` | Private sync, account-scoped jobs and application actions |
| `lib/editor.dart`, `lib/room_canvas.dart` | Photo/plan/3D editor and accessible controls |
| `server/main.py` | Authenticated vision/image-edit service and durable worker |
| `supabase/migrations/` | Private storage, RLS, immutable history and job queue |
| `tool/import_catalog.py` | Reproducible factual catalog refresh; no retailer imagery copied |
| `tool/run_app`, `tool/run_server` | Local service and public-config app launchers |
| `docs/CLOUD_SETUP.md` | Credentials, migration, device networking and acceptance steps |
| `docs/MOBILE_ROADMAP.md` | Implemented scope and remaining milestones |
