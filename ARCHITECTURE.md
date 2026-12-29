# Architecture

## Two layers

- `Packages/StrikeCore`: all rules, networking protocol, tracking logic, animation curves and the
  synthesized sounds. Foundation only, Swift 6 mode, tested on Linux. Time is always passed in, never read.
- `StrikeAR`: the iOS app. ARKit, RealityKit, Vision, Network and SwiftUI. It feeds data into
  StrikeCore and draws the result.

New logic belongs in StrikeCore whenever it does not need an Apple framework.

## From camera to hit

1. `CameraFeed` receives ARKit frames on its own queue. ARKit is the only camera client.
2. `VisionPipeline` runs body-pose detection. One frame is held at a time; frames that arrive
   during inference are dropped, so nothing queues up.
3. `PlayerTracker` matches bodies between frames and links players' phones to bodies.
4. `ShotQueue` compares the reticle with the picture that was on screen when the trigger was pulled, and
   `HitResolver` decides what it hit. See "Timing of a shot".
5. The shooter sends a claim. `MatchEngine` on the host accepts or rejects it, and everyone sees the
   host's answer.

**Timing of a shot.** Body detection finishes some time after the picture was taken. Comparing the
reticle with the newest result would compare it with where people used to be. A shot therefore keeps the
capture time of its own picture. If it does not hit at once, it waits up to 0.25 s for the results on
either side of that time, and the body is interpolated between them. Reloads queue behind waiting shots,
because the host checks ammunition in time order.

**What counts.** Hit regions follow the joints, so 12% of the torso length around them counts too
(35% for the shotgun). The head never does, at any tolerance. A body that detection lost can be hit for
another 0.2 s. When two bodies are under the reticle, the one clearly in front is the target; if that is
an unknown person, the shot is refused. Nothing moves the aim or fires by itself.

**Tracking space.** Points have their origin at the top left and both axes divided by the image
height. `CoordinateMapper` is the only place that converts between sensor, Vision, tracking and
screen coordinates.

**Clock.** `GameClock` uses the same time base as `ARFrame.timestamp`. `ClockSync` estimates the
offset to the host.

## Identity

A room shares one collaborative ARKit session. Once two phones have seen the same area, ARKit reports
where the other phone is (`ARParticipantAnchor`). Every player announces their AR session identifier,
so a position belongs to a player.

`PhoneLocator` projects those positions into the picture. `PlayerTracker` gives a body a name when a
phone is within reach of its hands or chest, at the right distance, and no other body fits nearly as
well. This must hold for three analysed frames. Confidence halves every 4 s without a position, and
faster when the phone is seen to be elsewhere. When two bodies of similar size overlap, both lose their
name until their phones tell them apart. A position that has not changed for 2 s counts as lost. Clothing colour
can only take an identity away, never grant one. No face landmarks are read.

`HiddenTorso` fills in a torso that is covered by the device or folded up by sitting. It needs a visible
arm or shoulder next to the device, or a depth reading of the device itself, so nobody is hit through a
wall.

A match starts in the `linking` phase. The countdown begins when every phone can locate every other
one, or when the host starts anyway.

The session outlives single matches. `AppModel.scene(for:)` keeps the camera view, and the host keeps every
player's session identifier. `LobbyState.spaceGeneration` grows when a player without the current map
starts, or when the host taps SCAN AGAIN. Every phone then starts a new session, and data from the old one
is dropped.

`DamageDirections` uses the same positions to point at an attacker outside the picture. `SkeletonSmoother`
turns the poses into fluid motion for the skeleton overlay. Neither has any influence on hits.

## Weapons, attachments and skills

`WeaponDefinition.fitted(with:)` applies attachments to a weapon. The phone and the host both work from the
fitted definition, so damage, fire rate and ammunition are checked with the same numbers. A loadout carries both
weapons, their parts and the skill. The host does not check that a part was bought: progress never leaves the phone.

The host runs the skills. It charges them, applies shield and healing, and sends the result in the snapshot.

The trigger is a plain UIKit view (`PressArea`), because SwiftUI gestures may report a short tap only after
the finger lifts.

`PlayerProgress` holds coins, purchases and raid records. It is stored as JSON in the player's profile.

## Duels

`MatchEngine` runs the rounds: `.shopping`, `.countdown`, `.active`, `.roundOver`, and again. `DuelRule` holds the prices and
payouts. The phones send `.buy`; the host checks the money and answers with the snapshot.

## Throwables

A throw is described once, in the thrower's coordinates: start, velocity, floor height and the positions of all phones that
the thrower can locate. `GadgetFlight` computes the same path from it on every phone. Each phone has its own coordinates, so
`SharedFrame` lines them up using two points both phones know: the thrower and the receiver. Gravity gives the vertical
axis, the line between the two gives the direction.

The thrower's phone measures how far each player is from the blast and reports it. The host checks the throw,
the fuse and the distance, and applies the damage. Smoke and flashes only change what is shown: smoke hides names, radar
marks and skeletons of the players behind it, and does not stop shots.

`GadgetStage` draws all of it. The floor comes from ARKit's plane detection, now in matches too.

## Timed reload

`WeaponStateMachine` decides if the second press was inside the window. The host accepts the early magazine only if the
reload it knows of has run long enough.

