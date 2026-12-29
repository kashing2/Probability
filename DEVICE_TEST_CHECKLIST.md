# Device test checklist

Nothing here has been done yet. Write down the phone model, iOS version and date, and note results
even when they are bad: the tuning values depend on them.

For numbers, tap the version on the main menu five times in a Debug build and switch on the overlay.

## One phone

- [ ] Installs, opens in landscape, asks for camera access only when play starts.
- [ ] Refusing camera access shows a message with a link to Settings.
- [ ] The weapon sits at the lower right, points forward and stays still when the phone turns, in both
      landscape directions.
- [ ] Tracers leave the muzzle and land at the centre of the reticle. Muzzle flash, sparks and casings
      look right and do not hide the target.
- [ ] Gunshots are loud enough on the phone's own speaker and do not crackle during rapid fire.
- [ ] Training: targets stay in place in the room while walking; score, reload and pause work.
- [ ] All weapons: sound, haptics, reload and switching match the animation.
- [ ] FIRE shoots the moment it is touched, also for very short taps. Automatic weapons fire until the finger lifts,
      also while turning and while tapping other buttons with the other hand.
- [ ] Each weapon feels different: ATLAS speeds up and overheats, BREACH loads shell by shell, RAPTOR has a bolt and a
      ring that closes while aiming.
- [ ] Timed reload: the green part is easy to see and to hit, but not every time. A missed one jams for a moment.
- [ ] Every attachment sits on the weapon and does not cover the reticle, above all SCOPE while aiming.
- [ ] Buttons are reachable; left-handed layout and layout editor work.
- [ ] Ten minutes of training: note frame rate, inference time, temperature and battery use.

## Solo raid

- [ ] Walking enemies stand on the real floor, on carpet and on plain tiles. Note how long it takes to find it.
- [ ] Rifts, projectiles, smoke and explosions are readable in a bright and in a dim room.
- [ ] Dodging works with one step. Nobody is tempted to run or walk backwards.
- [ ] Off-screen arrows and sounds point to the right side.
- [ ] Both bosses, NORMAL: note duration, result and whether it felt fair.
- [ ] One raid with the performance overlay on: note the lowest frame rate and the temperature.
- [ ] Coins and best score are still there after restarting the app.

## Sights and lobby

- [ ] AIM: every weapon comes up to its own sights, and shots land where the sights point.
- [ ] SCOPE: only the picture in the glass is magnified. Note frame rate while aiming.
- [ ] Up and down arrows: an enemy above or below the picture is shown at the top or bottom edge.
- [ ] The hangar runs smoothly, turns with a finger and looks right on iPhone and iPad.

## Scanning

- [ ] LiDAR phone and phone without LiDAR: note the time until BEGIN, the area, rooms, doors and windows found, and what is wrong.
- [ ] The plan on the floor matches walls and furniture. Note the error with a tape measure.
- [ ] MARK DOOR, MARK WINDOW, FLOOR + and −, SCAN AGAIN and OPEN FIELD work.
- [ ] Two rooms in one scan. Enemies come through the door between them.
- [ ] SAVE ROOM, close the app, LOAD: the room is found again. Note the time and the offset.
- [ ] Cover the camera while playing: the game stops and goes on afterwards.
- [ ] The warning appears before touching a wall and when walking fast, and not all the time.

## Zombie Apocalypse and missions

- [ ] Infected stand on the floor, are hidden by walls and furniture, and walk around them.
- [ ] They come from real doors and windows. The sound comes from there too.
- [ ] Waves 1 to 10 on NORMAL: note duration, both bosses, frame rate and temperature.
- [ ] The motion tracker points to the right place, and its beeping fits the distance.
- [ ] A blackout is frightening and the furniture is still visible.
- [ ] Each of the eight missions can be finished in your rooms. Hold-to-interact buttons appear where they should.
- [ ] Soldiers take cover behind real furniture. SILENT ENTRY can be done unseen.
- [ ] Two phones: enemies, supplies and marks are in the same place on both. Film both screens and note the difference.
- [ ] Down, revive and leaving a match work with two phones.

## Linking

- [ ] Two phones side by side link; note how long it takes in a bright, a dim and a plain room.
- [ ] With the overlay on, the green circle stays on the other phone while that player walks and runs.
      Note how far it lags or drifts, also after 5 and 10 minutes.
- [ ] Walk out of sight for 30 seconds and return: the circle is still right.
- [ ] LiDAR and non-LiDAR phones link with each other.
- [ ] Three matches in a row without scanning again, also after returning to the lobby.
- [ ] SCAN AGAIN restarts the link on every phone. START ANYWAY works.
- [ ] A player who joins between matches makes everyone scan once more.
- [ ] Phones with different iOS versions: note whether they link or show the version message.

## Two phones

- [ ] JOIN ROOM finds the room; a wrong code is refused; the invite scan works.
- [ ] A player is identified; note how long it takes.
- [ ] The reticle turns red with corner marks on a confirmed player, and shots then count.
- [ ] Fire 20 aimed shots each: standing still, while turning, and at a walking target. Note YOUR SHOTS on the
      results screen for each, at 2 m, 4 m and 6 m.
- [ ] Shots clearly beside the body still miss.
- [ ] Shots at torso, arms and legs count. Shots at the head and next to the body do not.
- [ ] A third person without a phone is never hit, also when standing next to or in front of a player.
- [ ] Two players crossing in front of each other never swap names.
- [ ] Repeat the crossing with clearly different clothes, then with nearly the same clothes.
- [ ] Half of the body behind a door or sofa: only the visible part can be hit.
- [ ] Repeat identification in daylight, in warm lamp light and in a dim room.
- [ ] One player in landscape left, the other in landscape right: hits still land where aimed.
- [ ] Film both screens in slow motion and note the time from shot to health change.
- [ ] Switch Wi-Fi off for 10 seconds: the player returns with the same score.
- [ ] Lock one phone: the match pauses. Take a call during a match: the camera and the link come back afterwards.
- [ ] Skeleton button: the bones stay on the body while it moves. Note frame rate and heat with it on.
- [ ] Each skill does what it says on both phones: shield, heal, overcharge, radar, jammer, cloak.
- [ ] Frag at 2, 4 and 6 m: the preview, the landing point and the blast agree. Film both screens and note how far the
      two phones disagree about the place.
- [ ] Frag damage: next to it, one step away and three metres away. The thrower can hurt themself.
- [ ] The frag warning appears in time and points to the right side.
- [ ] Smoke stands in the same place on both phones and hides name, radar mark and skeleton.
- [ ] A flash blinds only those who look towards it. The room stays visible enough to stand safely. Check "Reduced flashes" in the settings.
- [ ] One duel to three rounds: shop, cash, armour, ammunition full at each start, score equal on both phones.
- [ ] Nobody feels rushed to run during the four seconds before a round.
- [ ] SUPPRESSOR: the player who is hit sees no arrow.
- [ ] Get hit from the left, the right and behind: the arrow points there and turns with the player.
- [ ] Results agree on both phones. PLAY AGAIN and LOBBY & LOADOUT work.

## Three or more phones

- [ ] With two people close together, hits go to the one under the reticle or to nobody.
- [ ] A duel with three players: eliminated players watch, the last one standing wins the round.
- [ ] Free For All, Team Deathmatch, Gun Game and Last Player Standing each finish correctly.
- [ ] Weapons chosen on the ELIMINATED screen are in hand after the respawn.
- [ ] A 10-minute match completes without disconnects; note temperature on every phone.
