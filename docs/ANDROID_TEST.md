# Test Dwellio on a real Android phone

Use [Dwellio-test.apk](https://github.com/Sujendra-23/Dwellio/releases/download/v0.9.0/Dwellio-test.apk), native Kotlin/Compose **0.9.0 (9)**. Transfer it by USB or another method you trust, open it in Files and allow installation from that source if Android asks. Install as an **update** to keep rooms. The package retains `com.dwellio.dwellio` and the earlier development signature. Do not uninstall first.

With USB debugging enabled:

```sh
adb devices
adb install -r output/android/Dwellio-test.apk
```

No account is needed to design a room. **Enter room size** shows three size fields; **More room options** retains name, style, country, budget, postal code, notes and door clearance. **Add a photo** is optional. Account signup asks for email/password; after login, the address form stays closed until **Add a shopping address** is selected. Changing a guest shopping country in Discover is saved locally.

For signup/login/address setup, follow [Accounts](ACCOUNTS.md). Accounts need the configured Supabase project; local room editing remains available without signing in.

The current APK includes the project's public settings. The address table and password-confirmed deletion function are deployed; 20 live account/isolation checks passed with temporary users that were removed afterwards. Verification-code emails and recovery still await custom SMTP: the project's default free email service rejected the code templates. For an initial signup test using a project team email, follow the default confirmation link and return to Log in. Code entry and general-user email delivery need the SMTP setup in the Accounts guide.

Start with **Rooms → Live camera**, rather than Take photo or AI photo render. Mark floor corners in order, mark the ceiling edge, review each wall's estimated dimensions and choose a budget. **Try furniture** shows live 3D furniture; style chips change its colors immediately. Save room does not take a photo. [Full guided scan and physical-device checks](AR_TESTING.md). Install this 0.10.0 update to see the refreshed interface and simpler setup; the hosted connection settings are preserved by an update.

Try **Try a sample room** from the first-use home screen to open an editable local layout without entering any details.

Try these with airplane mode enabled (after any one-time AR-service installation):

1. Enter room size → check dimensions in **centimetres**, optionally add a photo with Take photo or Choose photo, and save.
2. Suggest layout → view it in 3D. Drag to orbit and pinch to zoom.
3. Plan → drag a piece. Its Edit control changes position, rotation, fixed status, replacement or photo tag. Check the fit report.
4. Add measured existing furniture or an obstacle. Suggest another layout and check that fixed items stay put.
5. Undo, redo and open Version history. Restore an older design. Close/reopen the app and check the saved room.
6. Room actions → Export project backup. Import that `.dwellio` file and check the independent copy with photos/history.
7. Settings → dark mode and the phone's larger text setting. Archive/restore a room. Export before testing permanent deletion.

Turn on the network for shopping. Tap a product in Discover, Plan, 3D or a photo tag: the exact seller listing should open automatically. The lowest connected item price is compared; shipping, stock, delivery and checkout total need seller confirmation. Recorded prices remain labeled if live checks are unavailable. Only IKEA is bundled currently.

Voice / text supports `suggest layout`, `set budget 30000`, `style Japandi`, `undo`, `redo` and `check fit`. Review spoken words before running a command. Device speech services may use the network; typed commands remain available.

**Live camera** is available directly on Rooms and in an existing room. It runs locally, scans before suggesting furniture in a new live draft, and supports style changes without an OpenAI call. Supported AR hardware and Google Play Services for AR are required; Plan/3D remain available on unsupported devices. Camera measurements need physical validation.

**Live conversation** adds two-way multilingual speech, interruption and typed chat. The configured phone already uses the hosted service; choose a language, then start voice or text. Review suggested edits before tapping Apply. End the session, reopen saved conversations and check the local transcript.

AI images are optional and disabled on fresh installs. The configured OnePlus has online AI enabled. The OpenAI key stays in hosted server secrets; local editing needs no credentials. See [Hosted AI](HOSTED_AI.md). The [local development guide](AI_PROCESSOR.md) is an optional developer workflow.

The OnePlus 9R now has version 0.7.0 configured for the hosted HTTPS processor, with online AI enabled. Its in-app cloud connection passed; an authenticated HTTPS request from the phone also passed after the Mac processor was stopped and USB forwarding removed. You can unplug USB and use Wi-Fi or mobile data from anywhere. Create a room with a photo, save it, then use the separate **AI photo render** or **Live conversation**. These personal test features do not require login. Voice sessions currently last up to two minutes on the free hosted setup. The camera permission prompt and camera-app launch were verified without taking a photo; microphone acoustics and your own room-photo result remain device checks. [Hosted service details](HOSTED_AI.md).

This is a development-signed test package. Camera capture requests camera permission when used and delegates to the phone's camera app; gallery selection uses the system picker, with no broad storage permission. Projects are private to the app and automatic Android backup is disabled. Uninstalling or clearing app data removes local rooms; exported backups are your recovery path.
