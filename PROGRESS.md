# Progress

Last updated 2026-12-27.

| Status | Meaning |
|---|---|
| IMPLEMENTED | The code is written |
| COMPILED | Built by the real toolchain |
| AUTOMATED TEST PASSED | Covered by a test that ran and passed |
| REAL DEVICE TEST REQUIRED | Only a phone can prove it |
| BLOCKED | Waiting for something outside the code |

## Milestones

| Part | Implemented | Compiled | Automated test | Real device |
|---|---|---|---|---|
| Game rules, weapons, all modes | Yes | Yes, Linux | Passed | Not needed |
| Protocol, lobby, reconnecting, clock sync | Yes | Yes, Linux | Passed, in-process | Required |
| Tracking, identity, hit regions | Yes | Yes, Linux | Passed, synthetic data | Required |
| Animation, sound synthesis, settings | Yes | Yes, Linux | Passed | Required |
| Camera, Vision and depth pipeline | Yes | Yes, Xcode 26.6 | No | Required |
| 3D weapons, effects, training scene | Yes | Yes, Xcode 26.6 | Passed in the Simulator | Required |
| Linking phones (shared AR space) | Yes | Pending | Matching logic passed on Linux | Required |
| Wi-Fi transport and Bonjour | Yes | Yes, Xcode 26.6 | No | Required |
| All screens and HUD | Yes | Yes, Xcode 26.6 | Main paths passed in the Simulator | Required |
| CI workflow and unsigned IPA | Yes | n/a | Passed | Required |
| Signed IPA workflow | Yes | n/a | Lint passed, never run | Required |

## What actually ran

Player identification changed after this run from printed cards to shared phone positions. The results
below are for the version before that change.

[CI run 52051025647](https://github.com/kashing2/Probability/actions/runs/52051025647), commit 911ca94:

- Game logic on Linux: 77 tests, 0 failures.
- Release build for iPhone, unsigned: succeeded. An unsigned IPA was produced.
- App tests in the iOS Simulator: 6 passed.
- UI tests in the iOS Simulator: 3 passed (menu screens, training, a bot match from lobby to results).

The Simulator uses a synthetic room and players. It says nothing about the real camera, linking
phones, phone-to-phone networking, frame rate or heat.

## Next

Sign and install the IPA, then work through [DEVICE_TEST_CHECKLIST.md](DEVICE_TEST_CHECKLIST.md).
