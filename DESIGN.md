# Dwellio mobile design

Mode: Operate. Native Material 3 on Android and Cupertino navigation on iOS remain the visual authority. The existing plum accent is retained and expanded through semantic theme roles; this is a refinement of the shipped app, not a replacement visual world.

Use warm neutral backgrounds, tonal preview surfaces, 16dp content corners, native type roles and restrained plum action/selection states. Native system fonts carry labels and body. Avoid decorative gradients, invented icons, fake product photographs and marketing claims.

Room content leads: an interactive sample scene teaches the app on first use; saved rooms show large user-photo or measured-scene previews; furniture uses labeled dimension-based previews. Preserve authentic seller identity, source dates and price uncertainty.

Live camera is a primary action on Rooms and remains directly available in the editor. A guided floor-corner/ceiling-edge scan precedes furniture suggestions in a new camera draft. Review dimensions and budget before applying; show camera tracking/placement states, immediate style controls, full layout or one-piece selection, and separate Save room / Snapshot actions. The native camera fills the available space; controls scroll below it at large text sizes. One three-way Photo/Plan/3D control governs the saved-room editor. Live conversation opens a focused secondary screen. AR offers permission/support fallbacks and local saves. Conversation shows language, connection/microphone state, readable transcripts and Apply/Dismiss review cards. Selection brings item controls into view. Room cards and catalog tiles keep readable names, real dimensions and a clear next action. All controls meet 44pt/48dp touch sizes and text scales naturally. Dark appearance is designed through theme roles.

Room storage is on-device, with no project sync or automatic cloud backup. Optional Account screens extend the same native forms and plum palette: signup/login, email code, recovery and editable country/address. Private account/address data is stored in Supabase and cached securely on the phone. Discover states which region/postal code it uses and leaves unknown delivery unconfirmed. Optional AI processing is off until enabled; each preview and each live conversation needs an explicit request. Project exports are manual.

QA: inspect native phone and expanded layouts, light/dark and enlarged text in one batched pass; fix demonstrated defects once and confirm once.

Setup uses progressive disclosure: Home has one primary Live camera action, Enter room size as secondary, Account in the avatar and Import backup under Room options/Settings. Manual setup starts with three size fields; advanced room details and photos expand only on request. Camera scan review shows essential measurements with editable preference defaults and an optional wall list. Account signup has two fields; address collection starts only after Add a shopping address. Keep forms readable in a centred column on tablets. Avoid implementation names in ordinary product copy.

Home groups the interactive sample scene with one full-width Live camera button. On tablets this preview and action sit side by side; on phones they stack. Secondary actions use simple icon-and-chevron rows. Try a sample room creates a local, editable copy in the current shopping region. Saved room cards use a preview, readable title and clear navigation cue; storage status is text rather than an inactive chip.

Discover scrolls its filters with its products on Android so larger text cannot consume the whole browsing viewport. Selected categories have a checkmark as well as color. Product tiles show name, dimensions, recorded price, seller and an explicit View price/Add piece cue. Search can be cleared directly; empty results offer Clear filters. Neutral preview surfaces and semantic plum colors work in both appearances.

Once rooms exist, Home uses a compact camera action so saved projects appear sooner. Accessibility text sizes also use the compact start panel, keeping camera access ahead of the optional sample preview.
