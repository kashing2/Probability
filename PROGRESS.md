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
| Camera, Vision and depth pipeline | Yes | No, BLOCKED | No | Required |
| 3D weapons, effects, training scene | Yes | No, BLOCKED | Written, not run | Required |
| Wi-Fi transport and Bonjour | Yes | No, BLOCKED | No | Required |
| All screens and HUD | Yes | No, BLOCKED | Written, not run | Required |
| CI workflow | Yes | n/a | Lint passed, never started | n/a |
| Signed IPA workflow | Yes | n/a | Lint passed, never run | Required |

## What actually ran

- `Scripts/test-core.sh` with Swift 6.3.3 on Linux: 77 tests, 0 failures.
- XcodeGen 2.46.0, built on Linux, generates the project from `project.yml` without errors.
- `actionlint` on both workflows: no findings.
- The app sources type-check on Linux against hand-written stand-ins for Apple's frameworks. This
  found and fixed three real errors, but it is **not** a build: wrong assumptions about Apple's APIs
  stay hidden.

## Blocked

GitHub did not start either CI run: "recent account payments have failed or your spending limit needs
to be increased". Until the account owner fixes that, the app cannot be compiled.
