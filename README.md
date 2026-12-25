# Spatial OS

Native iPhone VR for a two-lens phone headset. Swift, SwiftUI, Metal and CoreMotion, with no third-party packages. Target device: iPhone 14, iOS 17 or later.

## Status

| Milestone | State |
|---|---|
| 1. Stereo renderer, head tracking, recenter, calibration, CI | Written; see the latest Actions run for build and test results. Not yet tried on a phone |
| 2. Rear-camera hands, gestures, gaze fallback, controller | Written; needs testing on a phone |
| 3. Game lifecycle, VR menu, physics, scoring, sound | Written |
| 4. First games | Tennis, cricket batting, basketball and boxing written, plus Reflex Trainer. Needs testing on a phone |
| 5-8. More games, environments, browser, cinema, release | Planned |

## Building

Xcode doesn't run on Windows, so GitHub Actions builds every push to `main`. Artifacts:

- `simulator-build`: simulator app, test logs, and real rendered frames in `screenshots/`.
- `device-unsigned`: compiled for iPhone but unsigned. **It won't install until it is signed.**
- `device-signed`: an installable IPA, built only when all five signing secrets are set.

Signing secrets: `APPLE_CERTIFICATE_BASE64`, `APPLE_CERTIFICATE_PASSWORD`, `APPLE_PROVISIONING_PROFILE_BASE64`, `APPLE_TEAM_ID`, `APPLE_BUNDLE_IDENTIFIER`. These need a paid Apple Developer membership, and the phone must be registered in the profile.

With a free Apple account you can re-sign the unsigned IPA from Windows using a sideloading tool, which is third-party software that asks for your Apple login. Apps signed this way stop opening after 7 days and must be signed again.

## Download

The newest build that passed its tests: [SpatialOS-UNSIGNED.ipa](https://github.com/jarvisx777-crypto/spatialOS/releases/download/latest/SpatialOS-UNSIGNED.ipa). Sign it before installing.

## Look

Photographed 360° surroundings with image-based lighting, contact shadows and smooth original models. Photos are still images with no depth, so only the court, players and equipment have 3D parallax. See `ASSETS.md`.

## In the headset

- Point with your index finger and pinch to select. Without hands, look at a button for 1.2 seconds.
- Hold an open palm to pause, a fist to go back.
- A Bluetooth gamepad also works: A selects, B goes back, Menu pauses.
- Tap the screen, or look down at the ring around your feet for 1.5 seconds, to recenter.
- The exit button is at the bottom, between the lenses.
- Tracking is rotation only (3DoF). Leaning and walking are not detected.

New Swift, Metal or asset files placed under `SpatialOS/` join the build automatically.
