# Architecture

## Two layers

- `Packages/StrikeCore`: all rules, networking protocol, tracking logic, animation curves and sound
  synthesis. Foundation only, Swift 6 mode, tested on Linux. Time is always passed in, never read.
- `StrikeAR`: the iOS app. ARKit, RealityKit, Vision, Network and SwiftUI. It feeds data into
  StrikeCore and draws the result.

New logic belongs in StrikeCore whenever it does not need an Apple framework.

## From camera to hit

1. `CameraFeed` receives ARKit frames on its own queue. ARKit is the only camera client.
2. `VisionPipeline` runs body-pose and QR detection. One frame is held at a time; frames that arrive
   during inference are dropped, so nothing queues up.
3. `PlayerTracker` matches bodies between frames and links cards to bodies.
4. `HitResolver` checks what is under the reticle at the moment of the shot.
5. The shooter sends a claim. `MatchEngine` on the host accepts or rejects it, and everyone sees the
   host's answer.

**Tracking space.** Points have their origin at the top left and both axes divided by the image
height. `CoordinateMapper` is the only place that converts between sensor, Vision, tracking and
screen coordinates.

**Clock.** `GameClock` uses the same time base as `ARFrame.timestamp`. `ClockSync` estimates the
offset to the host.

## Identity

A person becomes a target only after their card has been read several times on the same tracked body.
Confidence then decays with a 2.5 s half-life until the card is seen again. When two bodies overlap,
both lose their identity until their cards are read again. Clothing colour can only take an identity
away, never grant one. No face landmarks are read.

Card text: `SAR1`, a 5-character set, the player digit, `F` or `B`, and a check character. Cards from
another set are ignored.

## Networking

- The host runs `HostCoordinator`, which owns the lobby and the `MatchEngine`. Its own player goes
  through the same `ClientSession` as guests, over an in-process loopback. Bots do too.
- Bonjour finds rooms. Connections use TCP with TLS and a key derived from the room code
  (PBKDF2, 120,000 rounds).
- Frames are a 4-byte length, a protocol version byte and JSON.
- Snapshots are the source of truth. Events only make changes feel immediate.
- A lost player keeps their place for 30 s and rejoins with a token.

## Trust model

The host checks weapon, fire rate, ammunition, timing, protection, team and duplicate shots. It
cannot check what a guest's camera saw: camera images never leave the phone. A modified app could
therefore claim false hits. This is acceptable for a private game among friends, not for strangers.

The room code has 6 characters. It keeps neighbours out, but someone who records the traffic could
guess it offline. Only nicknames, scores and shots are sent.

## Privacy

Frames are processed in memory and dropped. Only a 16-bin torso colour histogram and joint positions
are kept, for under a second after a person leaves view. Nothing is saved or sent.

## Simulation

The iOS Simulator has no camera, so `GameScene` builds a synthetic room there. Bot matches use
`SimulatedWorld` for people and cards, on a phone too. Both show the SIMULATION badge. Bot matches do
not count towards the career record.

## Performance

`PerformanceProfile` sets render scale, vision rate, particle count and depth from the chosen quality
and the phone's thermal state. Effects are pooled. All numbers in it are starting values that have
not been measured on a phone.
