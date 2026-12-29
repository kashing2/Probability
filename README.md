# STRIKE AR

A native iOS augmented-reality shooting game for a small group of friends in the same room. Each
player looks through their iPhone, aims at the others and fires virtual weapons. The phones
share their positions in the room, so the game knows who is who. Nothing needs to be printed or worn. There is no server, account, advertising or analytics.

**Status:** the app compiles with Xcode 26.6 and passes its tests in the Simulator. A first match
between an iPhone and an iPad worked, but accuracy and performance have not been measured. See [PROGRESS.md](PROGRESS.md).

## What you need

- iPhone or iPad with iOS 18 or later that supports ARKit. LiDAR is optional. With it, rooms scan
  faster and in full, and real furniture hides virtual enemies more precisely.
- For multiplayer: 2 to 6 devices on one Wi-Fi network, all on the same iOS version. Up to 4 works best.
- To build: a Mac with Xcode 26, or GitHub Actions. An Apple ID is needed to install on a phone.

## Start here

| I want to | Read |
|---|---|
| Build or run the app | [Documentation/BUILD.md](Documentation/BUILD.md) |
| Install it on an iPhone | [Documentation/SIGNING.md](Documentation/SIGNING.md) |
| Run the tests | [Documentation/TESTING.md](Documentation/TESTING.md) |
| Check it on real phones | [DEVICE_TEST_CHECKLIST.md](DEVICE_TEST_CHECKLIST.md) |
| Understand the code | [ARCHITECTURE.md](ARCHITECTURE.md) |
| See what is missing | [KNOWN_ISSUES.md](KNOWN_ISSUES.md), [ROADMAP.md](ROADMAP.md) |

## How a match works

1. One player taps CREATE ROOM. The others tap JOIN ROOM and type the room code or scan the invite.
2. The host picks the mode and starts: Duel, Free For All, Team Deathmatch, Gun Game,
   Last Player Standing or Co-op. Except in a duel and a gun game, everyone picks two of ten weapons in the lobby.
3. Everyone stands side by side and points their phone at the same spot until all names turn green.
   A rematch keeps this link; it is only needed again when someone new joins or the host taps SCAN AGAIN.

The reticle turns red when a confirmed player is under it. After being eliminated, you can choose other
weapons for the next life. Finished matches give experience and awards, kept on your phone under CAREER.
Everyone needs the same version of the app.

You also choose one skill before the match. It charges by itself and by hitting, and never aims or fires for you.

The skeleton button at the top right draws the bones of everyone in view, live.

Only the torso, arms and legs can be hit. Heads are never a target, and people without a linked
phone can never be hit.

## Duel

Short rounds without respawns. Everyone starts with a P12 and a little cash. Hits, eliminations and rounds bring more,
also lost ones. Between rounds there is a shop for weapons, armour, throwables and a skill. Survivors keep
their gear. The first to win the chosen number of rounds wins the match. Two players are ideal, more are possible.

## Throwables and the timed reload

Everyone carries one frag, one smoke or two flashes. Hold the button to see where it lands, let go to throw. The host can
switch throwables off.

Press RELOAD once to reload. Press it again while the marker is in the green part and the weapon is ready at once. Outside
the green part it jams for a moment. This works in every mode, raids and training included.

## Solo raids

SOLO RAID needs one phone and no other players. Machines and creatures come out of rifts in your room, in
seven waves with a boss at the end, or without end. You pick an upgrade after each wave. Turning and a single
step to the side are enough to dodge.

## Zombie Apocalypse and Tactical Mission

Both are played in your own rooms, alone or with up to four people (CO-OP in the lobby). You scan first: walk
through the room, point at floor, walls and furniture, and mark doors and windows. Nothing is typed in. A scan can be
saved on the phone and found again later. If scanning is not possible, OPEN FIELD gives you eight empty metres.

- **Zombie Apocalypse:** endless waves. The infected break in through your doors and windows and walk around your
  furniture. Every fifth wave brings a boss. Supplies appear in the rooms, and things go wrong: blackouts, hordes, airdrops.
- **Tactical Mission:** eight kinds, from hostage rescue to a silent entry, planned anew for your rooms every time.
  Guards patrol, hear shots, search, take cover and flank.

Someone who goes down can be helped up by a teammate. Alone, you get up by yourself once.

## Radar

A radar turns with you in every mode. Tap it for the large map, tap the map to leave a mark for the team. In Zombie
Apocalypse it is a motion tracker that beeps faster the closer they are; in missions it is a map with fog where nobody has
looked yet; between players it shows opponents only for a moment after they fire.

## Aiming

AIM raises the weapon to its own sights. With a scope, only the picture inside the glass is magnified.

## Coins

Every match and raid pays coins. They buy attachments, each with an advantage and a drawback, and paint, which only
changes the look. All weapons and skills are free from the start. Coins cannot be bought.

## Playing safely

Play in a private, enclosed, well-lit space without stairs, traffic or trip hazards. Do not run while
looking at the screen. The game warns when a wall or furniture it knows is close and when you move too fast. It does not
know glass, stairs or anything it has not scanned. Everyone being aimed at must have agreed to play.
