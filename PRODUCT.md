# Product

<!-- impeccable:product-schema 1 -->

## Platform

adaptive

Installed Android and iOS apps. The user's mobile requirement supersedes the reference PDF's web-first sequence. Latest stack choice: native Kotlin/Jetpack Compose on Android and native Swift/SwiftUI on iOS.

## Stack

Two standalone native apps in `native/android` and `native/ios`. Local JSON with atomic saves/recovery, private photo storage and portable `.dwellio` backups. Optional FastAPI/OpenAI transient processing; Supabase Auth/private delivery profiles for optional accounts; no project sync. Legacy Flutter source is retained for migration reference and is absent from the distributed native binaries.

## Users

People trying furniture over a live camera or planning interior decoration from a room photo. Initial catalog regions: India and the United States. Retailer catalog agreements and broader launch markets remain external work.

## Product Purpose

Use a live camera scan or room photo, measured dimensions, style and budget to create an editable concept linked to real products. Show known facts, source dates and uncertainty clearly.

## Capabilities and Constraints

Local photo projects, briefs, measured layouts, furniture editing, obstacles, fit warnings, dimension-model 3D, history, voice/text commands and manual backup transfer work locally. Optional AI is off by default and requires a specific preview request. Provider keys stay on the processor. Generated images cannot establish exact measurements or guarantee product appearance or fit.

Automatic OS project backup is disabled; uninstalling or clearing app data loses local rooms unless manually exported. Exports exclude service credentials. The processor holds photos/briefs/results temporarily and retains only opaque request status/quota metadata for duplicate-charge protection. Provider retention still applies to optional online processing.

RoomPlan is gated to LiDAR iOS hardware and needs physical measurement validation. Live camera starts with a guided 3–12-corner floor scan and marked ceiling edge, reviews derived wall faces, then uses the floor polygon/height/budget to suggest furniture. It assumes a level floor and uniform ceiling; hidden surfaces and obstacles are not automatically reconstructed. Camera AR uses tracked surfaces and dimension models with illustrative live style colors; saved relative positions need re-alignment each session. Realtime multilingual speech/text uses the optional processor with local transcripts and explicit review of room edits. Physical tracking and live provider behavior need device/account validation. Collaboration remains outside the local-only scope. Only connected exact-product sellers are compared; final price, delivery and stock require checkout confirmation.

## Evidence on Hand

User requested both platforms, SwiftUI iOS, Kotlin/Compose Android, local-only projects and optional online AI. Latest request adds create-account/login and saved country/address recommendations. Account identity and address may be stored in Supabase; room content remains local. Reference: `/Users/sujendra/Downloads/Dwellio_AI_Complete_Project_Roadmap.pdf`. Existing brand world uses plum, warm neutral surfaces, native fonts and content-led room previews.

## Setup experience

Guest-first design is the default. Camera scanning needs no account, address, name or photo. Manual setup exposes three size fields; other settings remain available through More room options. Email/password signup uses a generic editable display name until a name is supplied with an optional saved address. Signing in must never force address entry. Discovery remembers guest country selection locally; initial shopping region uses the device region for US/India, with India as the catalog fallback. Live conversation should reuse the supplied room brief and ask only essential clarifying questions.

## Accessibility & Inclusion

Touch targets, native safe areas/navigation, semantic controls, tablet adaptation and scalable text. Voice has typed and visual alternatives. Use native appearance and accessibility settings; verify TalkBack/VoiceOver and hardware behavior on actual devices.
