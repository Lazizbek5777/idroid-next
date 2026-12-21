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
| Status bar | Signal bars (0-4) from Android Telephony, dual-SIM default data subscription | Phase 1 |
| Status bar | Wi-Fi indicator from Android connectivity | Phase 1 |
| Status bar | Carrier name and data type (LTE/5G) in Control Center / lock screen | Phase 2 |
| Calls | Outgoing call from an in-app iOS-style dialer (Android `ACTION_CALL`) | Phase 1 |
| Calls | Incoming call card with Answer / Decline (`TelecomManager`) | Phase 1 |
| Calls | In-call pill with timer and End call | Phase 1 |
| Calls | Launcher shortcut / `OPEN_DIALER` intent (optional `number` extra) opens the dialer | Phase 1 |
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
3. `TelephonyStatus`: default-data subscription signal level (0-4), service state, Wi-Fi
   state; `READ_PHONE_STATE` requested at start.
4. `StatusBarOverlay`: iOS-style signal bars and Wi-Fi icon drawn left of the battery in
   the panel's status bar, scaled with the panel (frame 780 px wide: battery starts at
   x=660, icons centred at y=40).
5. `CallBridge` + `CallOverlay`: dialer sheet (keys, number, call), incoming call card
   (answer / decline), in-call pill (timer, end). Uses `TelecomManager` and
   `ACTION_CALL` with `CALL_PHONE`, `ANSWER_PHONE_CALLS`, `READ_PHONE_STATE`.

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

## Status (2026-12-21, Xiaomi 13 Lite, Android 15)

Done and checked on the device:

- Cold start: `am start -W` `TotalTime` 960-1060 ms; iOS home visible at ~40 s
  (frames + 5 s reveal) instead of 127 s waiting for `home-ready`.
- `AudioLink`: one `audio link reconnect` log line per boot (backoff 500 ms -> 5 s).
- Status bar: signal bars painted inside `PanelView` (the GPU layer covers Java views);
  on the home screen 4 bars, 3 filled for the default data SIM, left of the battery.
  Wi-Fi arcs appear only while Wi-Fi carries the default network.
- Quick actions: `am start -a <app>.GUEST_QUICK_ACTIONS` shows the sheet; its Phone tile
  opens the dialer.
- Dialer: launcher shortcut `phone` (`am start -a <app>.OPEN_DIALER --es number 998...`)
  shows the iOS-style dark keypad sheet over the panel with the number typed in.
- `scripts/test-java-host.sh`: `BootWaitTest` passes; same 5 Windows-only failures as
  before. `python scripts/check-translations.py` exits 0.

Not verifiable over ADB on this ROM (MIUI blocks `input tap` without "USB debugging
(Security settings)"): pressing keys/call in the dialer, a real outgoing call, an incoming
call and the in-call pill. Android's own in-call UI takes over for outgoing calls until
the app becomes the default dialer (`InCallService`, Phase 2).

## Verification

- `scripts/test-java-host.sh` (unit tests for the new pure logic), `scripts/validate-run.sh`
  on the device, `am start -W` cold/warm timings, panel screenshots before/after.
