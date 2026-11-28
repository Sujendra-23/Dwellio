# Native camera testing

Physical Android phones and iPhones use their own camera through the native capture flow. Imported photos are resized and metadata is stripped before the app saves them. AI upload is a separate, optional action.

## Android Emulator / Mac webcam

Start an AVD with its camera mapped to a Mac webcam, then open Dwellio's Camera button. The native app delegates to the emulator's camera app.

```sh
~/Library/Android/sdk/emulator/emulator -webcam-list
./tool/test_camera android --avd Dwellio_Android_36 --webcam webcam0
```

If an emulator is already running, its camera mapping stays as configured at startup. Use Android Studio Device Manager to select Webcam for the back camera and restart that AVD if the preview is black. AVDs launched with `-camera-back none` cannot show the Mac camera. The phone APK does not contain a Mac-camera bridge.

## iOS Simulator / explicit debug bridge

The iOS simulator has no physical camera. In one terminal:

```sh
python3 tool/mac_camera_bridge.py
```

In another, use an available booted simulator ID:

```sh
xcrun simctl list devices booted
./tool/test_camera ios --device YOUR_SIMULATOR_UDID
```

Open **New room → Camera**. The debug simulator screen reads the authenticated `127.0.0.1:8746/frame.jpg` feed. Capture room saves the chosen frame locally. The token is supplied through the launch environment, not written into the application bundle. The bridge captures no audio and keeps live frames in memory; stop it with Ctrl-C when done. The source defaults to `MacBook Air Camera`; `--device` on `mac_camera_bridge.py` selects another ffmpeg camera name.

This simulator feed is compiled only for DEBUG simulator builds. Release iOS apps use the iPhone/iPad camera and have no bridge reader. If the bridge is not explicitly enabled, the simulator screen explains how to choose a photo instead.
