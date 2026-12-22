# IOS_EXPERIENCE_PLAN — status bar, telephony and smoothness

Goal: AppDroid behaves like the iPhone it is showing: the status bar shows the phone's
signal and Wi-Fi, calls can be placed and answered, and the app opens straight into iOS
instead of sitting on a splash. Every phase is measured with the tools of
`PERFORMANCE_PLAN.md` (cold/warm `am start -W`, panel frame timestamps, `validate-run.sh`).

## Feature list

| Area | Feature | State |
| --- | --- | --- |
| Performance | No 120 s splash when the guest has no `home-ready` signal (reveal iOS live) | Phase 1 |
| Performance | Audio link retry backoff (500 ms -> 5 s) and one log line per state change | Phase 1 |
| Performance | GPU rendering (`libgpuhost.so` + reims bundle + Turnip): needs a macOS/Linux build | Phase 2 |
| Performance | CPU render scale / frame pacing knob for slow devices | Phase 2 |
| Status bar | One antenna group per active SIM (up to 2), each with 0-4 bars and service state | Phase 1 |
| Status bar | Real time, network type (LTE/5G/3G) and battery percentage; one Wi-Fi icon from Android connectivity | Phase 1 |
| Status bar | Ink and cover colours sampled from the guest frame: black on light apps, white on dark wallpaper, no black boxes | Phase 1 |
| Status bar | Carrier name in Control Center / lock screen | Phase 2 |
| Calls | Outgoing call from an in-app iOS-style dialer, account-aware `TelecomManager.placeCall` with `ACTION_CALL` fallback | Phase 1 |
| Calls | Incoming call card with Answer / Decline (`TelecomManager`) | Phase 1 |
| Calls | In-call pill with timer and End call | Phase 1 |
| Calls | Opaque, correctly placed non-focusable call cards; launcher shortcut / `OPEN_DIALER` / `PLACE_CALL` intents | Phase 1 |
| Calls | Guest Phone.app dialer: working green call key drawn over the broken guest glyph, digits tracked from the guest keypad and placed through `CallBridge` | Phase 1 |
| Calls | Default-dialer `InCallService` (replaces Android's in-call UI during a call) | Phase 2 |
| Calls | Caller ID, call log, favorites | Phase 2 |
| Calls | iOS Phone.app / CommCenter integration (guest daemon, macOS toolchain) | Phase 3 |
| Calls | Audio routing bridge (iOS call audio <-> Android voice call audio) | Phase 3 |
| Status bar | iOS-side status bar override (SpringBoard tweak) | Phase 3 |

## Phase 1 — app-side (builds with the Android SDK on any host)

1. `PanelView`: when the panel is connected and frames are arriving but the guest has not
   written `home-ready` within `NO_SIGNAL_REVEAL_MS` (5 s), fade the splash and show iOS
   live. `BootStats.reveal()` hides the "waiting for Home" help so it cannot cover iOS.
2. `AudioLink`: retry delay capped at 5 s; log the failure once, not every 500 ms.
3. `TelephonyStatus`: one listener per active subscription (up to two), with signal level
   (0-4), service state and data type; Wi-Fi from the default `NetworkCapabilities`;
   `READ_PHONE_STATE` requested at start.
4. `StatusBarOverlay`: real time, one antenna group per SIM, one Wi-Fi icon and an iOS
   battery with the real percentage, painted into the panel canvas (the GPU layer covers
   Java views). The guest's left Wi-Fi and green battery are overwritten with the frame's
   own background colour, and the ink flips black/white with the sampled luminance, so the
   bar looks the same on the dark Home Screen and the light Phone dialer. Frame is 780 px
   wide, icons centre at y=40.
5. `GuestDialBridge`: recognises the guest Phone.app dialer from the keypad glyphs in its
   frame, keeps the digits the user taps on the guest keypad, covers the half-drawn guest
   call key with a real green iOS key and routes that tap through `CallBridge`. Keypad and
   backspace still go to the guest so its own display follows.
6. `CallBridge` + `CallOverlay`: opaque dialer sheet (keys, number, call), incoming card
   (answer / decline), in-call pill (timer, end). `CallBridge` selects the default voice
   SIM's `PhoneAccountHandle` and passes it as `TelecomManager.EXTRA_PHONE_ACCOUNT_HANDLE`
   to the public `placeCall(Uri, Bundle)`, which avoids both the hidden 3-arg overload
   (blocked on Android 15) and the dual-SIM account picker; `ACTION_CALL` is the fallback.
   Permissions are `CALL_PHONE`, `ANSWER_PHONE_CALLS`, `READ_PHONE_STATE`.

## Phase 2 — build pipeline and device tuning

1. Build the full package in a macOS/Linux CI job: `gpu-host`, `reims-graphics.bundle`,
   bundled Turnip/PanVK, `guest-installer` (`idroid-installd`, `idroid-pkgclient`) and
   `guest-audio` (`iDroidAudio.driver`). The Windows APK lacks all four, which costs
   GPU rendering, the `home-ready` signal and the audio device.
2. Expose CPU render scale (1x/2x) in Settings for devices without GPU host.
3. Wire `validate-run.sh` boot timings into the device matrix baseline.

## Phase 3 — guest-side iOS integration (needs the iOS SDK)

1. Guest daemon that publishes Android signal strength, carrier and Wi-Fi to
   CoreTelephony / SpringBoard (status bar + Control Center).
2. Telephony bridge service: Android `InCallService`/Telecom events -> guest
   `callservicesd` / Phone.app, and guest dial -> Android call.
3. Audio path for voice calls (Android voice call audio <-> iOS call audio).

## Status (2026-12-22, Xiaomi 13 Lite, Android 15)

Done and checked on the device:

- Cold start: `am start -W` `TotalTime` 960-1060 ms; iOS home visible at ~40 s
  (frames + 5 s reveal) instead of 127 s waiting for `home-ready`.
- `AudioLink`: one `audio link reconnect` log line per boot (backoff 500 ms -> 5 s).
- Status bar: `status-fixed-crop.png` shows real time (`00:41`), `LTE`, two antenna groups
  for the two active subscriptions, one Wi-Fi icon, and `100%` inside a self-drawn iOS
  battery. The guest's left Wi-Fi and green battery are covered; the percentage no longer
  overlaps the glyph. On the light Phone dialer, `dialer-bridge.png` shows the same bar in
  black ink with no black rectangles behind the digits; `after-fix-screen-dialer.png` is
  the earlier state with the ink bug, kept for comparison.
- Quick actions: `am start -a <app>.GUEST_QUICK_ACTIONS` shows the sheet; its Phone tile
  opens the dialer.
- Dialer: launcher shortcut `phone` (`am start -a <app>.OPEN_DIALER --es number 998...`)
  and `dialer-fixed.png` show an opaque dark keypad sheet at the bottom of the panel with
  the green call button visible; no background icons bleed through and the card is not
  clipped.
- Calls: `am start -a <app>.PLACE_CALL --es number 0611` reaches `CallBridge.dial()` with
  the app's granted `CALL_PHONE` permission. `dumpsys telecom` records outgoing `TC@34`
  (08:17:53) with `requestedAcct: ...TelephonyConnectionService, 1 (Uztelecom)`,
  `SET_CONNECTING`, `SET_DIALING`, `START_CONNECTION (tel:**** via:com.android.phone)`,
  `callTechnologies: [GSM]`, and `mCallState=2` (OFFHOOK) while up; it ended locally after
  ~11 s with `DisconnectCause LOCAL`, so `mCallState` returned to 0. The earlier attempts
  (`TC@32`, `TC@33`) stopped at `SET_SELECT_PHONE_ACCOUNT (needs account selection)` —
  the hidden `placeCall(PhoneAccountHandle, Uri, Bundle)` overload was blocked by Android 15
  and the `ACTION_CALL` fallback opened the dual-SIM picker. Passing the handle in
  `EXTRA_PHONE_ACCOUNT_HANDLE` to the public `placeCall(Uri, Bundle)` fixed it. `CALL_PHONE`,
  `ANSWER_PHONE_CALLS` and `READ_PHONE_STATE` are all granted.
- Frame pacing: `dumpsys display` reports mode 2 at 120 Hz; the app window follows that
  mode while the CPU guest keeps its sustainable 60 Hz beat (`Mode 120 Hz | Req 60 Hz`).
  Guest animation remains CPU-bound; full 120 Hz guest rendering needs the GPU host from
  Phase 2.
- Gates: `scripts/package-apk.sh --release-check` passed (identity `dev.idroid.appdroid`,
  label `AppDroid`); `python scripts/check-translations.py` passed;
  `python -m unittest tests.host.test_cpu_refresh_limit` passed;
  `scripts/test-java-host.sh` has the same 5 Windows-only failures as before (POSIX
  permissions, symlink and path cases).

Not verifiable by ADB on this ROM (MIUI blocks `input tap` without "USB debugging
(Security settings)"): physically pressing the green call button, incoming-call answer
and the in-call pill. The button's `OnClickListener` calls the same `placeCall()` path
that was verified through `PLACE_CALL`, and Telecom records confirm a real outgoing call.
Android's own in-call UI takes over for outgoing calls until the app becomes the default
dialer (`InCallService`, Phase 2).

Guest Phone.app: `dialer-bridge.png` (Xiaomi 13 Lite) shows the green call key drawn over the
broken half-rendered guest glyph, with the two dark slivers either side covered. The key's
`onDown` path calls `bridge.dial(typed)` with the digits tracked from the guest keypad.
`panel.py tap` injects TOUCH packets straight into the guest link, bypassing the Java
`PanelView.send()` hook where `GuestDialBridge.onDown` runs, so automated guest taps cannot
trigger the bridge; a real finger on the Android screen goes through `send()` and does.
The call that `onDown` invokes was verified separately through `PLACE_CALL` (`TC@34`). The
number the guest displays is still its own sandbox state; the bridge keeps its own copy from
the keypad taps.

## Verification

- `scripts/test-java-host.sh` (unit tests for the new pure logic), `scripts/validate-run.sh`
  on the device, `am start -W` cold/warm timings, panel screenshots before/after.
