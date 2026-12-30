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

[CI run 52769883434](https://github.com/kashing2/Probability/actions/runs/52769883434), commit 5a36230,
version 0.5.1: a game no longer waits for a model without end, and weapons are not read twice. This is the
newest package.

- Game logic on Linux: 253 tests, 0 failures.
- Release build for iPhone and iPad, unsigned: succeeded. An unsigned IPA was produced.
- iPhone 17 Pro Max, iPad Pro 13-inch, iPad mini and iPhone SE Simulators, each: 18 app tests and 15 UI tests
  passed, all at the first attempt. Several jobs had to be asked for again because no Mac was free.
- In UI tests an idle player in a raid, in Zombie Apocalypse or on a mission cannot fall below 1 health.
  Normal games are not changed.

Two earlier runs of 0.5.1 had UI failures in the first minutes on the iPad Pro and iPhone SE Simulators, once with
the iPad home screen in front instead of the app. The tests now wait up to four minutes after the Simulator starts.
The Mac's load average was measured in that time and reached between 274 and 702. That points to an overloaded Mac,
but the earlier runs kept no load or crash records, so a crash there is not ruled out. The cause of the endless
PREPARING screen, seen once on the iPad mini Simulator, is not proven either.

[CI run 52662386023](https://github.com/kashing2/Probability/actions/runs/52662386023), commit 0bd6a5f,
version 0.5.0: real sights, 3D lobby, room scan, Zombie Apocalypse, Tactical Mission, co-op, radar.

- Game logic on Linux: 251 tests, 0 failures.
- Release build for iPhone and iPad, unsigned: succeeded. An unsigned IPA was produced.
- iPhone 17 Pro Max, iPad Pro 13-inch, iPad mini and iPhone SE Simulators, each: 16 app tests and 15 UI tests
  passed, all at the first attempt.
- The jobs needed a second attempt because no Mac was free for one of them. No test was changed for that.

[CI run 52680040437](https://github.com/kashing2/Probability/actions/runs/52680040437), commit 73098a6: new
footwear, more distance to the infected, a clearer map.

- Game logic, release build and unsigned IPA: succeeded.
- iPhone 17 Pro Max and iPhone SE Simulators: 16 app tests and 15 UI tests passed at the first attempt.
- iPad mini Simulator: 2 of 15 UI tests timed out on a very slow Mac (opening the app took 92 seconds, and the
  first co-op scene did not open for 100 seconds). All 15 passed in the second attempt.
- iPad Pro 13-inch Simulator: no attempt was fully green. The first had no free Mac. The next passed 14 of 15, the
  last 13 of 15. The failures were different tests each time, so every test passed in at least one of the two.
  Twice the Simulator could not end the app process right after a duel with smoke or flash; the app was still
  drawing until then, and the cause is not proven. Once a touch on SETTINGS was lost while the lobby was loading
  again after training. The test now waits for the lobby there, as it already did at the first start.

Known about the test runs:

- A full UI run repeats a failed test once and reports it as a warning. Before that, two of four Simulators
  failed on commit 88e9334: lost touches while the lobby was loading and screenshots that timed out.
- On an earlier commit the app once had no process ID right after launch on the iPhone 17 Pro Max Simulator.
  It did not happen again. The cause is not proven.

The Simulator uses a synthetic room and players. It says nothing about the real camera, room scanning, occlusion,
linking phones, phone-to-phone networking, how the sounds feel, frame rate or heat.
The player reported version 0.4.0 working on a real phone. Nothing new in 0.5.0 or 0.5.1 has been tried on a real device yet.

## Next

Sign and install the IPA, then work through [DEVICE_TEST_CHECKLIST.md](DEVICE_TEST_CHECKLIST.md).
