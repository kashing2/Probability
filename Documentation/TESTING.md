# Testing

| Level | Command | Covers | Does not cover |
|---|---|---|---|
| Game logic | `Scripts/test-core.sh` (Linux or Mac) | Rules, weapons, attachments, skills, coins, raids with a simulated player, hit regions, tracking, identity, protocol, reconnecting, bots playing a full match | Anything from Apple's frameworks |
| App tests | `Scripts/build-simulator.sh` (Mac) | 3D models of weapons and enemies, pictures and sounds load, invite code decodes, storage | Real camera |
| UI tests | same command | Trigger, training, a bot match from lobby to results, a raid with upgrades, both bosses, armory purchases, menu screens, screenshots | Real camera, real networking |
| Real phones | [DEVICE_TEST_CHECKLIST.md](../DEVICE_TEST_CHECKLIST.md) | Everything else | |

The UI tests start the app with `-uiTest`: storage in memory, onboarding and safety prompt already
accepted, 2,000 coins in hand, and a SKIP button in raids. `-bossWave` starts a raid at its boss.

A test in the Simulator never proves that people are recognised by a real camera or that phones find each other.

## Trying a match alone

In a Debug build, tap the version on the main menu five times and choose 1, 3 or 5 bots. The bots use
the real protocol and rules. The people on screen are synthetic, and one bystander cannot be hit.
