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
| Animation, sound cues, settings | Yes | Yes, Linux | Passed | Required |
| Skeleton overlay | Yes | Yes, Xcode 26.6 | Smoothing passed on Linux, drawing seen in the Simulator | Required |
| Damage direction | Yes | Yes, Xcode 26.6 | Angles passed on Linux, arrow seen in the Simulator | Required |
| Recorded gunfire | Yes | Yes, Xcode 26.6 | Files bundled and readable | Required |
| Camera, Vision and depth pipeline | Yes | Yes, Xcode 26.6 | No | Required |
| 3D weapons, effects, training scene | Yes | Yes, Xcode 26.6 | Passed in the Simulator | Required |
| Linking phones once for several matches | Yes | Yes, Xcode 26.6 | Room and matching logic passed on Linux | Required |
| Wi-Fi transport and Bonjour | Yes | Yes, Xcode 26.6 | No | Required |
| All screens and HUD | Yes | Yes, Xcode 26.6 | Main paths passed in the Simulator | Required |
| CI workflow and unsigned IPA | Yes | n/a | Passed | Required |
| Signed IPA workflow | Yes | n/a | Lint passed, never run | Required |

## What actually ran

[CI run 52091772797](https://github.com/kashing2/Probability/actions/runs/52091772797), commit df2cf9b,
the version with the skeleton overlay, kept phone links, damage direction and recorded gunfire. Jobs
that GitHub had no Mac for were rerun; no test failed.

- Game logic on Linux: 98 tests, 0 failures.
- Release build for iPhone and iPad, unsigned: succeeded. An unsigned IPA was produced.
- iPhone 17 Pro Max, iPad Pro 13-inch, iPad mini and iPhone SE Simulators, each: 6 app tests and
  4 UI tests passed, including a bot match followed by a rematch.
- Screenshots from all four were looked at: every screen fills the display. Four seconds after the
  skeletons are switched on, the bones sit on the simulated figures and have moved with them.
- Open: in the screenshot taken the moment they are switched on, bones and figures were apart on two
  of the four Simulators (iPhone 17 Pro Max, iPad Pro). The cause is not proven.

The Simulator uses a synthetic room and players. It says nothing about the real camera, body
detection, linking phones, phone-to-phone networking, how the sounds feel, frame rate or heat.
Nothing in this version has been tried on a real device yet.

## Next

Sign and install the IPA, then work through [DEVICE_TEST_CHECKLIST.md](DEVICE_TEST_CHECKLIST.md).
