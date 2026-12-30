# Progress

Last updated 2026-12-30.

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
| Trigger on touch-down, weapon character | Yes | Yes, Xcode 26.6 | Short tap and held fire passed in the Simulator | Required |
| Coins, attachments, paint | Yes | Yes, Xcode 26.6 | Rules passed on Linux, buying and storage in the Simulator | Required |
| Skills | Yes | Yes, Xcode 26.6 | Rules passed on Linux. Not used in a UI test | Required |
| Solo raids, nine enemies, two bosses | Yes | Yes, Xcode 26.6 | Full raids with a simulated player on Linux, screens and models in the Simulator | Required |
| Duels, throwables, timed reload | Yes | Yes, Xcode 26.6 | Rules passed on Linux, a duel in the Simulator | Required |
| Sights and scopes | Yes | Yes, Xcode 26.6 | Aiming geometry passed on Linux, picture seen in the Simulator | Required |
| Up and down in threat and damage arrows | Yes | Yes, Xcode 26.6 | Angles passed on Linux, arrows seen in the Simulator | Required |
| Room scan with and without LiDAR | Yes | Yes, Xcode 26.6 | Floor plan, rooms, doors and cover from synthetic data on Linux | Required |
| Saved rooms, finding them again | Yes | Yes, Xcode 26.6 | No | Required |
| Occlusion by real walls and furniture | Yes | Yes, Xcode 26.6 | No | Required |
| Zombie Apocalypse | Yes | Yes, Xcode 26.6 | Rules passed on Linux. Scan, waves, boss and results passed in the Simulator | Required |
| Tactical Mission, eight kinds | Yes | Yes, Xcode 26.6 | All kinds planned and played by a simulated player on Linux. Two kinds started, mapped and ended in the Simulator | Required |
| Co-op for two to four, down and revive | Yes | Yes, Xcode 26.6 | Rules and messages passed on Linux, a run with a bot in the Simulator | Required |
| Radar, large map, marks, fog | Yes | Yes, Xcode 26.6 | Rules passed on Linux, seen in the Simulator | Required |
| Safety warnings | Yes | Yes, Xcode 26.6 | Rules passed on Linux | Required |
| 3D lobby | Yes | Yes, Xcode 26.6 | Seen in the Simulator | Required |
| Camera, Vision and depth pipeline | Yes | Yes, Xcode 26.6 | No | Required |
| 3D weapons, effects, training scene | Yes | Yes, Xcode 26.6 | Passed in the Simulator | Required |
| Linking phones once for several matches | Yes | Yes, Xcode 26.6 | Room and matching logic passed on Linux | Required |
| Wi-Fi transport and Bonjour | Yes | Yes, Xcode 26.6 | No | Required |
| Weapon choice between lives, awards, career | Yes | Yes, Xcode 26.6 | Rules passed on Linux, storage and screens in the Simulator | Required |
| All screens and HUD | Yes | Yes, Xcode 26.6 | Main paths passed in the Simulator | Required |
| CI workflow and unsigned IPA | Yes | n/a | Passed | Required |
| Signed IPA workflow | Yes | n/a | Lint passed, never run | Required |

## What actually ran

[CI run 52168043937](https://github.com/kashing2/Probability/actions/runs/52168043937), commit b8b381a,
version 0.3.0: trigger on touch-down, coins, attachments, skills and solo raids.

- Game logic on Linux: 161 tests, 0 failures.
- Release build for iPhone and iPad, unsigned: succeeded. An unsigned IPA was produced.
- iPhone 17 Pro Max, iPad Pro 13-inch, iPad mini and iPhone SE Simulators, each: 12 app tests and 7 UI tests passed.
- Open: on commit 6a7ed06 the iPhone SE Simulator stood still for 60 seconds after leaving CAREER, and the
  next test could not close the app. It did not happen again on 14f4b5f, in one run. The cause is not proven.
- On commit e1088ea the app was aborted once at launch in the iPad mini Simulator, while the main thread
  waited for the audio service. Audio now has its own queue. It has not happened since, in one run.

The Simulator uses a synthetic room and players. It says nothing about the real camera, body
detection, linking phones, phone-to-phone networking, how the sounds feel, frame rate or heat.
Nothing in this version has been tried on a real device yet.

## Next

- Reported from a phone: the weapon fires on release instead of on touch. The trigger was replaced with a direct
  touch view. Only a phone can confirm the fix.

Sign and install the IPA, then work through [DEVICE_TEST_CHECKLIST.md](DEVICE_TEST_CHECKLIST.md).