## Solo raids

`RaidSession` in StrikeCore contains all rules: waves, movement, attacks, shots, upgrades and score. It runs on its
own clock, which stands still while nobody calls `update`, so pausing needs no extra code. It reports what
happened as `RaidEvent`s.

`RaidController` turns events into sound, touch and HUD. `RaidStage` and `MonsterEntity` draw them. Enemies
have no animation files: their named parts are moved in code. `GameScene` looks for the floor with ARKit's
plane detection, and assumes 1.4 m below the camera until it has found it.

Nobody else takes part, so nothing is sent and body detection is off.

## Scanning a room

`CameraTracking` passes ARKit's mesh and plane anchors to `SpaceScanner`. It sorts them into `SpaceSurvey` on its own queue
and rebuilds a `SpaceMap` at most every 1.4 s: a grid of 10 cm cells, each unknown, floor, wall, low or high furniture, door or
window. `SpaceLayout` finds rooms, entries and cover in it. Everything else works on this grid: walking paths, sight
lines, sound behind walls, the radar and the safety warning. No picture is kept.

`GameScene.SpaceDetail` picks the way to scan. Phones with LiDAR use ARKit's classified mesh and its occlusion. Others
use planes, and `GameScene.occlude` places invisible boxes where the map has walls and furniture.

`SpaceStore` keeps up to four rooms: the grid, the marks and ARKit's world map, on the phone only and not in backups.

## Survival, missions and co-op

`OperationSession` is the counterpart of `RaidSession` for the scanned room and runs waves, incidents and objectives.
`MissionPlan` turns a layout and a seed into a mission and only uses places that can be reached on foot. `FoeBrain.swift` holds
the decisions of the infected and of the soldiers: patrol, suspicion, search, cover, flanking.

`HumanoidAnimator` computes every pose from the state of a foe: gait, aim, hits, falls. There are no animation files.
`HumanoidEntity` applies it to the skeleton of a model.

In co-op the host runs the session. Guests send `OperatorInput` (pose, shots, held buttons) and receive `OperationUpdate`
13 times a second; `OperationMirror` moves everything on between two updates. All positions are in the host's
coordinates. `SpaceFrame` converts them: each phone knows where ARKit sees the host's phone, and the host says where it
is. Both together give the turn and the offset. Until that is known, a guest cannot shoot or be hurt.

## Radar

`Radar` in StrikeCore decides who may be seen in which mode, `RadarUnit` turns it into a picture and `RadarView` draws it. The
map picture has one pixel per cell, so distances on the radar are real distances.

## Lobby

`LobbyStage` shows the squad in `Hangar`. The hangar is a mesh with light and reflections baked into four pictures, so it
needs four unlit draw calls. The operator is lit in real time with lamps in the same places.

## Networking

- The host runs `HostCoordinator`, which owns the lobby and the `MatchEngine`. Its own player goes
  through the same `ClientSession` as guests, over an in-process loopback. Bots do too.
- Bonjour finds rooms. Connections use TCP with TLS and a key derived from the room code
  (PBKDF2, 120,000 rounds).
- Frames are a 4-byte length, a protocol version byte, a kind byte and JSON or a map chunk.
- Map updates travel in 16 KB chunks, one at a time, so shots slip in between. The host passes them on
  to the other players. Optional updates are skipped on a busy connection.
- Snapshots are the source of truth. Events only make changes feel immediate.
- A new loadout chosen during a match is used from the next respawn on. In a gun game the host hands out
  the weapons through the snapshot.
- A lost player keeps their place for 30 s and rejoins with a token.

## Trust model

The host checks weapon, fire rate, ammunition, timing, protection, team, duplicate shots, purchases and throws. It
cannot check what a guest's camera saw: camera images never leave the phone. A modified app could
therefore claim false hits. This is acceptable for a private game among friends, not for strangers.

The room code has 6 characters. It keeps neighbours out, but someone who records the traffic could
guess it offline. Nicknames, scores, shots, phone positions and ARKit map data are sent.

## Privacy

Frames are processed in memory and dropped. Only a 16-bin torso colour histogram and joint positions
are kept, for under a second after a person leaves view. None of this is saved or sent.

While a room is open, ARKit's map data goes to the other players over the encrypted local connection. It
describes visual features of the room and contains no pictures. It is saved only when the player taps SAVE ROOM, on
that phone. In co-op the host also sends the grid of the scanned room.

## Simulation

The iOS Simulator has no camera, so `GameScene` builds a synthetic room there. Bot matches use
`SimulatedWorld` for people and their phones, on a phone too. Both show the SIMULATION badge. Bot matches do
not count towards the career record.

## Screen sizes

Screens are drawn for a large iPhone. `ui(_:)` multiplies every length and font by the scale that
`ScreenLayout` derives from the screen: 0.85 to 1 on iPhones, about 1.2 to 1.6 on iPads. iPads also
get their own button positions, unless the player has edited them. CI runs the UI tests on two iPhones
and two iPads and prints their screenshots in the log.

## Performance

`PerformanceProfile` sets render scale, vision rate, particle count and depth from the chosen quality
and the phone's thermal state. Effects are pooled. All numbers in it are starting values that have
not been measured on a phone.
